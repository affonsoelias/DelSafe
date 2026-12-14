#!/usr/bin/env python3
"""
Phase 64.3: DelSafe Ecosystem Registry PR Verification Script

Validates new or updated entries in `registry/index.json` (or a standalone
entry JSON via `--entry`) by:
  1. Checking required schema fields, SemVer formatting, uniqueness, and safe paths.
  2. Cloning the source Git tag/commit (or downloading & verifying `tarball_url`
     against `sha256`).
  3. Computing the canonical cross-platform directory SHA-256 checksum (matching
     `ComputePackageChecksum` in `compiler/src/uDelSafeRegistry.pas`) and comparing
     bit-for-bit against the entry's `checksum`.
  4. Running `delsafec <entry> --check-only` and `delsafec test --target=all`
     inside the checked-out package.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

SEMVER_RE = re.compile(r"^v?(\d+)\.(\d+)\.(\d+)(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$")
NAME_RE = re.compile(r"^[a-z0-9][a-z0-9_-]*$")
SKIP_DIRS = {".git", "bin", "build", "generated", ".delsafe"}


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest().lower()


def sha256_file_canonical(path: str) -> str:
    """Canonical LF-normalized SHA-256 for text files (matching SHA256FileCanonical)."""
    with open(path, "rb") as f:
        data = f.read()
    if b"\x00" not in data:
        data = data.replace(b"\r\n", b"\n")
    return hashlib.sha256(data).hexdigest().lower()


def compute_package_checksum(pkg_dir: str) -> str:
    """Must match ComputePackageChecksum in uDelSafeRegistry.pas bit-for-bit."""
    entries = []
    root = os.path.abspath(pkg_dir)
    for cur_dir, dir_names, file_names in os.walk(root):
        dir_names[:] = [d for d in dir_names if d not in SKIP_DIRS]
        for fname in file_names:
            full_path = os.path.join(cur_dir, fname)
            rel_path = os.path.relpath(full_path, root).replace("\\", "/")
            entries.append((rel_path, full_path))
    entries.sort(key=lambda item: item[0])
    combined = "".join(f"{rel}:{sha256_file_canonical(full)};" for rel, full in entries)
    return hashlib.sha256(combined.encode("utf-8")).hexdigest().lower()


def is_safe_subdir(subdir: str) -> bool:
    norm = subdir.strip().replace("\\", "/")
    if not norm:
        return True
    if norm.startswith("/") or ":" in norm:
        return False
    return all(seg not in ("..", ".") for seg in norm.split("/"))


def find_single_subdir(extract_root: str) -> str:
    if os.path.isfile(os.path.join(extract_root, "delsafe.json")):
        return extract_root
    items = [os.path.join(extract_root, p) for p in os.listdir(extract_root)]
    dirs = [p for p in items if os.path.isdir(p)]
    files = [p for p in items if os.path.isfile(p)]
    if len(dirs) == 1 and not files:
        return dirs[0]
    return extract_root


def validate_schema_all(packages: list) -> None:
    seen = set()
    for idx, pkg in enumerate(packages):
        if not isinstance(pkg, dict):
            raise ValueError(f"packages[{idx}] must be a JSON object")
        name = str(pkg.get("name", "")).strip()
        ver = str(pkg.get("version", "")).strip()
        if not NAME_RE.match(name):
            raise ValueError(f"packages[{idx}] invalid package name: {name!r}")
        if not SEMVER_RE.match(ver):
            raise ValueError(f"{name}: invalid SemVer version: {ver!r}")
        key = (name.lower(), ver)
        if key in seen:
            raise ValueError(f"Duplicate registry entry for {name}@{ver}")
        seen.add(key)


def verify_entry(pkg: dict, delsafec_exe: str, skip_tests: bool, repo_overrides: dict = None) -> None:
    name = str(pkg.get("name", "")).strip()
    ver = str(pkg.get("version", "")).strip()
    desc = str(pkg.get("description", "")).strip()
    lic = str(pkg.get("license", "")).strip()
    entry_rel = str(pkg.get("entry", f"src/{name}.dels")).strip()
    expected_checksum = str(pkg.get("checksum", "")).strip().lower()
    git_url = str(pkg.get("git") or pkg.get("repository") or "").strip()
    tag = str(pkg.get("tag") or f"v{ver}").strip()
    commit = str(pkg.get("commit", "")).strip()
    subdir = str(pkg.get("subdir", "")).strip()
    tar_url = str(pkg.get("tarball_url", "")).strip()
    tar_sha256 = str(pkg.get("sha256", "")).strip().lower()

    if not desc:
        raise ValueError(f"{name}@{ver}: missing 'description'")
    if not lic:
        raise ValueError(f"{name}@{ver}: missing 'license'")
    if not is_safe_subdir(subdir):
        raise ValueError(f"{name}@{ver}: unsafe 'subdir': {subdir!r}")
    if not git_url and not tar_url:
        raise ValueError(f"{name}@{ver}: entry must define 'git' or 'tarball_url'")

    tmp = tempfile.mkdtemp(prefix=f"delsafe_verify_{name}_")
    try:
        if git_url:
            clone_source = (repo_overrides or {}).get(git_url, git_url)
            repo_dir = os.path.join(tmp, "repo")
            subprocess.run(["git", "clone", clone_source, repo_dir], check=True)
            ref = commit or tag
            subprocess.run(["git", "-C", repo_dir, "checkout", "--quiet", ref], check=True)
            pkg_dir = os.path.join(repo_dir, subdir.replace("/", os.sep)) if subdir else repo_dir
        else:
            archive_path = os.path.join(tmp, f"{name}-{ver}.tar.gz")
            urllib.request.urlretrieve(tar_url, archive_path)
            actual_tar_sha = sha256_file(archive_path)
            if tar_sha256 and actual_tar_sha != tar_sha256:
                raise ValueError(
                    f"{name}@{ver}: tarball sha256 mismatch (expected {tar_sha256}, got {actual_tar_sha})"
                )
            extract_dir = os.path.join(tmp, "extracted")
            os.makedirs(extract_dir)
            with tarfile.open(archive_path, "r:*") as tf:
                tf.extractall(extract_dir)
            base_dir = find_single_subdir(extract_dir)
            pkg_dir = os.path.join(base_dir, subdir.replace("/", os.sep)) if subdir else base_dir

        if not os.path.isdir(pkg_dir):
            raise ValueError(f"{name}@{ver}: package directory missing at {pkg_dir}")

        actual_checksum = compute_package_checksum(pkg_dir)
        if expected_checksum and actual_checksum != expected_checksum:
            raise ValueError(
                f"{name}@{ver}: SHA-256 directory checksum mismatch (expected {expected_checksum}, got {actual_checksum})"
            )

        manifest_path = os.path.join(pkg_dir, "delsafe.json")
        if not os.path.isfile(manifest_path):
            raise ValueError(f"{name}@{ver}: delsafe.json missing in checked-out package")
        with open(manifest_path, "r", encoding="utf-8") as mf:
            manifest = json.load(mf)
        if str(manifest.get("name", "")).strip().lower() != name.lower():
            raise ValueError(f"{name}@{ver}: manifest name mismatch ({manifest.get('name')!r})")

        entry_path = os.path.join(pkg_dir, entry_rel.replace("/", os.sep))
        if not os.path.isfile(entry_path):
            raise ValueError(f"{name}@{ver}: entry file missing ({entry_rel})")

        print(f"[VERIFY] {name}@{ver}: checksum={actual_checksum[:16]}... OK")

        subprocess.run([delsafec_exe, entry_path, "--check-only"], cwd=pkg_dir, check=True)
        print(f"[VERIFY] {name}@{ver}: --check-only OK")

        tests_dir = os.path.join(pkg_dir, "tests")
        if (not skip_tests) and os.path.isdir(tests_dir):
            has_tests = any(fn.endswith("_test.dels") for _, _, fns in os.walk(tests_dir) for fn in fns)
            if has_tests:
                subprocess.run([delsafec_exe, "test", "--target=all"], cwd=pkg_dir, check=True)
                print(f"[VERIFY] {name}@{ver}: delsafec test --target=all OK")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main() -> int:
    ap = argparse.ArgumentParser(description="Verify DelSafe registry entries")
    ap.add_argument("--index", help="Path to modified registry/index.json")
    ap.add_argument("--base-index", help="Optional path to base registry/index.json to verify only added/changed entries")
    ap.add_argument("--entry", help="Path to a single registry package entry JSON file")
    ap.add_argument("--delsafec", required=True, help="Path to delsafec executable")
    ap.add_argument("--skip-tests", action="store_true", help="Skip running package tests (still runs --check-only)")
    ap.add_argument(
        "--repo-override",
        action="append",
        default=[],
        help="Map remote git URL to a local repository path (<url>=<local_path>) for offline testing",
    )
    args = ap.parse_args()

    repo_overrides = {}
    for ov in args.repo_override:
        if "=" not in ov:
            print(f"Error: invalid --repo-override (expected <url>=<path>): {ov}", file=sys.stderr)
            return 1
        src_url, dst_path = ov.split("=", 1)
        repo_overrides[src_url.strip()] = os.path.abspath(dst_path.strip())

    delsafec_exe = os.path.abspath(args.delsafec)
    if not os.path.isfile(delsafec_exe):
        print(f"Error: delsafec executable not found: {delsafec_exe}", file=sys.stderr)
        return 1

    if args.entry:
        with open(args.entry, "r", encoding="utf-8") as f:
            pkg = json.load(f)
        validate_schema_all([pkg])
        verify_entry(pkg, delsafec_exe, args.skip_tests, repo_overrides)
        return 0

    if not args.index:
        print("Error: specify either --index or --entry", file=sys.stderr)
        return 1

    with open(args.index, "r", encoding="utf-8") as f:
        head_data = json.load(f)
    packages = head_data.get("packages")
    if not isinstance(packages, list):
        print("Error: registry index missing 'packages' array", file=sys.stderr)
        return 1

    validate_schema_all(packages)

    targets = packages
    if args.base_index and os.path.isfile(args.base_index):
        with open(args.base_index, "r", encoding="utf-8") as f:
            base_data = json.load(f)
        base_map = {
            (str(p.get("name", "")).lower(), str(p.get("version", ""))): p
            for p in base_data.get("packages", [])
            if isinstance(p, dict)
        }
        targets = [
            p for p in packages
            if base_map.get((str(p.get("name", "")).lower(), str(p.get("version", "")))) != p
        ]

    print(f"Schema OK ({len(packages)} total packages). Verifying {len(targets)} target entry(ies)...")
    for pkg in targets:
        verify_entry(pkg, delsafec_exe, args.skip_tests, repo_overrides)
    print("ALL REGISTRY VERIFICATIONS PASSED!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
