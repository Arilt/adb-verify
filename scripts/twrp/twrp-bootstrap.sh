#!/usr/bin/env bash
# ============================================================
# twrp-bootstrap.sh - macOS/Linux TWRP ADB bootstrap.
# Equivalent of scripts/twrp/twrp-bootstrap.bat.
#
# Usage:
#   bash scripts/twrp/twrp-bootstrap.sh [password] [password2]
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

echo "============================================================"
echo " TWRP ADB Bootstrap (macOS/Linux)"
echo "============================================================"

pick_device || exit 1

get_password "${1:-}" || exit 1

echo
echo "[*] 正在解密 data 主用户（twrp decrypt）..."
"$ADB" -s "$TWRP_DEV" shell "twrp decrypt $(shell_quote "$TWRP_PASS")"
wait_device 30 || {
    echo "[ERROR] 解密后设备未重新上线，已中止。" >&2
    exit 1
}

echo
echo "[*] 检测是否存在第二用户（用户10 / 分身空间）..."
check_user2 || exit 1
if [ "$HAS_USER2" = "1" ]; then
    echo "[i] 检测到第二用户（用户10）。其解锁密码与主用户不同。"
    ANSWER=""
    if [ -t 0 ]; then
        read -r -p "是否需要解锁第二用户？[Y/N，默认 N]: " ANSWER || ANSWER="N"
    else
        ANSWER="N"
    fi
    case "$ANSWER" in
        [Yy]*)
            if get_password2 "${2:-}"; then
                echo "[*] 正在解密第二用户（twrp decrypt）..."
                "$ADB" -s "$TWRP_DEV" shell "twrp decrypt $(shell_quote "$TWRP_PASS2")"
                echo "[i] 第二用户解锁命令已执行。"
                wait_device 30 || echo "[WARN] 第二用户解密后设备暂未上线，继续校验。" >&2
            else
                echo "[WARN] 未取得第二用户密码，跳过第二用户解锁。" >&2
            fi
            ;;
        *)
            echo "[i] 已跳过第二用户解锁，继续后续流程。"
            ;;
    esac
else
    echo "[i] 未检测到第二用户，跳过。"
fi

echo
echo "[*] 校验解密状态..."
if ! check_decrypted; then
    if [ "$HAS_USER2" = "1" ]; then
        echo "[WARN] 目录级校验未通过。若 TWRP 屏幕显示 Data 分区已成功解密，" >&2
        echo "[WARN] 多为双用户场景：用户0成功、用户10失败造成的视图判定偏差。" >&2
        echo "[WARN] 也可能是密码错误，或 TWRP 对 FBE 支持不佳。" >&2
    fi
    CONTINUE_ANYWAY=""
    if [ -t 0 ]; then
        read -r -p "是否仍继续写入公钥等后续步骤？[Y/N，默认 N]: " CONTINUE_ANYWAY || CONTINUE_ANYWAY="N"
    else
        CONTINUE_ANYWAY="N"
    fi
    case "$CONTINUE_ANYWAY" in
        [Yy]*) echo "[i] 继续后续步骤。" ;;
        *)
            echo "[ERROR] 已中止。若确为密码错误，请用正确密码重跑本脚本。" >&2
            echo "[i] 也可用 adb shell sh /data/local/tmp/twrp_auth.sh status 观察。"
            exit 1
            ;;
    esac
fi

echo
echo "[*] 推送辅助脚本与本机公钥..."
push_helper || exit 1

SH=/data/local/tmp/twrp_auth.sh

echo
echo "[*] 写入本机公钥到 /data/misc/adb/adb_keys ..."
"$ADB" -s "$TWRP_DEV" shell "sh $SH install-key"

echo
echo "[*] 设置 USB=adb 与 adb 5555 ..."
"$ADB" -s "$TWRP_DEV" shell "sh $SH config"

echo
echo "[*] 切换认证模式 A ..."
"$ADB" -s "$TWRP_DEV" shell "sh $SH a"

echo
echo "[*] 安装开机兜底脚本到 Magisk service.d（不依赖系统态 adb）..."
"$ADB" -s "$TWRP_DEV" shell "sh $SH install-autoboot"

echo
echo "[*] 状态校验："
"$ADB" -s "$TWRP_DEV" shell "sh $SH status"

echo
echo "============================================================"
echo " 完成，请查看 adb 设备列表："
echo "============================================================"
"$ADB" devices
echo
echo "[i] 若仍未授权，重启前请确认本机公钥已写入；"
echo "[i] 模式切换见 scripts/system/adb-auth-a.sh / adb-auth-b.bat"
echo "[i] 更多说明见 README.md"
exit 0
