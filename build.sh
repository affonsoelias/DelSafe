#!/usr/bin/env bash
set -e

echo "========================================================"
echo "  DelSafe Compiler (delsafec) - Linux/macOS Build"
echo "========================================================"

if ! command -v fpc &> /dev/null; then
    echo "[ERROR] Free Pascal Compiler (fpc) was not found in your PATH."
    echo "Please install Free Pascal (e.g. 'sudo apt install fpc' on Ubuntu/Debian, or via brew on macOS)."
    exit 1
fi

mkdir -p bin build

if [ -z "${DELSAFE_GIT_HASH:-}" ] && command -v git >/dev/null 2>&1; then
    DELSAFE_GIT_HASH="$(git rev-parse --short HEAD 2>/dev/null || true)"
    export DELSAFE_GIT_HASH
fi

echo "[*] Compiling delsafec with optimizations (-O2)..."
fpc -MObjFPC -Sc -O2 -FEbin -FUbuild -Fucompiler/src compiler/delsafec.lpr

echo ""
echo "[SUCCESS] Native compiler generated at: bin/delsafec"
echo ""

echo "[*] Running diagnostic check..."
./bin/delsafec --version
./bin/delsafec test

echo ""
echo "========================================================"
echo "  Build complete! Run './bin/delsafec' to get started."
echo "========================================================"
