#!/usr/bin/env bash
# ============================================================
# _ensure_local_auth.sh - Persist the local adb public key.
# macOS/Linux equivalent of lib/_ensure_local_auth.bat.
#
# Usage:
#   bash lib/_ensure_local_auth.sh <serial>
#
# Exit 0 only when adb_auth_mgr.py ensure-local succeeds. A missing
# Python interpreter is treated as an error on macOS: the workflow must
# not switch to mode A before the local key has been persisted.
# ============================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

SERIAL="${1:-}"
if [ -z "$SERIAL" ]; then
    echo "[ERROR] Usage: _ensure_local_auth.sh <serial>" >&2
    exit 1
fi

PY="$(command -v python3 2>/dev/null || command -v python 2>/dev/null || true)"
if [ -z "$PY" ]; then
    echo "[ERROR] 未找到 Python 3，无法固化本机 adb 公钥。" >&2
    echo "[ERROR] 请先安装 Python 3，或执行：brew install python" >&2
    exit 1
fi

# Reuse the adb binary resolved by the workflow when available.
export ADB_BIN="${ADB_BIN:-${ADB:-}}"

"$PY" "$ROOT/scripts/tools/adb_auth_mgr.py" --serial "$SERIAL" ensure-local
