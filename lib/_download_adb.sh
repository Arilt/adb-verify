#!/usr/bin/env bash
# ============================================================
# _download_adb.sh - Download Google platform-tools (macOS/Linux).
# Shell equivalent of lib/_download_adb.ps1 (Windows).
#
# Usage:
#   bash _download_adb.sh <OutDir>
#
# Exit 0 on success; 1 on failure (message printed).
# ============================================================
set -u

OUT="${1:-}"
if [ -z "$OUT" ]; then
    echo "[ERROR] Usage: _download_adb.sh <OutDir>" >&2
    exit 1
fi

case "$(uname -s)" in
    Darwin) OS="darwin" ;;
    Linux)  OS="linux" ;;
    *)
        echo "[ERROR] Unsupported OS: $(uname -s)" >&2
        exit 1
        ;;
esac

URL="https://dl.google.com/android/repository/platform-tools-latest-${OS}.zip"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/adb-verify-dl.XXXXXX")"
cleanup() { rm -rf "$TMP" 2>/dev/null; }
trap cleanup EXIT

echo "[*] Downloading Android platform-tools for ${OS} ..."
echo "[*] URL: ${URL}"

if ! curl -fL --connect-timeout 15 --max-time 300 "$URL" -o "$TMP/platform-tools.zip"; then
    echo "[ERROR] Download failed. Check network connectivity." >&2
    exit 1
fi

if [ "$(wc -c < "$TMP/platform-tools.zip")" -lt 100000 ]; then
    echo "[ERROR] Downloaded file too small (likely an error page)." >&2
    exit 1
fi

echo "[*] Extracting ..."
if ! unzip -q "$TMP/platform-tools.zip" -d "$TMP"; then
    echo "[ERROR] Extract failed." >&2
    exit 1
fi

if [ ! -f "$TMP/platform-tools/adb" ]; then
    echo "[ERROR] adb executable not found in archive." >&2
    exit 1
fi

rm -rf "$OUT" 2>/dev/null
mkdir -p "$(dirname "$OUT")"
cp -R "$TMP/platform-tools" "$OUT"
chmod 755 "$OUT/adb" 2>/dev/null

# Gatekeeper: 清除手动下载可能带上的隔离属性，否则首次运行会被 macOS 拦截
if command -v xattr >/dev/null 2>&1; then
    xattr -dr com.apple.quarantine "$OUT" 2>/dev/null || true
fi

echo "[OK] adb installed at: ${OUT}/adb"
exit 0
