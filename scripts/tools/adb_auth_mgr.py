#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
adb_auth_mgr.py - ADB 信任主机授权管理工具

在【已获得合法授权】的 Android 设备上，管理 adb 的信任主机公钥：
  * list    读取并列出设备已信任的主机公钥（永久 adb_keys + 临时 adb_temp_keys）
  * verify  校验指定公钥是否已获授权
  * add          将指定公钥写入授权存储，使对应主机获得永久、免确认授权
  * ensure-local 把当前电脑公钥同步固化到永久层与开机公钥源（修复"弹窗确认未勾选一律允许"）
  * export       导出已信任公钥到本地文件
  * remove       统一移除/清理公钥：<序号|指纹前缀|all>（原 remove+purge 合并，谨慎使用）

术语说明：
  ADB 所谓"授权证书"并非 X.509 证书，而是主机 RSA 密钥对的【公钥】，
  以 AOSP RSAPublicKey 结构序列化后做 base64，存为一行文本。

用法：
  python adb_auth_mgr.py --help
  python adb_auth_mgr.py list
  python adb_auth_mgr.py verify C://Users//me//.android//adbkey.pub       # Windows
  python3 adb_auth_mgr.py verify ~/.android/adbkey.pub               # macOS/Linux
  python adb_auth_mgr.py add   C:\\Users\\me\\.android\\adbkey.pub --comment "MyPC@Desk"
  python adb_auth_mgr.py add   newhost.pub --dry-run
  python adb_auth_mgr.py ensure-local   # 弹窗点过确定后，固化本机公钥

安全提示：写入公钥 = 把该主机的私钥等效为设备 shell 钥匙（root 设备上是 root 钥匙）。
          只写入你本人持有私钥、且确实信任的主机公钥。
"""

import argparse
import base64
import hashlib
import time

import os
import re
import subprocess
import sys
import tempfile
from datetime import datetime

# ---------- 基础配置 ----------
_HERE = os.path.dirname(os.path.abspath(__file__))
# 项目根目录（scripts/tools/ 向上两级），platform-tools 与备份目录都在根下
_ROOT = os.path.dirname(os.path.dirname(_HERE))
ADB_NAME = "adb.exe" if os.name == "nt" else "adb"
LOCAL_ADB = os.path.join(_ROOT, "platform-tools", ADB_NAME)
# ADB kept for backward compatibility / external override; actual calls use resolve_adb().
ADB = os.environ.get("ADB_BIN", LOCAL_ADB)
KEYS_PATH = "/data/misc/adb/adb_keys"                 # 永久授权（明文文本）
TEMP_KEYS_PATH = "/data/misc/adb/adb_temp_keys.xml"   # 临时授权（ABX 二进制 XML）
PUB_PATH = "/data/adb/adb_pubkey.txt"              # 开机兜底公钥源（99-adb-auto.sh 每次开机整份追加到 adb_keys）
PERSIST_PUB = "/data/adb/adb_pubkey.txt"              # Magisk 开机脚本的公钥源（若存在则同步）
BACKUP_DIR = os.path.join(_ROOT, "adb_auth_backups")
# TWRP 模式（--twrp）：设备处于 recovery 状态。TWRP 的 adb shell 本身即 root（无需 su），
# data 需已解密（/data/misc/adb 可读）；无 system_server，不存在"框架内存复活"问题。
TWRP_MODE = False

# 修复 Windows 终端中文输出
try:
    if sys.stdout.encoding and sys.stdout.encoding.lower().replace("-", "") != "utf8":
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass


# ---------- 通用工具 ----------
def die(msg, code=1):
    print("[ERROR] " + msg)
    sys.exit(code)


_RESOLVED_ADB = None


def _download_platform_tools():
    """Download Google platform-tools for the current OS into ./platform-tools.
    Returns the adb executable path on success, None on failure.
    """
    import platform
    import urllib.request
    import zipfile

    os_key = {"windows": "windows", "linux": "linux", "darwin": "darwin"}.get(
        platform.system().lower())
    if not os_key:
        print("[ERROR] Unsupported OS for adb auto-download: %s" % platform.system())
        return None

    url = "https://dl.google.com/android/repository/platform-tools-latest-%s.zip" % os_key
    dest = os.path.join(_ROOT, "platform-tools")
    tmp = tempfile.mkdtemp(prefix="adb-verify-")
    try:
        print("[*] adb not found. Downloading platform-tools for %s ..." % os_key)
        print("[*] URL: %s" % url)
        zpath = os.path.join(tmp, "platform-tools.zip")
        with urllib.request.urlopen(url, timeout=300) as resp, open(zpath, "wb") as out:
            shutil.copyfileobj(resp, out)
        if os.path.getsize(zpath) < 100000:
            raise RuntimeError("downloaded file too small (likely an error page)")
        print("[*] Extracting ...")
        with zipfile.ZipFile(zpath) as zf:
            zf.extractall(tmp)
        src = os.path.join(tmp, "platform-tools")
        exe = os.path.join(src, ADB_NAME)
        if not os.path.isfile(exe):
            raise RuntimeError("adb executable not found in archive")
        if os.path.isdir(dest):
            shutil.rmtree(dest)
        shutil.copytree(src, dest)
        installed = os.path.join(dest, ADB_NAME)
        if os.name != "nt":
            os.chmod(installed, 0o755)
        print("[OK] adb installed at: %s" % installed)
        return installed
    except Exception as exc:
        print("[ERROR] adb auto-download failed: %s" % exc)
        print("[ERROR] Manual download: %s" % url)
        print("[ERROR] Extract the 'platform-tools' folder into: %s" % dest)
        print("[ERROR] Or set ADB_BIN to the full path of adb and retry.")
        return None
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def resolve_adb():
    """Locate adb; download platform-tools automatically when missing."""
    global _RESOLVED_ADB
    if _RESOLVED_ADB:
        return _RESOLVED_ADB

    # 1) explicit override via ADB_BIN (file or directory)
    env = os.environ.get("ADB_BIN")
    if env:
        if os.path.isfile(env):
            _RESOLVED_ADB = env
        elif os.path.isfile(os.path.join(env, ADB_NAME)):
            _RESOLVED_ADB = os.path.join(env, ADB_NAME)
    # 2) bundled copy next to this script (preferred for distribution)
    if not _RESOLVED_ADB and os.path.isfile(LOCAL_ADB):
        _RESOLVED_ADB = LOCAL_ADB
    # 3) adb on the system PATH
    if not _RESOLVED_ADB:
        found = shutil.which("adb")
        if found:
            _RESOLVED_ADB = found
    # 3.5) macOS: Android Studio 默认 SDK 位置（通常不在 PATH 里）
    if not _RESOLVED_ADB:
        sdk_adb = os.path.expanduser(
            "~/Library/Android/sdk/platform-tools/adb")
        if os.path.isfile(sdk_adb):
            _RESOLVED_ADB = sdk_adb
    # 4) legacy development path (original author's machine)
    if not _RESOLVED_ADB and os.name == "nt":
        legacy = r"F:\platform-tools\adb.exe"
        if os.path.isfile(legacy):
            _RESOLVED_ADB = legacy
    # 5) last resort: auto-download
    if not _RESOLVED_ADB:
        _RESOLVED_ADB = _download_platform_tools()
    if not _RESOLVED_ADB:
        die("adb is unavailable and auto-download failed. "
            "Install platform-tools manually or set ADB_BIN.")
    return _RESOLVED_ADB


def run_adb(argv, capture=True):
    """调用 adb.exe，参数以列表传递，避免 shell 引号问题。"""
    cmd = [ADB] + list(argv)
    try:
        if capture:
            return subprocess.run(cmd, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE)
        return subprocess.run(cmd)
    except FileNotFoundError:
        die("找不到 adb.exe：%s（可用 ADB_BIN 环境变量覆盖）" % ADB)


def wait_device_online(serial, timeout=120):
    """重启 adbd 后轮询等待指定设备重新进入 device 状态。

    小米/HyperOS 上 adbd 重启后 USB 重新枚举可能需要十几秒；固定 sleep 后再
    回读会把"设备暂时不可达"误判成"公钥缺失"，也会让调用方紧接着访问 adb
    时拿到空设备列表。这里按 serial 精确等待，返回 True/False。
    """
    deadline = time.time() + timeout
    dots = 0
    while time.time() < deadline:
        r = run_adb(["devices"])
        out = r.stdout.decode("utf-8", "replace")
        for line in out.splitlines():
            parts = line.split()
            if len(parts) >= 2 and parts[0] == serial and (
                    parts[1] == "device" or (TWRP_MODE and parts[1] == "recovery")):
                return True
        sys.stdout.write(".")
        sys.stdout.flush()
        dots += 1
        if dots % 60 == 0:
            sys.stdout.write("\n")
        time.sleep(1)
    return False


def twrp_preflight(serial):
    """TWRP 模式前置检查：data 必须已解密，否则 /data/misc/adb 不可读写。"""
    r = su(serial, "[ -d /data/misc/adb ] && echo DEC_OK")
    if "DEC_OK" not in r.stdout.decode("utf-8", "replace"):
        die("data 分区未解密（/data/misc/adb 不可读），无法读写公钥存储。\n"
            "请先在 TWRP 中解密：运行 twrp-bootstrap.bat，或 adb shell twrp decrypt <密码>。\n"
            "提示：--twrp 模式仅适用于 TWRP recovery 环境；若设备已在系统态，请去掉 --twrp。")


def pick_device(requested=None):
    ok_states = ("device", "recovery") if TWRP_MODE else ("device",)
    r = run_adb(["devices"])
    out = r.stdout.decode("utf-8", "replace")
    found = []
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1] in ok_states:
            found.append(parts[0])
    if requested:
        # 校验指定的 serial 确实在线，否则后续命令全部 "device not found"，
        # 会被静默当成"读取结果为空"（例如拔掉数据线后仍传 USB 序列号）
        if requested in found:
            if TWRP_MODE:
                twrp_preflight(requested)
            return requested
        die("指定的 --serial %s 不在线（或状态不符）。当前可用设备：%s\n"
            "提示：USB 序列号只在数据线连接时存在；无线连接请用 IP:端口（如 10.0.0.143:5555），"
            "或不传 --serial 自动选择。%s" % (requested, ", ".join(found) if found else "无",
            "TWRP 模式要求设备处于 recovery 状态。" if TWRP_MODE else ""))
    if not found:
        die("没有处于 device 状态的设备。请先连接并授权 adb（adb devices 应显示 device）。")
    if len(found) > 1:
        die("检测到 %d 台设备，请用 --serial 指定：%s" % (len(found), ", ".join(found)))
    serial = found[0]
    if TWRP_MODE:
        twrp_preflight(serial)
    return serial


def su(serial, inner):
    """以 root 在设备上执行 shell 命令。inner 中避免嵌套单引号。

    TWRP 模式下 adb shell 本身就是 root，无需 su -c 包装。"""
    if TWRP_MODE:
        return run_adb(["-s", serial, "shell", inner])
    return run_adb(["-s", serial, "shell", "su -c '%s'" % inner])


def read_remote(serial, path):
    if TWRP_MODE:
        r = run_adb(["-s", serial, "exec-out", "cat %s" % path])
    else:
        r = run_adb(["-s", serial, "exec-out", "su -c 'cat %s'" % path])
    if r.returncode != 0:
        return None
    return r.stdout


def check_root(serial):
    r = su(serial, "id -u")
    return r.stdout.decode("utf-8", "replace").strip() == "0"


# ---------- 公钥解析 ----------
def decode_pub(b64):
    try:
        raw = base64.b64decode(b64, validate=False)
    except Exception:
        return None
    # ADB 公钥 blob 长度一般在 300~700 字节；过小视为无效
    if len(raw) < 100:
        return None
    return raw


def key_id(raw):
    return hashlib.sha256(raw).hexdigest()


def adb_fingerprint(raw):
    """ADB 授权对话框风格指纹：SHA256 前 4 字节，冒号分隔大写。"""
    h = hashlib.sha256(raw).digest()[:4]
    return ":".join("%02X" % b for b in h)


def parse_pub_text(text):
    """从一行或一段文本中提取 (base64, comment)。"""
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        b64 = parts[0]
        comment = " ".join(parts[1:]) if len(parts) > 1 else ""
        if decode_pub(b64) is not None:
            return b64, comment
    return None, None


def parse_pub_file(path):
    if not os.path.isfile(path):
        die("公钥文件不存在：%s" % path)
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        b64, comment = parse_pub_text(f.read())
    if b64 is None:
        die("文件不是有效的 ADB 公钥（应含 base64 编码的 RSAPublicKey）：%s" % path)
    return b64, comment


def get_permanent(serial):
    """读取永久授权 adb_keys，返回 [(b64, comment, raw), ...]。"""
    data = read_remote(serial, KEYS_PATH)
    if data is None:
        return []
    entries = []
    text = data.decode("utf-8", "replace")
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split()
        raw = decode_pub(parts[0]) if parts else None
        if raw is None:
            continue  # 跳过无法解析的垃圾行
        entries.append((parts[0], " ".join(parts[1:]), raw))
    return entries


def get_temporary(serial):
    """从 ABX 二进制 XML 中正则提取临时授权的公钥 base64。"""
    data = read_remote(serial, TEMP_KEYS_PATH)
    if data is None:
        return []
    # ABX 中公钥以明文 base64 内嵌；以 QAAAA 开头（ADB blob 首字节 0x40）
    found = re.findall(rb"QAAAA[A-Za-z0-9+/]{80,}={0,2}", data)
    out = []
    for m in found:
        b64 = m.decode("ascii", "ignore")
        raw = decode_pub(b64)
        if raw is not None:
            out.append((b64, raw))
    # 去重
    seen, uniq = set(), []
    for b64, raw in out:
        k = key_id(raw)
        if k not in seen:
            seen.add(k)
            uniq.append((b64, raw))
    return uniq


def fmt_line(b64, comment):
    return (b64 + (" " + comment if comment else "")).strip()


# ---------- 子命令 ----------
def cmd_list(args):
    serial = pick_device(args.serial)
    perm = get_permanent(serial)
    temp = get_temporary(serial)

    print("=" * 74)
    print("设备: %s" % serial)
    print("永久授权存储: %s  (%d 条)" % (KEYS_PATH, len(perm)))
    print("=" * 74)
    for i, (b64, comment, raw) in enumerate(perm, 1):
        print("[%d] 指纹 %s  sha256:%s" %
              (i, adb_fingerprint(raw), key_id(raw)[:16]))
        print("     blob字节: %d   注释: %s" %
              (len(raw), comment or "(无)"))
        print("     base64: %s..." % b64[:48])
    if not perm:
        print("  (空)")

    print()
    print("=" * 74)
    print("临时授权存储: %s  (%d 条)" % (TEMP_KEYS_PATH, len(temp)))
    print("=" * 74)
    for i, (b64, raw) in enumerate(temp, 1):
        print("[T%d] 指纹 %s  sha256:%s  base64: %s..." %
              (i, adb_fingerprint(raw), key_id(raw)[:16], b64[:40]))
    if not temp:
        print("  (空)")
    print()
    print("[i] 永久授权改 adb_keys；临时授权由系统维护，重启可能重建。")


def cmd_verify(args):
    serial = pick_device(args.serial)
    b64, comment = parse_pub_file(args.pubfile)
    raw = decode_pub(b64)
    kid = key_id(raw)

    perm = get_permanent(serial)
    temp = get_temporary(serial)

    hit_p = next(((i, c) for i, (b, c, r) in enumerate(perm, 1) if key_id(r) == kid), None)
    hit_t = next((i for i, (b, r) in enumerate(temp, 1) if key_id(r) == kid), None)

    print("公钥文件 : %s" % args.pubfile)
    print("指纹     : %s" % adb_fingerprint(raw))
    print("sha256   : %s" % kid)
    print("-" * 60)
    if hit_p:
        print("[OK] 已获【永久】授权：adb_keys 第 %d 条，注释=%s" % (hit_p[0], hit_p[1] or "(无)"))
    else:
        print("[--] 未获永久授权（不在 adb_keys 中）")
    if hit_t:
        print("[i]  临时授权中也存在：第 %d 条" % hit_t)
    else:
        print("[i]  临时授权中不存在")
    if not hit_p:
        print()
        print("如需授权，运行：python %s add %s --comment \"名称\"" %
              (os.path.basename(__file__), args.pubfile))


def backup_raw(serial, remote_path, name):
    """备份设备上任意文件（原始字节）到本地备份目录，返回本地路径；读取失败返回 None。"""
    data = read_remote(serial, remote_path)
    if data is None or not data.strip():
        return None
    os.makedirs(BACKUP_DIR, exist_ok=True)
    ts = datetime.now().strftime("%Y%m%d_%H%M%S")
    local = os.path.join(BACKUP_DIR, "%s.%s.bak" % (name, ts))
    with open(local, "wb") as f:
        f.write(data)
    return local


def get_pub_source(serial):
    """读取开机兜底公钥源，格式与 adb_keys 相同（明文每行一条）。"""
    data = read_remote(serial, PUB_PATH)
    if data is None:
        return []
    entries = []
    for line in data.decode("utf-8", "replace").splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split()
        raw = decode_pub(parts[0]) if parts else None
        if raw is None:
            continue
        entries.append((parts[0], " ".join(parts[1:]), raw))
    return entries


def local_key_ids():
    """本机（运行本工具的 PC）的公钥 key_id 集合，用于 purge 识别"本机"。"""
    ids = []
    cand = os.path.join(os.path.expanduser("~"), ".android", "adbkey.pub")
    if os.path.exists(cand):
        with open(cand, "r", encoding="utf-8") as f:
            parts = f.read().strip().split()
        if parts:
            raw = decode_pub(parts[0])
            if raw is not None:
                ids.append(key_id(raw))
    return ids


def grep_b64_in_file(serial, b64, remote_path):
    """检查远程文件是否包含该公钥 base64 前缀。"""
    r = su(serial, "grep -qF %s %s" % (b64[:24], remote_path))
    return r.returncode == 0


def key_hits_in_layers(serial, target):
    """按 key_id 在三层文件中查找目标公钥，返回 {层名: base64}。

    用 Python 解析而不是 grep 前缀：ABX 临时存储里的 base64 可能被系统重新
    序列化，只有按解码后的 key_id 判断才不会因为换行/编码差异漏检。
    """
    hits = {}
    for b, c, r in get_permanent(serial):
        if key_id(r) == target:
            hits["adb_keys"] = b
            break
    for b, r in get_temporary(serial):
        if key_id(r) == target:
            hits["adb_temp_keys.xml"] = b
            break
    for b, c, r in get_pub_source(serial):
        if key_id(r) == target:
            hits["adb_pubkey.txt"] = b
            break
    return hits


def die_if_still_present(serial, targets, context):
    """文件层删除后立即回读；未删净时中止，避免后续重启造成假成功。"""
    remaining = []
    for target in targets:
        hits = key_hits_in_layers(serial, target)
        if hits:
            fp = ":".join("%02X" % x for x in bytes.fromhex(target)[:4])
            remaining.append("%s (%s)" % (fp, ", ".join(sorted(hits))))
    if remaining:
        die("%s后文件层回读仍发现目标公钥：%s。未继续重启，请先检查备份与权限。" %
            (context, "; ".join(remaining)))


def del_lines_from_text_file(serial, b64, remote_path):
    """从明文行文件中删除包含公钥 base64 前 24 字符的行。
    用 grep -vF 过滤后 cat 回写原文件（保留 inode/属主/权限/SELinux 上下文），
    避免 toybox sed 不支持自定义分隔符的问题。RC<=1 才回写（0=有保留行，1=全被删）。"""
    prefix = b64[:24]
    su(serial, "grep -vF '%s' %s > %s.purge 2>/dev/null; RC=$?; "
               "if [ $RC -le 1 ]; then cat %s.purge > %s; fi; rm -f %s.purge"
               % (prefix, remote_path, remote_path, remote_path, remote_path, remote_path))


def backup_keys(serial, perm):
    os.makedirs(BACKUP_DIR, exist_ok=True)
    ts = datetime.now().strftime("%Y%m%d_%H%M%S")
    path = os.path.join(BACKUP_DIR, "adb_keys.%s.bak" % ts)
    content = "\n".join(fmt_line(b, c) for b, c, r in perm) + "\n"
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)
    print("[i] 已备份原授权列表到: %s" % path)
    return path


def cmd_add(args):
    serial = pick_device(args.serial)
    if not check_root(serial):
        die("写入授权存储需要 root（设备已 root 但当前 shell 未取得 su）。")

    b64, comment = parse_pub_file(args.pubfile)
    if args.comment:
        comment = args.comment
    raw = decode_pub(b64)
    kid = key_id(raw)

    perm = get_permanent(serial)
    for i, (b, c, r) in enumerate(perm, 1):
        if key_id(r) == kid:
            print("[OK] 该公钥已获永久授权（adb_keys 第 %d 条，注释=%s），无需写入。" %
                  (i, c or "(无)"))
            return

    new_line = fmt_line(b64, comment)
    print("[*] 待写入公钥:")
    print("    指纹: %s   sha256: %s" % (adb_fingerprint(raw), kid[:16]))
    print("    注释: %s" % (comment or "(无)"))

    if args.dry_run:
        print("[DRY-RUN] 仅演示，不修改设备。将要写入的行:")
        print("    " + new_line[:120] + "...")
        print("[DRY-RUN] 完整流程：备份 -> 合并去重 -> push 临时文件 -> cp 覆盖 -> "
              "修属主/权限/SELinux -> sync -> 同步开机脚本公钥源 -> 重启 adbd -> 验证")
        return

    # 1) 备份
    backup_keys(serial, perm)

    # 2) 合并（去重 + 追加）
    lines = [fmt_line(b, c) for b, c, r in perm]
    lines.append(new_line)
    content = "\n".join(lines) + "\n"

    local_tmp = os.path.join(tempfile.gettempdir(), "adb_keys.new.%d" % os.getpid())
    with open(local_tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)

    # 3) push 到设备临时位置
    r = run_adb(["-s", serial, "push", local_tmp, "/data/local/tmp/adb_keys.new"])
    if r.returncode != 0:
        os.remove(local_tmp)
        die("push 失败: %s" % r.stderr.decode("utf-8", "replace"))

    # 4) 原子覆盖 + 修权限/属主/SELinux
    inner = ("cp /data/local/tmp/adb_keys.new %s && "
             "chown system:shell %s && chmod 640 %s && "
             "chcon u:object_r:adb_keys_file:s0 %s && "
             "sync && rm -f /data/local/tmp/adb_keys.new" %
             (KEYS_PATH, KEYS_PATH, KEYS_PATH, KEYS_PATH))
    r = su(serial, inner)
    os.remove(local_tmp)
    if r.returncode != 0:
        die("写入 %s 失败: %s" % (KEYS_PATH, r.stderr.decode("utf-8", "replace")))
    print("[OK] 已写入 %s" % KEYS_PATH)

    # 5) 同步 Magisk 开机脚本公钥源（防止 MIUI 开机重建 adb_keys 冲掉）
    chk = su(serial, "test -f %s && echo YES || echo NO" % PERSIST_PUB)
    if chk.stdout.decode("utf-8", "replace").strip() == "YES":
        pub_tmp = os.path.join(tempfile.gettempdir(), "adb_pubkey.add.%d" % os.getpid())
        with open(pub_tmp, "w", encoding="utf-8", newline="\n") as f:
            f.write(new_line + "\n")
        run_adb(["-s", serial, "push", pub_tmp, "/data/local/tmp/adb_pubkey.add"])
        os.remove(pub_tmp)
        su(serial, "cat /data/local/tmp/adb_pubkey.add >> %s && "
                   "chown root:root %s && chmod 600 %s && "
                   "rm -f /data/local/tmp/adb_pubkey.add" %
                   (PERSIST_PUB, PERSIST_PUB, PERSIST_PUB))
        print("[OK] 已同步开机公钥源 %s（重启后自动补回）" % PERSIST_PUB)

    # 6) 重启 adbd 使其重读授权
    su(serial, "setprop ctl.restart adbd")
    print("[*] 已重启 adbd，等待通道恢复...")

    # 7) 验证
    import time
    time.sleep(6)
    run_adb(["kill-server"])
    run_adb(["start-server"])
    time.sleep(1)
    perm2 = get_permanent(serial)
    ok = any(key_id(r) == kid for b, c, r in perm2)
    if ok:
        print("[OK] 验证通过：该公钥已在 %s 中（共 %d 条）。" % (KEYS_PATH, len(perm2)))
        print("[i] 对应主机现在连接应直接为 device，不再弹出授权确认。")
    else:
        print("[WARN] 写入后未在 %s 中回读到该公钥，请检查。" % KEYS_PATH)



def cmd_ensure_local(args):
    """把本机公钥同步写入 adb_keys 与开机公钥源。

    典型场景：手机弹窗只点"确定"、未勾选"一律允许"，MIUI/HyperOS 只在系统内存中
    放行当前连接，adb_keys 与 adb_temp_keys.xml 都不落盘；重启后开机脚本即使启用
    adb，也没有公钥源可恢复，导致再次 unauthorized。当前连接可用时调用本命令即可
    把本机公钥固化到永久层和 /data/adb/adb_pubkey.txt。
    """
    serial = pick_device(args.serial)
    if not check_root(serial):
        die("同步本机公钥需要 root（设备已 root 但当前 shell 未取得 su）。")

    pubfile = args.pubfile or os.path.join(os.path.expanduser("~"), ".android", "adbkey.pub")
    if not os.path.isfile(pubfile):
        die("找不到本机公钥：%s（可用 --pubfile 指定）" % pubfile)
    b64, comment = parse_pub_file(pubfile)
    if args.comment:
        comment = args.comment
    raw = decode_pub(b64)
    kid = key_id(raw)
    line = fmt_line(b64, comment)

    perm = get_permanent(serial)
    pubsrc = get_pub_source(serial)
    in_perm = any(key_id(r) == kid for b, c, r in perm)
    in_pub = any(key_id(r) == kid for b, c, r in pubsrc)

    print("[i] 本机公钥: %s" % pubfile)
    print("    指纹: %s   sha256: %s" % (adb_fingerprint(raw), kid[:16]))
    print("[i] 永久层 adb_keys : %s" % ("已存在" if in_perm else "缺失"))
    print("[i] 开机公钥源      : %s" % ("已存在" if in_pub else "缺失"))

    if in_perm and in_pub:
        print("[OK] 本机公钥已固化在永久层与开机源，无需修改。")
        return

    if args.dry_run:
        print("[DRY-RUN] 将把本机公钥写入缺失的存储；不会修改设备。")
        print("    " + line[:120] + "...")
        return

    backup_keys(serial, perm)
    backup_raw(serial, PUB_PATH, "adb_pubkey")

    keys_lines = [fmt_line(b, c) for b, c, r in perm]
    if not in_perm:
        keys_lines.append(line)
    pub_lines = [fmt_line(b, c) for b, c, r in pubsrc]
    if not in_pub:
        pub_lines.append(line)

    keys_tmp = os.path.join(tempfile.gettempdir(), "adb_keys.ensure.%d" % os.getpid())
    pub_tmp = os.path.join(tempfile.gettempdir(), "adb_pubkey.ensure.%d" % os.getpid())
    with open(keys_tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(keys_lines) + "\n")
    with open(pub_tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(pub_lines) + "\n")

    if run_adb(["-s", serial, "push", keys_tmp, "/data/local/tmp/adb_keys.ensure"]).returncode != 0:
        die("push adb_keys 临时文件失败")
    if run_adb(["-s", serial, "push", pub_tmp, "/data/local/tmp/adb_pubkey.ensure"]).returncode != 0:
        die("push 开机公钥源临时文件失败")
    os.remove(keys_tmp)
    os.remove(pub_tmp)

    inner = (
        "mkdir -p /data/misc/adb /data/adb && "
        "cp /data/local/tmp/adb_keys.ensure %s && "
        "chown system:shell %s && chmod 640 %s && "
        "chcon u:object_r:adb_keys_file:s0 %s && "
        "cp /data/local/tmp/adb_pubkey.ensure %s && "
        "chown root:root %s && chmod 600 %s && "
        "sync && rm -f /data/local/tmp/adb_keys.ensure /data/local/tmp/adb_pubkey.ensure"
        % (KEYS_PATH, KEYS_PATH, KEYS_PATH, KEYS_PATH, PUB_PATH, PUB_PATH, PUB_PATH)
    )
    r = su(serial, inner)
    if r.returncode != 0:
        die("写入授权存储失败: %s" % r.stderr.decode("utf-8", "replace"))

    if not in_perm:
        su(serial, "setprop ctl.restart adbd")
        print("[*] 已写入永久层并重启 adbd，等待通道恢复（最多 120 秒）...")
        time.sleep(2)
        run_adb(["kill-server"])
        run_adb(["start-server"])
        if not wait_device_online(serial, timeout=120):
            die("adbd 重启后设备未恢复为 device 状态（公钥已写入）。"
                "请在手机上确认授权弹窗后重跑 verify。")
        print("")
        print("[OK] adb 通道已恢复。")

    # 回读可能撞上 adbd 重启后的短暂不可达，重试几次再判定，避免假 WARN
    ok_perm = ok_pub = False
    for attempt in range(1, 5):
        perm2 = get_permanent(serial)
        pubsrc2 = get_pub_source(serial)
        ok_perm = any(key_id(r) == kid for b, c, r in perm2)
        ok_pub = any(key_id(r) == kid for b, c, r in pubsrc2)
        if ok_perm and ok_pub:
            break
        if attempt < 4:
            time.sleep(2)

    if ok_perm and ok_pub:
        print("[OK] 固化完成：永久层与开机源均已包含本机公钥。")
        print("[i] 以后重启后 99-adb-auto.sh 会自动补回该公钥，无需再点确认。")
    else:
        die("固化后回读不完整：adb_keys=%s 开机源=%s。"
            "公钥可能已写入但未回读到，请用 verify 复核。"
            % ("OK" if ok_perm else "缺失", "OK" if ok_pub else "缺失"))


def cmd_export(args):
    serial = pick_device(args.serial)
    if args.temp:
        # 临时授权（adb_temp_keys.xml）：ABX 中无注释字段，注释用指纹占位，
        # 便于区分来源；公钥 base64 与永久授权格式一致，可直接用于 add
        temp = get_temporary(serial)
        if not temp:
            die("设备上没有临时授权公钥可导出。")
        entries = [(b64, "temp@%s" % adb_fingerprint(raw).replace(":", ""), raw)
                   for b64, raw in temp]
        note = "临时授权"
    else:
        entries = get_permanent(serial)
        if not entries:
            die("设备上没有永久授权公钥可导出。")
        note = "永久授权"
    perm = entries
    content = "\n".join(fmt_line(b, c) for b, c, r in perm) + "\n"
    if os.path.isdir(args.outfile):
        die("导出失败：%s 是一个已存在的目录（Windows 会把纯扩展名的 .pub 解析成目录）。"
            "请换一个显式文件名，例如：export adb_pubkeys.pub" % args.outfile)
    try:
        with open(args.outfile, "w", encoding="utf-8", newline="\n") as f:
            f.write(content)
    except PermissionError:
        die("导出失败：无法写入 %s（权限被拒绝）。Windows 上请避免用纯扩展名（如 .pub）当文件名，"
            "它可能已被解析为目录；请改用如 adb_pubkeys.pub 这类带主名的文件。" % args.outfile)
    print("[OK] 已导出 %d 条%s公钥到: %s" % (len(perm), note, args.outfile))


# ---------- remove：统一移除/清理入口（原 remove + purge 合并） ----------
def _build_pool(perm, temp, pub):
    """三层合并 pool：key_id -> {"b64", "tags": set(), "comment"}。
    tags 标记该公钥出现的层：永久(adb_keys)/临时(adb_temp_keys.xml)/公钥源(adb_pubkey.txt)。"""
    pool = {}
    for b, c, r in perm:
        e = pool.setdefault(key_id(r), {"b64": b, "tags": set(), "comment": c})
        e["tags"].add("永久")
    for b, r in temp:
        e = pool.setdefault(key_id(r), {"b64": b, "tags": set(), "comment": "temp"})
        e["tags"].add("临时")
    for b, c, r in pub:
        e = pool.setdefault(key_id(r), {"b64": b, "tags": set(), "comment": c})
        e["tags"].add("公钥源")
    return pool


def _fp_of_b64(b64):
    return ":".join("%02X" % x for x in hashlib.sha256(base64.b64decode(b64)).digest()[:4])


def _print_plan(pool, targets, kept):
    print("== 将清除 %d 条，保留 %d 条 ==" % (len(targets), len(kept)))
    for k in sorted(targets):
        e = pool[k]
        print("  [x] %s  %s  {%s}" % (_fp_of_b64(e["b64"]), e["comment"] or "(无注释)",
                                      ",".join(sorted(e["tags"]))))
    for k in sorted(kept):
        e = pool[k]
        print("  [=] %s  %s  {%s}  (保留)" % (_fp_of_b64(e["b64"]), e["comment"] or "(无注释)",
                                              ",".join(sorted(e["tags"]))))


def _delete_targets(serial, perm, pool, targets, context):
    """从三层存储删除 targets 并做文件层回读；任一残留即中止，避免重启造成假成功。
    1) adb_keys：按 key_id 过滤后 push 覆盖（保留注释与 SELinux 上下文）
    2) adb_temp_keys.xml：ABX 二进制无行结构，含任一目标时整体删除，框架自动重建
    3) adb_pubkey.txt：按 base64 前 24 字符逐条过滤（否则每次开机被补回）"""
    backup_keys(serial, perm)
    lines = [fmt_line(b, c) for b, c, r in perm if key_id(r) not in targets]
    content = "\n".join(lines) + ("\n" if lines else "")
    local_tmp = os.path.join(tempfile.gettempdir(), "adb_keys.rm.%d" % os.getpid())
    with open(local_tmp, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)
    if run_adb(["-s", serial, "push", local_tmp, "/data/local/tmp/adb_keys.new"]).returncode != 0:
        os.remove(local_tmp)
        die("push 新的 adb_keys 失败，已中止。")
    os.remove(local_tmp)
    if su(serial, "cp /data/local/tmp/adb_keys.new %s && chown system:shell %s && "
               "chmod 640 %s && chcon u:object_r:adb_keys_file:s0 %s && sync && "
               "rm -f /data/local/tmp/adb_keys.new" %
               (KEYS_PATH, KEYS_PATH, KEYS_PATH, KEYS_PATH)).returncode != 0:
        die("写入 adb_keys 失败，已中止。原授权列表已备份。")

    temp_hit = any(grep_b64_in_file(serial, pool[k]["b64"], TEMP_KEYS_PATH) for k in targets)
    if temp_hit:
        bt = backup_raw(serial, TEMP_KEYS_PATH, "adb_temp_keys")
        if bt:
            print("[i] 已备份临时授权存储到: %s" % bt)
        su(serial, "rm -f %s" % TEMP_KEYS_PATH)
        print("[i] 临时授权存储含目标公钥，已整体删除（框架可能按内存重建）。")

    pub_hit = any(grep_b64_in_file(serial, pool[k]["b64"], PUB_PATH) for k in targets)
    if pub_hit:
        bp = backup_raw(serial, PUB_PATH, "adb_pubkey")
        if bp:
            print("[i] 已备份公钥源到: %s" % bp)
        for k in sorted(targets):
            del_lines_from_text_file(serial, pool[k]["b64"], PUB_PATH)
        su(serial, "chown root:root %s && chmod 600 %s" % (PUB_PATH, PUB_PATH))
        print("[i] 已从开机公钥源 %s 删除目标公钥（否则每次开机被补回）。" % PUB_PATH)
    else:
        print("[i] 开机公钥源中无目标公钥，无需处理。")

    su(serial, "chown system:shell %s && chmod 640 %s && sync" % (KEYS_PATH, KEYS_PATH))
    # 文件层回读必须先通过，再决定是否重启；否则设备未上线时的空读
    # 会被误判成"清除成功"。
    die_if_still_present(serial, sorted(targets), context)


def _post_remove_actions(serial, targets, args):
    """文件层清除后的收尾：TWRP 直接通过；--reboot 清框架内存；--restart-adbd 观察复活。"""
    if TWRP_MODE:
        # TWRP：无 system_server，不存在"框架内存复活"；TWRP 的 adbd 也不校验 adb_keys
        print("[OK] 已移除目标公钥，TWRP 模式复验通过。")
        print("[i] TWRP 模式：无需重启 adbd；进入系统后可用 list 再次校验。")
        return
    if args.reboot:
        run_adb(["-s", serial, "reboot"], capture=False)
        print("[OK] 已发送 reboot（清空 system_server 内存）。")
        print("[i] 若清除包含当前电脑的公钥，重启后本机可能 unauthorized；"
              "请用另一台已授权电脑或 TWRP 运行 list 校验。")
        return
    if args.restart_adbd:
        su(serial, "setprop ctl.restart adbd")
        if not wait_device_online(serial, 120):
            die("重启 adbd 后等待设备 %s 重新上线超时；请检查 adb devices。" % serial)
        revived = {}
        for k in sorted(targets):
            hits = key_hits_in_layers(serial, k)
            if hits:
                revived[k] = hits
        if revived:
            for k, hits in revived.items():
                print("[!] 警告：%s 在 adbd 重启后被框架重新写回：%s。" %
                      (":".join("%02X" % x for x in bytes.fromhex(k)[:4]),
                       ", ".join(sorted(hits))))
            print("[!] 原因：system_server 内存中仍持有已确认公钥集合（无需该 PC 在线）。")
            print("[!] 彻底撤销请重新执行本命令并加 --reboot。")
        else:
            print("[OK] 已移除目标公钥并重启 adbd，复验通过。")
        return
    print("[i] 默认未重启 adbd：文件层已清除，但 system_server 内存仍可能持有这些公钥。")
    print("[i] 彻底撤销请加 --reboot；若仅需观察是否被框架复活，可加 --restart-adbd。")


def cmd_remove(args):
    """统一移除/清理入口（原 remove + purge 合并）：
      remove <序号|指纹前缀>        单键移除（永久+临时+公钥源 三层联动）
      remove all [--include-local]  批量清理（默认保留本机公钥）
    序号按 list 永久层编号；指纹前缀在三层合并匹配，可命中多条（含仅存在于
    临时层/公钥源的记录）。默认不重启 adbd；彻底撤销用 --reboot。
    """
    serial = pick_device(args.serial)
    if not check_root(serial):
        die("移除授权需要 root。")
    perm = get_permanent(serial)
    temp = get_temporary(serial)
    pub = get_pub_source(serial)
    pool = _build_pool(perm, temp, pub)

    if args.target == "all":
        # 批量清理模式（原 purge all）
        if not pool:
            die("设备上没有任何公钥记录（永久/临时/公钥源均为空）。")
        local_ids = set(local_key_ids())
        if args.include_local:
            targets = set(pool.keys())
        elif local_ids:
            targets = set(pool.keys()) - local_ids
        else:
            die("无法识别本机公钥（未找到 ~/.android/adbkey.pub）。\n"
                "为避免误清本机导致开机后无法自动恢复授权，请指定指纹前缀，"
                "或加 --include-local 明确表示连本机一起清除。")
        kept = set(pool.keys()) - targets
        _print_plan(pool, targets, kept)
        if args.dry_run:
            print("[i] --dry-run 预览模式，未做任何修改。")
            return
        if not targets:
            print("[OK] 没有需要清除的公钥。")
            return
        _delete_targets(serial, perm, pool, targets, "文件层清除")
        print("[OK] 文件层校验通过：所有目标公钥均已从三层文件移除。")
        _post_remove_actions(serial, targets, args)
        return

    # 单键模式：序号（list 永久层编号）或指纹前缀（三层合并匹配，可命中多条）
    targets = set()
    if args.target.isdigit():
        idx = int(args.target)
        if 1 <= idx <= len(perm):
            targets = {key_id(perm[idx - 1][2])}
    else:
        q = args.target.replace(":", "").lower()
        targets = {k for k in pool if k.startswith(q)}
    if not targets:
        die("未找到匹配项。请用序号或指纹前缀指定（见 list 输出）。")

    for k in sorted(targets):
        e = pool[k]
        print("[*] 将移除: %s  %s  {%s}" % (_fp_of_b64(e["b64"]), e["comment"] or "(无注释)",
                                           ",".join(sorted(e["tags"]))))
    if args.dry_run:
        print("[i] --dry-run 预览模式，未做任何修改。")
        return

    _delete_targets(serial, perm, pool, targets, "文件层删除")
    print("[OK] 文件层校验通过：adb_keys / adb_temp_keys.xml / adb_pubkey.txt 均不再含目标公钥。")
    _post_remove_actions(serial, targets, args)


def cmd_purge(args):
    """兼容别名：等价于 remove（统一入口）。保留以兼容旧脚本与 twrp-keys.bat 菜单。"""
    print("[i] 兼容提示：purge 已并入统一命令 remove（语法不变），建议今后直接用 remove。")
    cmd_remove(args)


# ---------- 主入口 ----------
def main():
    p = argparse.ArgumentParser(
        description="ADB 信任主机授权管理工具（在已获合法授权的设备上使用）",
        formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--serial", help="设备序列号；不指定则自动选择唯一的 device 设备")
    p.add_argument("--twrp", action="store_true",
                   help="TWRP 模式：设备处于 recovery 状态（TWRP adb 即 root，无需 su），"
                        "data 需已解密；自动接受 recovery 状态设备")
    sub = p.add_subparsers(dest="cmd", required=True)

    sub.add_parser("list", help="列出设备已信任的主机公钥").set_defaults(func=cmd_list)

    pv = sub.add_parser("verify", help="校验指定公钥是否已获授权")
    pv.add_argument("pubfile", help="公钥文件路径（如 adbkey.pub）")
    pv.set_defaults(func=cmd_verify)

    pa = sub.add_parser("add", help="写入公钥，授予永久免确认授权")
    pa.add_argument("pubfile", help="公钥文件路径")
    pa.add_argument("--comment", help="备注，默认取公钥文件自带注释")
    pa.add_argument("--dry-run", action="store_true", help="仅演示，不修改设备")
    pa.set_defaults(func=cmd_add)

    pl = sub.add_parser("ensure-local",
                        help="把当前电脑公钥固化到永久层与开机源（修复弹窗临时授权）")
    pl.add_argument("--pubfile", help="本机公钥路径，默认 ~/.android/adbkey.pub")
    pl.add_argument("--comment", help="写入公钥的注释")
    pl.add_argument("--dry-run", action="store_true", help="仅检查，不修改设备")
    pl.set_defaults(func=cmd_ensure_local)

    pe = sub.add_parser("export", help="导出已信任公钥到本地文件")
    pe.add_argument("outfile", help="输出文件路径")
    pe.add_argument("--temp", action="store_true",
                    help="导出临时授权（adb_temp_keys.xml）而非永久授权")
    pe.set_defaults(func=cmd_export)

    # remove：统一移除/清理入口（原 remove + purge 合并）
    pr = sub.add_parser("remove", help="移除/清理公钥：<序号|指纹前缀|all>（谨慎）")
    pr.add_argument("target", help="list 中的序号、指纹前缀（三层匹配），或 all（清除全部非本机）")
    pr.add_argument("--include-local", action="store_true",
                    help="仅 all 模式：连本机公钥一起清除（公钥源清空后开机不再自动恢复授权）")
    prg = pr.add_mutually_exclusive_group()
    prg.add_argument("--reboot", action="store_true",
                     help="文件层清除后立即重启手机，清空 system_server 内存（彻底撤销推荐）")
    prg.add_argument("--restart-adbd", action="store_true",
                     help="仅重启 adbd 并复验；可能触发框架把公钥写回，默认不执行")
    pr.add_argument("--dry-run", action="store_true", help="仅预览将移除/保留的公钥，不修改")
    pr.set_defaults(func=cmd_remove)

    pg = sub.add_parser("purge", help="[兼容别名] 等价于 remove，建议改用 remove")
    pg.add_argument("target", help="all（全部非本机，默认保留本机）或 指纹前缀")
    pg.add_argument("--include-local", action="store_true",
                    help="连本机公钥一起清除（公钥源清空后开机不再自动恢复授权）")
    prg2 = pg.add_mutually_exclusive_group()
    prg2.add_argument("--reboot", action="store_true", help="清除后自动重启手机以清空框架内存")
    prg2.add_argument("--restart-adbd", action="store_true",
                      help="仅重启 adbd 并复验（原 purge 无此选项，兼容性扩展）")
    pg.add_argument("--dry-run", action="store_true", help="仅预览将清除/保留的公钥，不修改")
    pg.set_defaults(func=cmd_purge)

    args = p.parse_args()
    global TWRP_MODE
    TWRP_MODE = args.twrp
    args.func(args)


if __name__ == "__main__":
    main()
