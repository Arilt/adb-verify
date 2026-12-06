#!/usr/bin/env bash
# ============================================================
# workflow.sh - macOS/Linux one-click full workflow.
# Equivalent of workflow.bat.
#
# [1/6] TWRP bootstrap + usb config + mode A
# [2/6] reboot into system and wait for adb
# [3/6] verify boot-time persistence
# [4/6] USB mtp,adb + Magisk autoboot script
# [5/6] persist local key + mode A + wireless reconnect
# [6/6] optional scrcpy mirroring
#
# When the device is already in system mode, stages 1/2/3 are skipped.
# ============================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT="$SCRIPT_DIR"

export WF_NOPAUSE=1

echo "============================================================"
echo " adb-verify 一键完整工作流 (macOS/Linux)"
echo "============================================================"
echo

# ---- 0) adb ----
ADB="$(bash "$ROOT/lib/_ensure_adb.sh")" || exit 1
export ADB
export ADB_BIN="$ADB"
export WF_ADB_READY=1

DEV=""
STATE=""
UNAUTH=""

scan_devices() {
    DEV=""
    STATE=""
    UNAUTH=""
    while read -r serial state rest; do
        [ -n "$serial" ] || continue
        case "$state" in
            recovery|device) STATE="$state" ;;
            unauthorized) UNAUTH=1 ;;
        esac
        if [ "$state" != "unauthorized" ] && [ "$state" != "offline" ]; then
            DEV="$serial"
        fi
    done < <("$ADB" devices 2>/dev/null | tail -n +2)
}

scan_devices
if [ -z "$STATE" ]; then
    echo "[ERROR] 未检测到可用设备（无 recovery / device 状态）。" >&2
    echo "[ERROR] 请检查 USB 连接，或先让手机进入 TWRP / 系统后重试。" >&2
    if [ -n "$UNAUTH" ]; then
        echo "[ERROR] 设备当前为 unauthorized：请在手机上点“确定”授权本机 adb。" >&2
        echo "[ERROR] 本次只需点“确定”，工作流阶段 5 会自动固化公钥，重启后无需再点。" >&2
    fi
    "$ADB" devices >&2
    exit 1
fi
echo "[i] 设备 $DEV 当前状态: $STATE"
export WF_DEV="$DEV"
echo

run_phase4() {
    echo "------------------------------------------------------------"
    echo " [阶段 4/6] USB 固化：mtp,adb + 安装 Magisk 开机脚本"
    echo "------------------------------------------------------------"
    echo
    if ! bash "$ROOT/scripts/system/usb-mtp-adb.sh"; then
        echo "[ERROR] 阶段 4 失败，工作流中止。" >&2
        exit 1
    fi
}

run_phase5() {
    echo
    echo "------------------------------------------------------------"
    echo " [阶段 5/6] 认证固化：先固化本机公钥，再切模式 A（密钥认证）"
    echo "------------------------------------------------------------"
    echo
    if ! bash "$ROOT/scripts/system/adb-auth-a.sh"; then
        echo "[ERROR] 阶段 5 失败，工作流中止（不影响阶段 4 已完成的固化）。" >&2
        exit 1
    fi
    export WF_KEY_ENSURED=1
}

run_phase6() {
    echo
    echo "------------------------------------------------------------"
    echo " [阶段 6/6] 投屏验证（可选）"
    echo "------------------------------------------------------------"
    ANSWER=""
    if [ -t 0 ]; then
        read -r -p "是否立即启动 scrcpy 投屏 [Y/N，默认 N]: " ANSWER || ANSWER="N"
    else
        ANSWER="N"
    fi
    case "$ANSWER" in
        [Yy]*) bash "$ROOT/scripts/tools/cast.sh" ;;
        *) echo "[i] 已跳过投屏。" ;;
    esac
}

finish() {
    echo
    echo "============================================================"
    echo " 工作流结束。当前设备状态："
    echo "============================================================"
    "$ADB" devices
    echo
    echo "[i] 已固化的内容："
    echo "[i]   - persist.sys.usb.config = mtp,adb（USB 同时提供 MTP 与 adb）"
    echo "[i]   - /data/adb/service.d/99-adb-auto.sh（开机自动恢复公钥/补 adb/5555 常驻）"
    echo "[i]   - 本机公钥已写入 adb_keys 与 /data/adb/adb_pubkey.txt（无需再点“一律允许”）"
    echo "[i]   - 认证模式 A（仅 adb_keys 中的公钥可连接）"
    echo "[i] 以后日常使用：bash scripts/system/adb-auth-a.sh 自动恢复无线连接，bash scripts/tools/cast.sh 投屏。"
}

if [ "$STATE" = "device" ]; then
    echo "[i] 设备已在系统态，跳过阶段 1/2/3，直接进入系统态固化。"
    run_phase4
    run_phase5
    run_phase6
    finish
    exit 0
fi

# ================= 1 + 2 TWRP =================
echo "------------------------------------------------------------"
echo " [阶段 1/6] TWRP 引导：解密 + 写公钥 + usb config + 模式 A"
echo "------------------------------------------------------------"
echo
if ! bash "$ROOT/scripts/twrp/twrp-bootstrap.sh"; then
    echo "[ERROR] 阶段 1 失败，工作流中止。请根据上方输出排查后重跑本脚本。" >&2
    exit 1
fi

echo
echo "------------------------------------------------------------"
echo " [阶段 2/6] 重启进系统并等待 adb 就绪"
echo "------------------------------------------------------------"
echo "[*] 发送 reboot（进入系统）..."
"$ADB" reboot

TRIES=0
while :; do
    TRIES=$((TRIES + 1))
    if [ "$TRIES" -gt 100 ]; then
        echo "[ERROR] 等待超时（约 5 分钟）。请确认手机已开机并解锁后，单独重跑阶段 4/5：" >&2
        echo "[ERROR]   scripts/system/usb-mtp-adb.sh" >&2
        echo "[ERROR]   scripts/system/adb-auth-a.sh（末尾会自动恢复无线连接）" >&2
        exit 1
    fi
    sleep 3
    scan_devices
    if [ "$STATE" = "device" ]; then
        echo "[OK] 设备 $DEV 已就绪（系统态）。"
        export WF_DEV="$DEV"
        break
    fi
    printf '.'
done
echo
echo

# ================= 3 验收 =================
echo "------------------------------------------------------------"
echo " [阶段 3/6] 验收：开机兜底是否已自动固化"
echo "------------------------------------------------------------"
echo
SYS_OK=1
P1="$("$ADB" -s "$DEV" shell getprop persist.sys.usb.config 2>/dev/null | tr -d '\r\n')"
P2="$("$ADB" -s "$DEV" shell getprop service.adb.tcp.port 2>/dev/null | tr -d '\r\n')"
P3="$("$ADB" -s "$DEV" shell getprop sys.usb.state 2>/dev/null | tr -d '\r\n')"
case "$P1" in *mtp*) ;; *) SYS_OK=0 ;; esac
case "$P2" in *5555*) ;; *) SYS_OK=0 ;; esac
case "$P3" in *adb*) ;; *) SYS_OK=0 ;; esac

if [ "$SYS_OK" -eq 1 ]; then
    echo "[OK] 开机兜底已自动完成固化：persist.sys.usb.config=$P1  5555=$P2  sys.usb.state=$P3"
    echo "[i] 跳过阶段 4/5（如需强制重固化，单独运行 scripts/system/usb-mtp-adb.sh）。"
    echo
    echo "[*] 阶段 5：确认本机公钥已固化（重启后免确认连接的关键）"
    if bash "$ROOT/lib/_ensure_local_auth.sh" "$DEV"; then
        echo "[OK] 本机公钥已固化到 adb_keys 与开机公钥源。"
        export WF_KEY_ENSURED=1
    else
        echo "[WARN] 本机公钥固化失败，重启后可能无法直接 adb 连接。" >&2
    fi
    run_phase6
    finish
    exit 0
fi

echo "[i] 开机兜底未完全生效（persist=$P1  port=$P2  state=$P3），执行阶段 4/5 幂等修复。"
run_phase4
run_phase5
run_phase6
finish
exit 0
