#!/usr/bin/env bash
# ============================================================
# wifi-adb.sh - Connect wireless adb (adb connect <IP>:5555).
# macOS/Linux equivalent of scripts/tools/wifi-adb.bat.
#
# Usage:
#   bash wifi-adb.sh [phone IP]
#   bash wifi-adb.sh 192.0.2.10
#
# Without an IP: reuse an already-connected :5555 device, or detect
# the phone IP over USB adb.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

ADB="$(bash "$ROOT/lib/_ensure_adb.sh")" || exit 1
export WF_ADB_READY=1   # 让后续子调用复用已解析的 adb（与 Windows 门控等价）

PORT=5555
IP="${1:-}"

if [ -z "$IP" ]; then
    # 1) an already-connected :5555 device wins
    CONNECTED="$("$ADB" devices 2>/dev/null | awk '$1 ~ /:5555$/ && $2 == "device" {print $1; exit}')"
    if [ -n "$CONNECTED" ]; then
        IP="${CONNECTED%:*}"
        echo "[i] Found existing wireless device $CONNECTED - using it."
    else
        echo "[*] Detecting phone IP via USB adb..."
        RAW="$("$ADB" -d shell ip -4 addr show wlan0 2>/dev/null | grep 'inet ' | awk '{print $2; exit}')"
        if [ -z "$RAW" ]; then
            echo "[!] No IP found. Make sure USB is connected and phone is on WiFi."
            echo "    Or run: wifi-adb.sh <phone IP>"
            exit 1
        fi
        IP="${RAW%%/*}"
    fi
fi

echo "[*] Phone IP: $IP"
echo "[*] Connecting $IP:$PORT ..."
"$ADB" connect "$IP:$PORT"

echo "[*] Waiting for adb authorization if a confirmation dialog appears..."
WIFI_DEV="$IP:$PORT"
AUTH_TRIES=0
while ! "$ADB" -s "$WIFI_DEV" get-state >/dev/null 2>&1; do
    AUTH_TRIES=$((AUTH_TRIES + 1))
    if [ "$AUTH_TRIES" -gt 20 ]; then
        echo "[WARN] Still unauthorized. Click Allow on the phone, then run wifi-adb.sh again."
        break
    fi
    sleep 3
done

if [ -n "${WF_KEY_ENSURED:-}" ]; then
    echo "[i] 本机公钥已由工作流固化，跳过重复检查。"
else
    PY="$(command -v python3 || command -v python || true)"
    if [ -n "$PY" ]; then
        "$PY" "$ROOT/scripts/tools/adb_auth_mgr.py" --serial "$WIFI_DEV" ensure-local \
            || echo "[WARN] Local key persistence check failed; see adb_auth_mgr.py output."
    else
        echo "[WARN] Python not found; skip local key persistence check."
    fi
fi

echo
"$ADB" devices
echo
echo "[i] Done. If you see \"$IP:$PORT   device\", wireless adb is ready."
