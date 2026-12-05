#!/usr/bin/env bash
# ============================================================
# _ensure_adb.sh - Locate adb, or download platform-tools automatically.
# macOS/Linux equivalent of lib/_ensure_adb.bat.
#
# Usage from another script:
#   ADB="$(bash "$(dirname "$0")/../lib/_ensure_adb.sh")" || exit 1
#
# Returns:
#   exit 0 -> resolved adb path on stdout (diagnostics on stderr)
#   exit 1 -> no adb found and auto-download failed
#
# Resolution order (mirrors _ensure_adb.bat):
#   1) ADB_BIN env override (file or directory)
#   2) bundled platform-tools/adb in the project root
#   3) adb on the system PATH (includes Homebrew: /opt/homebrew/bin)
#   4) macOS Android Studio default SDK location
#      ~/Library/Android/sdk/platform-tools/adb
#   5) auto-download via lib/_download_adb.sh
#
# WF_ADB_READY/ADB env pair is honored, mirroring the Windows
# workflow gating: when both are set the script exits 0 immediately.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Workflow gating parity with the Windows side.
if [ -n "${WF_ADB_READY:-}" ] && [ -n "${ADB:-}" ]; then
    exit 0
fi

ADB=""

# --- 1) Explicit override: ADB_BIN (file path or directory) ---
if [ -n "${ADB_BIN:-}" ]; then
    if [ -f "$ADB_BIN" ]; then
        ADB="$ADB_BIN"
    elif [ -f "$ADB_BIN/adb" ]; then
        ADB="$ADB_BIN/adb"
    elif [ -f "$ADB_BIN/adb.exe" ] && [ "$(uname -s)" = "MINGW"* -o "$(uname -s)" = "CYGWIN"* ]; then
        ADB="$ADB_BIN/adb.exe"
    fi
fi

# --- 2) Bundled copy in the project root ---
if [ -z "$ADB" ] && [ -f "$ROOT/platform-tools/adb" ]; then
    ADB="$ROOT/platform-tools/adb"
fi

# --- 3) adb already installed on the system PATH ---
if [ -z "$ADB" ]; then
    FOUND="$(command -v adb 2>/dev/null || true)"
    [ -n "$FOUND" ] && ADB="$FOUND"
fi

# --- 4) macOS: Android Studio default SDK location ---
if [ -z "$ADB" ] && [ -f "$HOME/Library/Android/sdk/platform-tools/adb" ]; then
    ADB="$HOME/Library/Android/sdk/platform-tools/adb"
fi

# --- 5) Nothing found: download platform-tools ---
if [ -z "$ADB" ]; then
    echo "[*] adb not found. Trying to download Android platform-tools ..." >&2
    if bash "$SCRIPT_DIR/_download_adb.sh" "$ROOT/platform-tools"; then
        ADB="$ROOT/platform-tools/adb"
    else
        echo >&2
        echo "[ERROR] adb is required but auto-download failed." >&2
        echo "[ERROR] Download manually:" >&2
        echo "[ERROR]   https://dl.google.com/android/repository/platform-tools-latest-darwin.zip" >&2
        echo "[ERROR] Extract the \"platform-tools\" folder to:" >&2
        echo "[ERROR]   $ROOT/platform-tools" >&2
        echo "[ERROR] Or set ADB_BIN to the full path of adb and retry." >&2
        exit 1
    fi
fi

if [ ! -x "$ADB" ]; then
    # 存在但不可执行（常见于手动拷贝或恢复备份后）
    echo "[WARN] $ADB exists but is not executable; chmod +x ..." >&2
    chmod 755 "$ADB" 2>/dev/null || true
fi

# Gatekeeper: 清除手动下载可能带上的隔离属性（浏览器下载的 zip 解压会继承）
if command -v xattr >/dev/null 2>&1; then
    xattr -d com.apple.quarantine "$ADB" 2>/dev/null || true
fi

echo "[i] Using adb: $ADB" >&2
echo "$ADB"
exit 0
