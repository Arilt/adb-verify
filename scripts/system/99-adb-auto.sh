#!/system/bin/sh
# Magisk late_start service script
# 目的：每次开机后自动保证 adb 通道可用
#   0) 恢复 adb_keys 公钥（MIUI 每次开机重建 adb_keys，会把手写公钥冲掉，
#      未解锁时又无法点授权弹窗 —— 必须开机自动补回，否则 unauthorized）
#   1) Settings.Global.adb_enabled = 1（MIUI 开机不会自动应用，必须补一次）
#   2) USB 复合设备包含 adb（否则只剩 MTP，PC 认不到 adb）
#   3) adbd 监听 TCP 5555（无线调试，无需 USB 即可连接）
#
# 安装方式（由 usb-mtp-adb.bat 自动完成，也可手动）：
#   adb push 99-adb-auto.sh /data/local/tmp/
#   adb shell "su -c 'mkdir -p /data/adb/service.d &&
#     cp /data/local/tmp/99-adb-auto.sh /data/adb/service.d/ &&
#     chmod 755 /data/adb/service.d/99-adb-auto.sh &&
#     chown root:root /data/adb/service.d/99-adb-auto.sh &&
#     rm -f /data/local/tmp/99-adb-auto.sh'"
#
# 公钥源：/data/adb/adb_pubkey.txt（PC 端公钥，11月10日写入）

PUB=/data/adb/adb_pubkey.txt
AK=/data/misc/adb/adb_keys

until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done
sleep 5

# 0) 恢复 adb_keys 公钥（源缺失则跳过）
if [ -s "$PUB" ]; then
    mkdir -p /data/misc/adb
    [ -f "$AK" ] || : > "$AK"
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        fp=$(echo "$line" | awk '{print $1}' | cut -c1-40)
        [ -n "$fp" ] || continue
        grep -qF "$fp" "$AK" 2>/dev/null || echo "$line" >> "$AK"
    done < "$PUB"
    chown system:shell "$AK"
    chmod 640 "$AK"
    chcon u:object_r:adb_keys_file:s0 "$AK" 2>/dev/null
    setprop ctl.restart adbd 2>/dev/null
fi

# 1) 调试开关
settings put global adb_enabled 1

# 2) USB 功能补上 adb，保留 MTP 以便传文件
#    persist 无条件纠正为 mtp,adb：TWRP 会话里的 resetprop 可能把落盘值
#    污染成仅 "adb"，此时旧逻辑（sys.usb.config 含 adb 则跳过）不会纠正它
setprop persist.sys.usb.config mtp,adb
case "$(getprop sys.usb.config)" in
    *adb*) ;;
    *)
        setprop sys.usb.config mtp,adb
        ;;
esac

# 3) 无线 adb 端口
setprop service.adb.tcp.port 5555
if ! netstat -ln 2>/dev/null | grep -q ':5555'; then
    stop adbd
    sleep 1
    start adbd
fi
