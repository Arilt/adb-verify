#!/usr/bin/env bash
# ============================================================
# cast.sh - Start scrcpy mirroring, wired USB device first.
# macOS/Linux equivalent of scripts/tools/cast.bat.
#
# Usage:
#   bash cast.sh [phone IP]
#
# scrcpy location order:
#   1) scrcpy on PATH (brew install scrcpy installs to /opt/homebrew/bin)
#   2) /opt/homebrew/bin/scrcpy (Apple Silicon Homebrew default)
#   3) /usr/local/bin/scrcpy   (Intel Homebrew / manual install)
#   4) project scrcpy/ folder (manual download)
# If none found: offer to install via Homebrew (macOS) with the user's
# confirmation, otherwise print manual install instructions.
#
# Windows-specific concerns (code page restore, DLL migration) do not
# apply here: scrcpy on macOS/Linux is a native binary, and macOS
# renders Retina/HiDPI scaling natively.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

ADB="$(bash "$ROOT/lib/_ensure_adb.sh")" || exit 1
export WF_ADB_READY=1

SCRCPY=""
for CAND in \
    "$(command -v scrcpy 2>/dev/null || true)" \
    "/opt/homebrew/bin/scrcpy" \
    "/usr/local/bin/scrcpy" \
    "$ROOT/scrcpy/scrcpy"; do
    if [ -n "$CAND" ] && [ -x "$CAND" ]; then
        SCRCPY="$CAND"
        break
    fi
done

if [ -z "$SCRCPY" ]; then
    echo
    echo "[i] 未找到投屏软件 scrcpy。"
    echo "[i] 推荐通过 Homebrew 安装：brew install scrcpy"
    printf "[?] 是否现在尝试 brew install scrcpy [Y/N，默认 N]: "
    read -r ANSWER
    if [ "${ANSWER:-N}" = "Y" ] || [ "$ANSWER" = "y" ]; then
        if ! command -v brew >/dev/null 2>&1; then
            echo "[E] 未找到 Homebrew。请先安装 Homebrew，或从以下地址手动安装 scrcpy："
            echo "    https://github.com/Genymobile/scrcpy/blob/master/doc/macos.md"
            exit 1
        fi
        echo "[*] Running: brew install scrcpy ..."
        if brew install scrcpy; then
            SCRCPY="$(command -v scrcpy 2>/dev/null || true)"
        else
            echo "[E] brew install 失败，请按上方提示手动安装。"
            exit 1
        fi
    else
        echo "[E] 已取消。请安装 scrcpy 后重试："
        echo "    brew install scrcpy"
        exit 1
    fi
fi
echo "[i] Using scrcpy: $SCRCPY"

PORT=5555
IP="${1:-}"

# ==== pick device: wired USB first, unless an IP was given explicitly ====
if [ -z "$IP" ]; then
    USB_DEV="$("$ADB" devices 2>/dev/null | awk '$2 == "device" && $1 !~ /:5555$/ {print $1; exit}')"
    if [ -n "$USB_DEV" ]; then
        echo "[i] 优先使用有线设备投屏: $USB_DEV"
        if [ -z "${WF_KEY_ENSURED:-}" ]; then
            PY="$(command -v python3 || command -v python || true)"
            [ -n "$PY" ] && "$PY" "$ROOT/scripts/tools/adb_auth_mgr.py" --serial "$USB_DEV" ensure-local
        fi
        echo "[*] Starting scrcpy on wired device $USB_DEV ..."
        exec "$SCRCPY" -s "$USB_DEV" --max-size=1080 --stay-awake
    fi

    # no wired device: reuse an existing wireless connection
    CONNECTED="$("$ADB" devices 2>/dev/null | awk '$1 ~ /:5555$/ && $2 == "device" {print $1; exit}')"
    if [ -n "$CONNECTED" ]; then
        IP="${CONNECTED%:*}"
        echo "[i] Found existing wireless device $CONNECTED - using it."
    else
        echo "[*] Detecting phone IP via USB adb..."
        RAW="$("$ADB" -d shell ip -4 addr show wlan0 2>/dev/null | grep 'inet ' | awk '{print $2; exit}')"
        if [ -z "$RAW" ]; then
            echo "[E] No IP found. Make sure USB is connected and phone is on WiFi."
            echo "    Or run: cast.sh <phone IP>"
            exit 1
        fi
        IP="${RAW%%/*}"
    fi
fi

echo "[*] Phone IP: $IP"
"$ADB" connect "$IP:$PORT" >/dev/null 2>&1
if [ -z "${WF_KEY_ENSURED:-}" ]; then
    PY="$(command -v python3 || command -v python || true)"
    [ -n "$PY" ] && "$PY" "$ROOT/scripts/tools/adb_auth_mgr.py" --serial "$IP:$PORT" ensure-local
fi
echo "[*] Starting scrcpy on $IP:$PORT ..."
exec "$SCRCPY" -s "$IP:$PORT" --max-size=1080 --stay-awake
