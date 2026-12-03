#!/system/bin/sh
# ============================================================================
# twrp_auth.sh - TWRP(recovery) 环境下的 adb 认证/授权逻辑
#
# 由 PC 端 twrp-bootstrap.bat / adb-auth-a.bat / adb-auth-b.bat 通过
#   adb shell sh /data/local/tmp/twrp_auth.sh <子命令>
# 调用。适用于 TWRP：TWRP 自身即 root，无需 su；不依赖 Magisk / resetprop。
#
# 子命令：
#   install-key   从 /data/local/tmp/twrp_adb_pubkey.txt 安装本机公钥到
#                 /data/misc/adb/adb_keys（幂等），并修正属主/权限/SELinux 标签
#   a             切到模式 A（密钥认证）：保留 adb_keys，ro.adb.secure=1
#   b             切到模式 B（尝试免认证）：尽力把 ro.adb.secure 置 0
#   config        写入 USB 配置：persist.sys.usb.config=adb、无线 adb 5555
#   install-autoboot  把 /data/local/tmp/99-adb-auto.sh 安装到 /data/adb/service.d/
#                 （Magisk 开机兜底：补 adb_enabled、USB 补 adb、5555、公钥恢复）。
#                 TWRP 自身 root 且 data 解密后 /data/adb 可写，因此**在 TWRP 阶段
#                 即可完成安装**，不依赖系统态 adb 通道（否则开机 adb 不通时死锁）。
#   status        打印当前认证相关状态（只读）
#
# 注意：ro.adb.secure 是只读属性。有 resetprop 才能真改；TWRP 通常没有，
#       setprop 仅对当前 recovery 会话有效。Android 系统里要真正免认证仍需
#       Magisk 的 resetprop。脚本对失败做容错并给出说明，不静默。
# ============================================================================

LOG=/data/local/tmp/twrp_auth.log
KEYFILE=/data/misc/adb/adb_keys
PUBFILE=/data/local/tmp/twrp_adb_pubkey.txt
AUTOFILE=/data/local/tmp/99-adb-auto.sh
AUTODST=/data/adb/service.d/99-adb-auto.sh
PUBSRC=/data/adb/adb_pubkey.txt

log() {
    echo "[twrp_auth] $*"
    echo "[twrp_auth] $*" >> "$LOG" 2>/dev/null
}

# 尽力设置属性：优先 resetprop（可改 ro.*），其次 setprop（仅运行期）
set_prop() {
    _k="$1"; _v="$2"
    if command -v resetprop >/dev/null 2>&1; then
        if resetprop "$_k" "$_v" >/dev/null 2>&1; then
            log "resetprop $_k=$_v"
            return 0
        fi
    fi
    if setprop "$_k" "$_v" >/dev/null 2>&1; then
        log "setprop $_k=$_v (运行期；ro.* 可能未生效)"
        return 0
    fi
    log "WARN: 无法设置 $_k=$_v"
    return 1
}

fix_key_perms() {
    [ -f "$KEYFILE" ] || return 1
    chown system:shell "$KEYFILE" 2>/dev/null || chown root:shell "$KEYFILE" 2>/dev/null
    chmod 640 "$KEYFILE" 2>/dev/null
    chcon u:object_r:adb_keys_file:s0 "$KEYFILE" 2>/dev/null || true
    sync
}

install_key() {
    if [ ! -f "$PUBFILE" ]; then
        log "ERROR: 找不到公钥 $PUBFILE（PC 端未 push 成功？）"
        return 1
    fi
    NEWLINE=$(grep -v '^[[:space:]]*$' "$PUBFILE" | head -n 1)
    if [ -z "$NEWLINE" ]; then
        log "ERROR: 公钥文件为空"
        return 1
    fi
    # 取公钥 blob 的前 40 个字符作为去重指纹
    FP=$(echo "$NEWLINE" | awk '{print $1}' | cut -c1-40)
    [ -n "$FP" ] || { log "ERROR: 无法解析公钥指纹"; return 1; }

    mkdir -p /data/misc/adb 2>/dev/null
    [ -f "$KEYFILE" ] || : > "$KEYFILE" 2>/dev/null
    if grep -F "$FP" "$KEYFILE" >/dev/null 2>&1; then
        log "公钥已存在（fp=$FP），跳过写入"
    else
        echo "$NEWLINE" >> "$KEYFILE"
        log "公钥已写入 $KEYFILE（fp=$FP）"
    fi
    fix_key_perms || { log "ERROR: 无法修正 adb_keys 权限"; return 1; }

    # 同步一份到开机公钥源，供 Android 启动后的 Magisk 脚本兜底恢复
    cp "$KEYFILE" /data/adb/adb_pubkey.txt 2>/dev/null || true
    log "install-key 完成"
}

mode_a() {
    if [ -f "$KEYFILE" ]; then
        fix_key_perms || log "WARN: adb_keys 权限修正失败"
    else
        log "WARN: $KEYFILE 不存在，请先运行 install-key"
    fi
    set_prop ro.adb.secure 1
    log "模式 A：保留密钥认证，ro.adb.secure=1"
}

mode_b() {
    set_prop ro.adb.secure 0 || true
    log "模式 B 已请求。"
    log "说明：TWRP 的 adbd 通常本就不校验认证；回到 Android 后若要真正免认证，"
    log "      仍需 Magisk 的 resetprop。实测目标机型上 B 的免认证效果不成立。"
}

install_autoboot() {
    if [ ! -d /data/adb ]; then
        log "ERROR: /data/adb 不可访问（data 未解密？），无法安装开机脚本"
        return 1
    fi
    if [ ! -f "$AUTOFILE" ]; then
        log "ERROR: 找不到 $AUTOFILE（PC 端未 push 99-adb-auto.sh？）"
        return 1
    fi
    if [ ! -d /data/adb/magisk ] && [ ! -f /data/adb/magisk.db ]; then
        log "WARN: 未检测到 Magisk（/data/adb/magisk 缺失），service.d 脚本可能不会被执行"
    fi
    mkdir -p /data/adb/service.d 2>/dev/null
    cp "$AUTOFILE" "$AUTODST" || { log "ERROR: cp 到 service.d 失败"; return 1; }
    chmod 755 "$AUTODST" 2>/dev/null
    chown root:root "$AUTODST" 2>/dev/null
    if sh -n "$AUTODST" 2>/dev/null; then
        log "开机兜底脚本已安装：$AUTODST（语法 OK）"
    else
        log "WARN: $AUTODST 语法校验未通过或当前 sh 不支持 -n"
    fi
    # 确保开机公钥源包含本机公钥（Magisk 脚本用它恢复 adb_keys）
    if [ -s "$PUBFILE" ]; then
        NEWLINE=$(grep -v '^[[:space:]]*$' "$PUBFILE" | head -n 1)
        FP=$(echo "$NEWLINE" | awk '{print $1}' | cut -c1-40)
        if [ -n "$FP" ]; then
            mkdir -p /data/adb 2>/dev/null
            [ -f "$PUBSRC" ] || : > "$PUBSRC" 2>/dev/null
            if ! grep -F "$FP" "$PUBSRC" >/dev/null 2>&1; then
                echo "$NEWLINE" >> "$PUBSRC"
                log "本机公钥已追加到 $PUBSRC"
            fi
        fi
    fi
    sync
    log "install-autoboot 完成"
}

do_config() {
    set_prop persist.sys.usb.config adb
    set_prop service.adb.tcp.port 5555
    log "config 完成：USB=adb，无线 adb=5555（当会话有效）"
    log "说明：persist 属性能否跨重启持久化取决于 ROM；系统启动后的持久化"
    log "      由 /data/adb/service.d/99-adb-auto.sh（Magisk）兜底。"
}

do_status() {
    echo "--- twrp_auth status ---"
    echo -n "ro.adb.secure        = "; getprop ro.adb.secure 2>/dev/null || echo "?"
    echo -n "persist.usb.config   = "; getprop persist.sys.usb.config 2>/dev/null || echo "?"
    echo -n "service.adb.tcp.port = "; getprop service.adb.tcp.port 2>/dev/null || echo "?"
    echo -n "adb_keys             = "; if [ -f "$KEYFILE" ]; then wc -l < "$KEYFILE"; else echo "MISSING"; fi
    echo -n "resetprop available  = "; command -v resetprop >/dev/null 2>&1 && echo yes || echo no
    echo -n "data decrypted       = "; [ -d /data/misc/adb ] && echo yes || echo no
    echo -n "magisk               = "; if [ -d /data/adb/magisk ] || [ -f /data/adb/magisk.db ]; then echo yes; else echo no; fi
    echo -n "autoboot script      = "; [ -f "$AUTODST" ] && echo yes || echo no
    echo -n "persist.file         = "; if [ -f /data/property/persistent_properties ]; then
        strings /data/property/persistent_properties 2>/dev/null | grep -A1 '^persist.sys.usb.config$' | tail -n 1 || echo "(usb.config 未落盘)"
    else
        echo missing
    fi
}

case "$1" in
    install-key) install_key ;;
    a|A)         mode_a ;;
    b|B)         mode_b ;;
    config)      do_config ;;
    install-autoboot) install_autoboot ;;
    status)      do_status ;;
    *)
        echo "usage: twrp_auth.sh {install-key|a|b|config|install-autoboot|status}"
        exit 2
        ;;
esac

exit 0
