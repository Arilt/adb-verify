#!/usr/bin/env bash
# ============================================================
# usb-mtp-adb.sh - macOS/Linux USB mtp,adb bootstrap.
# Equivalent of scripts/system/usb-mtp-adb.bat.
# ============================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

if [ -z "${ADB:-}" ]; then
    ADB="$(bash "$ROOT/lib/_ensure_adb.sh")" || exit 1
    export ADB
fi
export WF_ADB_READY=1

source "$ROOT/lib/_twrp_common.sh"

echo "[*] Setting USB config to mtp,adb (persist + runtime, Magisk root)"

pick_device || exit 1

if [ "$TWRP_STATE" != "device" ]; then
    echo "[ERROR] 当前设备状态为 $TWRP_STATE，不是系统运行态。" >&2
    echo "[ERROR] 本脚本需要系统已启动 + Magisk root。" >&2
    echo "[ERROR] TWRP 环境请改用 scripts/twrp/twrp-bootstrap.sh。" >&2
    exit 1
fi

SER="$TWRP_DEV"

ROOT_OUT="$("$ADB" -s "$SER" shell 'su -c id' 2>/dev/null || true)"
case "$ROOT_OUT" in
    *uid=0*) ;;
    *)
        echo "[ERROR] 未获得 root（su -c id 失败）。Magisk 授权弹窗可能待确认。" >&2
        exit 1
        ;;
esac
echo "[OK] root 可用"

echo
echo "=== 改前属性 ==="
"$ADB" -s "$SER" shell 'getprop sys.usb.config; getprop persist.sys.usb.config'

echo
echo "[*] 写入 persist/sys.usb.config = mtp,adb ..."
if ! "$ADB" -s "$SER" shell "su -c 'setprop persist.sys.usb.config mtp,adb; setprop sys.usb.config mtp,adb'"; then
    echo "[ERROR] setprop 写入失败。" >&2
    exit 1
fi

echo "[*] 等待 USB 重配置（4s）..."
sleep 4
wait_device 30 || {
    echo "[ERROR] USB 重配置后设备未重新上线。" >&2
    exit 1
}

STATE_VAL="$("$ADB" -s "$SER" shell getprop sys.usb.state 2>/dev/null | tr -d '\r\n')"
case "$STATE_VAL" in
    *adb*) echo "[OK] sys.usb.state 已含 adb（USB 复合设备立即生效）" ;;
    *)
        echo "[ERROR] sys.usb.state 中没有 adb，USB 重配置未生效。当前：$STATE_VAL" >&2
        exit 1
        ;;
esac

PERSIST_VAL="$("$ADB" -s "$SER" shell getprop persist.sys.usb.config 2>/dev/null | tr -d '\r\n')"
if [ "$PERSIST_VAL" != "mtp,adb" ]; then
    echo "[ERROR] persist.sys.usb.config 回读为 \"$PERSIST_VAL\"，应为 mtp,adb。" >&2
    exit 1
fi
echo "[OK] persist.sys.usb.config = mtp,adb（已落盘）"

echo
echo "[*] 安装开机脚本 99-adb-auto.sh -> /data/adb/service.d/ ..."
AUTO_SRC="$ROOT/scripts/system/99-adb-auto.sh"
AUTO_TMP="$(_normalize_lf "$AUTO_SRC")" || exit 1
if ! "$ADB" -s "$SER" push "$AUTO_TMP" /data/local/tmp/99-adb-auto.sh; then
    rm -f "$AUTO_TMP"
    echo "[ERROR] push 开机脚本失败。" >&2
    exit 1
fi
rm -f "$AUTO_TMP"

if ! "$ADB" -s "$SER" shell "su -c 'mkdir -p /data/adb/service.d && cp /data/local/tmp/99-adb-auto.sh /data/adb/service.d/ && chmod 755 /data/adb/service.d/99-adb-auto.sh && chown root:root /data/adb/service.d/99-adb-auto.sh && rm -f /data/local/tmp/99-adb-auto.sh'"; then
    echo "[ERROR] 开机脚本安装失败（属性已生效，但开机兜底未安装）。" >&2
    exit 1
fi

if ! "$ADB" -s "$SER" shell "su -c 'sh -n /data/adb/service.d/99-adb-auto.sh'" >/dev/null 2>&1; then
    echo "[ERROR] 开机脚本语法校验失败，请检查 99-adb-auto.sh。" >&2
    exit 1
fi
echo "[OK] /data/adb/service.d/99-adb-auto.sh 已安装（语法校验通过）"

echo
echo "=== 改后属性 ==="
"$ADB" -s "$SER" shell 'getprop sys.usb.config; getprop sys.usb.state; getprop persist.sys.usb.config'
echo
"$ADB" devices
echo
echo "[i] mtp,adb 已生效：USB 同时提供 MTP 与 adb；开机后由 99-adb-auto.sh 自动兜底。"
exit 0
