#!/usr/bin/env bash
set -euo pipefail

# Official DelSafe Toolchain Installer for Linux and macOS.
# Example:
#   curl -fsSL https://raw.githubusercontent.com/affonsoelias/delsafe/main/scripts/install.sh | bash

REPO="${DELSAFE_UPGRADE_REPO:-affonsoelias/delsafe}"
INSTALL_ROOT="${DELSAFE_HOME:-$HOME/.delsafe}"
VERSION=""
NIGHTLY=0
ALLOW_UNSIGNED=0
LOCAL_ARCHIVE=""
LOCAL_CHECKSUM=""
ADD_TO_PATH=0
NO_PATH_HINT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version=*) VERSION="${1#*=}" ;;
    --install-root=*) INSTALL_ROOT="${1#*=}" ;;
    --local-archive=*) LOCAL_ARCHIVE="${1#*=}" ;;
    --local-checksum=*) LOCAL_CHECKSUM="${1#*=}" ;;
    --nightly) NIGHTLY=1 ;;
    --allow-unsigned) ALLOW_UNSIGNED=1 ;;
    --add-to-path) ADD_TO_PATH=1 ;;
    --no-path-hint) NO_PATH_HINT=1 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

UNAME_S="$(uname -s)"
case "$UNAME_S" in
  Darwin*) OS_NAME="macos" ;;
  Linux*)  OS_NAME="linux" ;;
  *)       echo "Unsupported OS: $UNAME_S" >&2; exit 1 ;;
esac

UNAME_M="$(uname -m)"
case "$UNAME_M" in
  x86_64|amd64) ARCH_NAME="x86_64" ;;
  arm64|aarch64) ARCH_NAME="aarch64" ;;
  *) echo "Unsupported architecture: $UNAME_M" >&2; exit 1 ;;
esac

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

calc_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
  else
    shasum -a 256 "$1" | awk '{print $1}' | tr '[:upper:]' '[:lower:]'
  fi
}

if [[ -n "$LOCAL_ARCHIVE" ]]; then
  if [[ ! -f "$LOCAL_ARCHIVE" ]]; then
    echo "Error: Local archive not found: $LOCAL_ARCHIVE" >&2
    exit 1
  fi
  ASSET_NAME="$(basename "$LOCAL_ARCHIVE")"
  echo "[1/4] Using local archive ${ASSET_NAME}..."
  cp "$LOCAL_ARCHIVE" "$TMP_DIR/$ASSET_NAME"
  CALC_HASH="$(calc_sha256 "$TMP_DIR/$ASSET_NAME")"

  SUM_FILE="$LOCAL_CHECKSUM"
  if [[ -z "$SUM_FILE" && -f "${LOCAL_ARCHIVE}.sha256" ]]; then
    SUM_FILE="${LOCAL_ARCHIVE}.sha256"
  fi
  if [[ -n "$SUM_FILE" && -f "$SUM_FILE" ]]; then
    if ! tr '[:upper:]' '[:lower:]' < "$SUM_FILE" | grep -q "$CALC_HASH"; then
      echo "Security Error: SHA-256 verification failed for ${ASSET_NAME}!" >&2
      exit 1
    fi
    echo "      [OK] SHA-256 verified: ${CALC_HASH}"
  elif [[ "$ALLOW_UNSIGNED" -eq 0 ]]; then
    echo "Security Error: No checksum file found. Pass --local-checksum=<file> or --allow-unsigned." >&2
    exit 1
  fi
else
  if [[ -n "$VERSION" ]]; then
    API_URL="https://api.github.com/repos/${REPO}/releases/tags/${VERSION}"
  elif [[ "$NIGHTLY" -eq 1 ]]; then
    API_URL="https://api.github.com/repos/${REPO}/releases?per_page=10"
  else
    API_URL="https://api.github.com/repos/${REPO}/releases/latest"
  fi

  echo "[1/4] Fetching release metadata (${OS_NAME}-${ARCH_NAME})..."
  META_JSON="$(curl -fsSL -H 'User-Agent: DelSafe-Installer' -H 'Accept: application/vnd.github.v3+json' "$API_URL")"

  ASSET_URL=""
  SUM_URL=""
  if command -v python3 >/dev/null 2>&1; then
    PARSED_URLS="$(printf '%s' "$META_JSON" | python3 -c "
import json, re, sys
data = json.load(sys.stdin)
rel = None
if isinstance(data, list):
    for item in data:
        if item.get('prerelease') or 'nightly' in str(item.get('tag_name', '')).lower():
            rel = item
            break
    if rel is None and data:
        rel = data[0]
else:
    rel = data
assets = (rel or {}).get('assets', [])
os_name = '${OS_NAME}'
arch_name = '${ARCH_NAME}'
arch_pat = 'x86_64|amd64' if arch_name == 'x86_64' else 'aarch64|arm64'
asset_url = ''
asset_name = ''
for a in assets:
    n = a.get('name', '')
    if re.search(os_name, n) and re.search(arch_pat, n) and not re.search(r'\.(sha256|sig|asc)$', n):
        asset_url = a.get('browser_download_url', '')
        asset_name = n
        break
sum_url = ''
for a in assets:
    n = a.get('name', '')
    if asset_name and n == asset_name + '.sha256':
        sum_url = a.get('browser_download_url', '')
        break
if not sum_url:
    for a in assets:
        if a.get('name') == 'SHA256SUMS.txt':
            sum_url = a.get('browser_download_url', '')
            break
print(asset_url)
print(sum_url)
" 2>/dev/null || true)"
    ASSET_URL="$(printf '%s\n' "$PARSED_URLS" | sed -n '1p')"
    SUM_URL="$(printf '%s\n' "$PARSED_URLS" | sed -n '2p')"
  fi

  if [[ -z "$ASSET_URL" ]]; then
    ASSET_URL="$(printf '%s' "$META_JSON" | grep -oE '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' | cut -d'"' -f4 | grep -E "${OS_NAME}.*(${ARCH_NAME}|amd64|arm64)" | grep -vE '\.(sha256|sig|asc)$' | head -n 1 || true)"
  fi
  if [[ -z "$ASSET_URL" ]]; then
    echo "Error: No compatible asset found for ${OS_NAME}-${ARCH_NAME}." >&2
    exit 1
  fi
  ASSET_NAME="$(basename "$ASSET_URL")"
  if [[ -z "$SUM_URL" ]]; then
    SUM_URL="$(printf '%s' "$META_JSON" | grep -oE '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*"' | cut -d'"' -f4 | grep -E "${ASSET_NAME}\.sha256|SHA256SUMS\.txt" | head -n 1 || true)"
  fi

  echo "[2/4] Downloading ${ASSET_NAME}..."
  curl -fsSL -H 'User-Agent: DelSafe-Installer' -o "$TMP_DIR/$ASSET_NAME" "$ASSET_URL"
  CALC_HASH="$(calc_sha256 "$TMP_DIR/$ASSET_NAME")"

  if [[ -n "$SUM_URL" ]]; then
    SUM_CONTENT="$(curl -fsSL "$SUM_URL")"
    if ! echo "$SUM_CONTENT" | tr '[:upper:]' '[:lower:]' | grep -q "$CALC_HASH"; then
      echo "Security Error: SHA-256 verification failed for ${ASSET_NAME}!" >&2
      exit 1
    fi
    echo "      [OK] SHA-256 verified: ${CALC_HASH}"
  elif [[ "$ALLOW_UNSIGNED" -eq 0 ]]; then
    echo "Security Error: No checksum asset found. Pass --allow-unsigned to override." >&2
    exit 1
  fi
fi

echo "[3/4] Extracting into ${INSTALL_ROOT}..."
mkdir -p "$TMP_DIR/extracted" "$INSTALL_ROOT/bin" "$INSTALL_ROOT/std"
tar -xzf "$TMP_DIR/$ASSET_NAME" -C "$TMP_DIR/extracted"
EXE_SRC="$(find "$TMP_DIR/extracted" -type f -name delsafec | head -n 1)"
if [[ -z "$EXE_SRC" ]]; then
  echo "Error: delsafec binary missing from archive." >&2
  exit 1
fi
cp "$EXE_SRC" "$INSTALL_ROOT/bin/delsafec"
chmod +x "$INSTALL_ROOT/bin/delsafec"

STD_SRC="$(find "$TMP_DIR/extracted" -type d -name std | head -n 1 || true)"
if [[ -n "$STD_SRC" ]]; then
  rm -rf "$INSTALL_ROOT/std"
  cp -R "$STD_SRC" "$INSTALL_ROOT/std"
fi

for DOC_NAME in README.md LICENSE; do
  DOC_SRC="$(find "$TMP_DIR/extracted" -maxdepth 2 -type f -name "$DOC_NAME" | head -n 1 || true)"
  if [[ -n "$DOC_SRC" ]]; then
    cp "$DOC_SRC" "$INSTALL_ROOT/$DOC_NAME"
  fi
done

if [[ "$ADD_TO_PATH" -eq 1 ]]; then
  PATH_LINE="export PATH=\"$INSTALL_ROOT/bin:\$PATH\""
  for RC_FILE in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile"; do
    if [[ -f "$RC_FILE" ]] || [[ "$RC_FILE" == "$HOME/.profile" ]]; then
      if ! grep -Fq "$INSTALL_ROOT/bin" "$RC_FILE" 2>/dev/null; then
        printf '\n# DelSafe toolchain\n%s\n' "$PATH_LINE" >> "$RC_FILE"
        echo "      [OK] Added $INSTALL_ROOT/bin to $RC_FILE"
      fi
    fi
  done
fi

echo "[4/4] Installed!"
"$INSTALL_ROOT/bin/delsafec" --version
if [[ "$NO_PATH_HINT" -eq 0 && ":$PATH:" != *":$INSTALL_ROOT/bin:"* ]]; then
  echo "Add to PATH: export PATH=\"$INSTALL_ROOT/bin:\$PATH\""
fi
