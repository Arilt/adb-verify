#!/usr/bin/env bash
# ============================================================
# _twrp_common.sh - macOS/Linux TWRP public helpers.
#
# Source this file from another script:
#   source "$ROOT/lib/_twrp_common.sh"
#
# Provides:
#   pick_device          -> TWRP_DEV / TWRP_STATE
#   wait_device <sec>    -> wait for TWRP_DEV to reappear
#   get_password [arg]   -> TWRP_PASS
#   get_password2 [arg]  -> TWRP_PASS2
#   check_user2          -> HAS_USER2
#   check_decrypted      -> 0 when /data is accessible
#   push_helper          -> push twrp_auth.sh / pubkey / autoboot script
#   _push_file <src> <dst>
#   shell_quote <text>   -> single-quoted string for adb shell
#
# The semantics mirror lib/_twrp_common.bat on Windows.
# ============================================================
set -uo pipefail

_TWRP_COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
_TWRP_ROOT="$(cd "$_TWRP_COMMON_DIR/.." && pwd)"
SECRET_FILE="${_TWRP_ROOT}/scripts/twrp/twrp_secret.json"

# ------------------------------------------------------------
# Resolve python3/python for JSON parsing and key management.
# ------------------------------------------------------------
find_python() {
    command -v python3 2>/dev/null || command -v python 2>/dev/null || true
}

# ------------------------------------------------------------
# Quote text for a remote Android/toybox shell command.
# ------------------------------------------------------------
shell_quote() {
    local s="$1"
    local out="'"
    local ch
    while [ -n "$s" ]; do
        ch="${s%"${s#?}"}"
        s="${s#?}"
        if [ "$ch" = "'" ]; then
            out="${out}'\\''"
        else
            out="${out}${ch}"
        fi
    done
    printf "%s'" "$out"
}

# ------------------------------------------------------------
# Read a field from scripts/twrp/twrp_secret.json without echoing it.
# ------------------------------------------------------------
json_field() {
    local field="$1"
    local py
    py="$(find_python)"
    [ -n "$py" ] || return 1
    [ -f "$SECRET_FILE" ] || return 1
    "$py" - "$SECRET_FILE" "$field" <<'PY'
import json
import sys

path, field = sys.argv[1], sys.argv[2]
try:
    with open(path, "r", encoding="utf-8-sig") as fh:
        data = json.load(fh)
    value = data.get(field, "")
    if value is None:
        value = ""
    value = str(value).strip()
except Exception:
    value = ""
if value:
    sys.stdout.write(value)
    sys.exit(0)
sys.exit(1)
PY
}

# ------------------------------------------------------------
# Read a secret from the terminal without echoing it.
# ------------------------------------------------------------
read_secret() {
    local prompt="$1"
    local value=""
    local restore_echo=0

    printf '%s' "$prompt" >&2
    if [ -t 0 ] && stty -echo 2>/dev/null; then
        restore_echo=1
        trap 'stty echo 2>/dev/null || true; exit 130' INT
        trap 'stty echo 2>/dev/null || true; exit 143' TERM
    fi
    IFS= read -r value || true
    if [ "$restore_echo" -eq 1 ]; then
        stty echo 2>/dev/null || true
        trap - INT TERM
    fi
    printf '\n' >&2
    [ -n "$value" ] || return 1
    printf '%s' "$value"
}

# ------------------------------------------------------------
# Pick an adb device. Recovery wins over system mode.
# ------------------------------------------------------------
pick_device() {
    TWRP_DEV=""
    TWRP_STATE=""

    if [ -n "${WF_DEV:-}" ] && [ -n "${ADB:-}" ]; then
        local state
        state="$("$ADB" devices 2>/dev/null | awk -v s="$WF_DEV" '$1 == s {print $2; exit}')"
        case "$state" in
            device|recovery|sideload)
                TWRP_DEV="$WF_DEV"
                TWRP_STATE="$state"
                ;;
        esac
    fi

    if [ -z "$TWRP_DEV" ]; then
        local want serial
        for want in recovery device; do
            serial="$("$ADB" devices 2>/dev/null | awk -v st="$want" '$2 == st {print $1; exit}')"
            if [ -n "$serial" ]; then
                TWRP_DEV="$serial"
                TWRP_STATE="$want"
                break
            fi
        done
    fi

    if [ -z "$TWRP_DEV" ]; then
        echo "[ERROR] 未找到可用的 adb 设备（需要状态为 recovery 或 device）。" >&2
        "$ADB" devices >&2
        echo "[提示] 若显示 unauthorized：请在手机上确认允许 USB 调试。" >&2
        echo "[提示] TWRP 中需先在 Mount 里开启 Enable ADB。" >&2
        return 1
    fi

    echo "[i] 目标设备: $TWRP_DEV  状态: $TWRP_STATE"
    export TWRP_DEV TWRP_STATE
    return 0
}

# ------------------------------------------------------------
# Wait for TWRP_DEV to reappear. Accept recovery/device/sideload.
# ------------------------------------------------------------
wait_device() {
    local max_sec="${1:-60}"
    local tries=0
    local max_tries=$((max_sec / 2))
    local state=""

    [ "$max_tries" -ge 5 ] || max_tries=5

    while :; do
        state="$("$ADB" devices 2>/dev/null | awk -v s="$TWRP_DEV" '$1 == s {print $2; exit}')"
        case "$state" in
            recovery|device|sideload)
                return 0
                ;;
        esac
        tries=$((tries + 1))
        if [ "$tries" -ge "$max_tries" ]; then
            echo "[ERROR] 等待设备 $TWRP_DEV 重新上线超时（约 $max_sec 秒）。" >&2
            "$ADB" devices >&2
            return 1
        fi
        sleep 2
    done
}

# ------------------------------------------------------------
# Main TWRP decryption password.
# ------------------------------------------------------------
get_password() {
    local arg="${1:-}"
    TWRP_PASS=""

    if [ -n "$arg" ]; then
        TWRP_PASS="$arg"
        echo "[i] 密码来源: 命令行参数"
        return 0
    fi

    if TWRP_PASS="$(json_field password)"; then
        echo "[i] 密码来源: scripts/twrp/twrp_secret.json"
        return 0
    fi

    if TWRP_PASS="$(read_secret '[*] 请输入 TWRP 解密密码（输入时不显示，回车结束）：')"; then
        echo "[i] 密码来源: 交互输入（隐藏）"
        return 0
    fi

    echo "[ERROR] 未获得 TWRP 密码，无法解密。" >&2
    echo "[ERROR] 可通过参数、twrp_secret.json 或交互输入提供。" >&2
    return 1
}

# ------------------------------------------------------------
# Second-user decryption password.
# ------------------------------------------------------------
get_password2() {
    local arg="${1:-}"
    TWRP_PASS2=""

    if [ -n "$arg" ]; then
        TWRP_PASS2="$arg"
        echo "[i] 第二用户密码来源: 命令行参数"
        return 0
    fi

    if TWRP_PASS2="$(json_field password2)"; then
        echo "[i] 第二用户密码来源: scripts/twrp/twrp_secret.json"
        return 0
    fi

    if TWRP_PASS2="$(read_secret '[*] 请输入第二用户（用户10）解密密码（输入时不显示，回车结束）：')"; then
        echo "[i] 第二用户密码来源: 交互输入（隐藏）"
        return 0
    fi

    echo "[ERROR] 未获得第二用户密码，无法解锁第二用户。" >&2
    return 1
}

# ------------------------------------------------------------
# Detect user 10. Empty responses are retried before assuming no user.
# ------------------------------------------------------------
check_user2() {
    HAS_USER2=0
    local tries=0
    local result=""

    while :; do
        if [ "$TWRP_STATE" = "recovery" ]; then
            result="$("$ADB" -s "$TWRP_DEV" shell \
                'if [ -f /data/system/users/10.xml ] || [ -d /data/user/10 ]; then echo USER2_YES; else echo USER2_NO; fi' \
                2>/dev/null | tr -d '\r\n')"
        else
            result="USER2_NO"
        fi

        case "$result" in
            USER2_YES)
                HAS_USER2=1
                return 0
                ;;
            USER2_NO)
                return 0
                ;;
        esac

        tries=$((tries + 1))
        if [ "$tries" -ge 3 ]; then
            echo "[WARN] 第二用户检测无有效结果，按“无第二用户”继续。" >&2
            return 0
        fi
        echo "[WARN] 第二用户检测无响应，等待设备恢复后重试..." >&2
        sleep 2
        wait_device 30 || return 1
    done
}

# ------------------------------------------------------------
# Verify that /data is accessible. Empty responses are retried.
# ------------------------------------------------------------
check_decrypted() {
    local tries=0
    local result=""

    while :; do
        if [ "$TWRP_STATE" = "recovery" ]; then
            result="$("$ADB" -s "$TWRP_DEV" shell \
                'if [ -d /data/misc/adb ] || [ -d /data/data ] || [ -d /data/user/0 ] || [ -d /data/app ]; then echo DECRYPTED; else echo LOCKED; fi' \
                2>/dev/null | tr -d '\r\n')"
        else
            result="DECRYPTED"
        fi

        if [ "$result" = "DECRYPTED" ]; then
            echo "[i] data 已解密"
            return 0
        fi

        tries=$((tries + 1))
        if [ "$tries" -ge 3 ]; then
            echo "[ERROR] data 分区未解密（无法读取 /data 下的目录）。" >&2
            echo "[ERROR] 请先执行解密：adb shell twrp decrypt <密码>" >&2
            echo "[ERROR] 解密是会话级的，重启进 TWRP 后需重新执行。" >&2
            return 1
        fi
        echo "[WARN] 校验未通过（结果: ${result:-空}），等待设备恢复后重试..." >&2
        sleep 2
        wait_device 30 || return 1
    done
}

# ------------------------------------------------------------
# Push one file; wait and retry once if the first push fails.
# ------------------------------------------------------------
_push_file() {
    local src="$1"
    local dst="$2"

    if "$ADB" -s "$TWRP_DEV" push "$src" "$dst"; then
        return 0
    fi

    echo "[WARN] push 失败，等待设备重新上线后自动重试..." >&2
    wait_device 60 || return 1
    "$ADB" -s "$TWRP_DEV" push "$src" "$dst"
}

# ------------------------------------------------------------
# Normalize a shell script to LF before pushing to Android/TWRP.
# ------------------------------------------------------------
_normalize_lf() {
    local src="$1"
    local tmp
    tmp="$(mktemp "${TMPDIR:-/tmp}/adb-verify-lf.XXXXXX")" || return 1
    tr -d '\r' < "$src" > "$tmp"
    printf '%s' "$tmp"
}

# ------------------------------------------------------------
# Push twrp_auth.sh, local adb public key and autoboot script.
# ------------------------------------------------------------
push_helper() {
    wait_device 30 || return 1
    "$ADB" -s "$TWRP_DEV" shell 'mkdir -p /data/local/tmp' >/dev/null 2>&1 || true

    local pub_src="${ADB_PUB:-$HOME/.android/adbkey.pub}"
    if [ -n "${ADB_PUB:-}" ]; then
        pub_src="$ADB_PUB"
    else
        pub_src="$HOME/.android/adbkey.pub"
    fi
    if [ ! -f "$pub_src" ]; then
        echo "[ERROR] 找不到本机 adb 公钥：$pub_src" >&2
        echo "[ERROR] 可用 ADB_PUB=路径 指定。" >&2
        return 1
    fi

    local sh_src="$_TWRP_ROOT/scripts/twrp/twrp_auth.sh"
    local auto_src="$_TWRP_ROOT/scripts/system/99-adb-auto.sh"
    local sh_lf="" auto_lf="" rc=0

    [ -f "$sh_src" ] || { echo "[ERROR] 缺少 $sh_src" >&2; return 1; }
    sh_lf="$(_normalize_lf "$sh_src")" || return 1
    _push_file "$sh_lf" /data/local/tmp/twrp_auth.sh || rc=1
    rm -f "$sh_lf"

    if [ "$rc" -eq 0 ]; then
        if [ -f "$auto_src" ]; then
            auto_lf="$(_normalize_lf "$auto_src")" || return 1
            _push_file "$auto_lf" /data/local/tmp/99-adb-auto.sh || echo "[WARN] push 99-adb-auto.sh 失败，跳过开机兜底脚本安装。" >&2
            rm -f "$auto_lf"
        else
            echo "[WARN] 缺少 $auto_src，跳过开机兜底脚本安装。" >&2
        fi
    fi

    if [ "$rc" -ne 0 ]; then
        echo "[ERROR] push twrp_auth.sh 失败。" >&2
        return 1
    fi

    _push_file "$pub_src" /data/local/tmp/twrp_adb_pubkey.txt || {
        echo "[ERROR] push 本机公钥失败：$pub_src" >&2
        return 1
    }

    "$ADB" -s "$TWRP_DEV" shell 'chmod 755 /data/local/tmp/twrp_auth.sh' >/dev/null 2>&1 || true
    echo "[i] 辅助脚本与公钥已推送"
    echo "[i] 本机公钥: $pub_src"
    return 0
}
