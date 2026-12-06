#!/usr/bin/env bash
# ============================================================
# adb-auth-a.sh - macOS/Linux: switch adb auth mode to A.
# Equivalent of scripts/system/adb-auth-a.bat.
#
# System mode: persist the local public key BEFORE restarting adbd,
# then switch to mode A and reconnect wireless adb.
# TWRP mode: use twrp_auth.sh directly; wireless is not available.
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

echo "[*] Switching adb auth mode -> A (key auth, default / safe)"

pick_device || exit 1

if [ "$TWRP_STATE" = "recovery" ]; then
    echo "[*] TWRP 环境：使用 twrp_auth.sh（无需 su）"
    check_decrypted || exit 1
    push_helper || exit 1
    "$ADB" -s "$TWRP_DEV" shell 'sh /data/local/tmp/twrp_auth.sh a'
    "$ADB" -s "$TWRP_DEV" shell 'sh /data/local/tmp/twrp_auth.sh install-autoboot'
else
    if [ -n "${WF_KEY_ENSURED:-}" ]; then
        echo "[*] 本机公钥已由工作流固化，跳过重复检查。"
    else
        echo "[*] 系统环境：先固化本机公钥，再切模式 A"
        echo "[*] 原因：模式 A 会重启 adbd；若当前仅有弹窗“确定”的内存授权，重启后即 unauthorized。"
        if ! bash "$ROOT/lib/_ensure_local_auth.sh" "$TWRP_DEV"; then
            echo "[ERROR] 本机公钥固化失败，已中止切换模式 A，避免当前电脑失去 adb 授权。" >&2
            echo "[ERROR] 请确认手机已授权本机 adb，或手动运行 adb_auth_mgr.py ensure-local。" >&2
            exit 1
        fi
        export WF_KEY_ENSURED=1
    fi

    echo "[*] 调用设备端 adb-mode.sh（需 root）"
    if ! "$ADB" -s "$TWRP_DEV" shell "su -c 'sh /data/adb/adb-mode.sh a'"; then
        echo "[ERROR] 切换模式 A 失败。" >&2
        exit 1
    fi
fi

echo
echo "[*] adbd is restarting, waiting 12s ..."
sleep 12
wait_device 60 || echo "[WARN] 设备尚未重新上线，请检查 adb devices 输出。" >&2

echo
"$ADB" devices
echo
echo "[i] Mode A active: only PCs whose key is in adb_keys can connect."
echo "[i] No confirmation dialog needed for authorized PCs."

if [ "$TWRP_STATE" = "recovery" ]; then
    echo "[*] TWRP 环境无 WiFi，跳过无线重连。"
else
    echo "[*] 自动恢复无线连接（调用 wifi-adb.sh，复用已有无线 IP）..."
    if ! bash "$ROOT/scripts/tools/wifi-adb.sh"; then
        echo "[WARN] 无线连接未自动恢复；可手动运行 scripts/tools/wifi-adb.sh。" >&2
    fi
fi

exit 0
