# ADB 设备调试与信任主机授权工具集

一套 Windows 下用于管理 Android 设备 adb 连接与授权的工具集。核心能力：

- 把指定电脑的 adb 公钥写入设备，获得**永久、免确认**的 USB/无线调试授权
- 查询、校验、导出、撤销设备上已信任的主机公钥
- 一键开启无线 adb、一键 scrcpy 投屏
- 在 A/B 两种 adb 认证模式间切换
- **所有脚本启动时自动检测 adb，缺失时自动下载并配置**，开箱即用

> **合规前提**：本工具仅可用于你本人合法拥有、或已获得明确授权的设备。
> 写入公钥等同于把设备 shell 权限授予对应主机（已 root 设备即 root 权限），请谨慎使用。

---

## 一、目录结构与文件清单

```
adb-verify/
├─ README.md                 本说明文档
├─ adb_auth_mgr.py           核心 Python 工具（list / verify / add / export / remove）
├─ adb-auth-mgr.bat          Python 工具的菜单式包装（双击即用）
├─ adb-auth-a.bat            切换到认证模式 A（密钥认证，安全，推荐）
├─ adb-auth-b.bat            切换到认证模式 B（尝试免认证，实测无效，仅作实验）
├─ wifi-adb.bat              一键连接无线 adb（5555 端口）
├─ cast.bat                  一键无线 adb + scrcpy 投屏
├─ _ensure_adb.bat           【内部】adb 定位/自动下载的统一入口
├─ _download_adb.ps1         【内部】下载并解压 Google platform-tools
├─ .pub/                     示例公钥目录（可放待授权的 *.pub 文件）
├─ platform-tools/           adb.exe、fastboot.exe、scrcpy.exe 等（可缺失，会自动补装）
└─ adb_auth_backups/         写入授权前的自动备份目录（首次 add 后生成）
```

说明：`.gitignore` 默认忽略 `platform-tools/*`、`.pub/*`、`__pycache__/*`，因此通过 Git 分发时这些目录不会随仓库传输——这正是脚本内置自动下载逻辑的原因。

---

## 二、快速开始

### 2.1 环境要求

| 项目 | 要求 |
|---|---|
| 操作系统 | Windows（bat 脚本）；Python 工具本身跨平台 |
| Python | Python 3（仅 `adb_auth_mgr.py` / `adb-auth-mgr.bat` 需要） |
| adb | **无需预先安装**——脚本会自动检测，缺失则自动下载到本目录 `platform-tools\` |
| scrcpy | 仅 `cast.bat` 投屏需要；需放在 `platform-tools\scrcpy.exe`（不参与自动下载） |
| 设备 | 已开启 USB 调试；`adb devices` 显示 `device` |
| 设备 root | **写入/移除授权需要 root**（`add`、`remove`、`adb-auth-a/b`）；`list`、`verify`、`export` 不需要 |

### 2.2 三步上手

```bat
rem 1) 查看设备是否连上（脚本会自动确保 adb 可用）
wifi-adb.bat

rem 2) 用菜单工具把本机公钥写入设备（永久免确认授权）
adb-auth-mgr.bat

rem 3) 投屏操作
cast.bat
```

---

## 三、adb 自动检测与下载机制（重点）

所有涉及 adb 的脚本在真正执行前都会先调用 `_ensure_adb.bat`（Python 工具内部走等价逻辑），按以下优先级定位 adb：

| 优先级 | 来源 | 说明 |
|---|---|---|
| 1 | 环境变量 `ADB_BIN` | 可指向 `adb.exe` 文件，也可指向其所在目录；用于手动覆盖 |
| 2 | 脚本同目录 `platform-tools\adb.exe` | 随包分发的版本，优先使用 |
| 3 | 系统 `PATH` 中的 `adb` | 检测系统是否已安装（`where adb`） |
| 4 | 旧路径 `F:\XiaoMi\platform-tools\adb.exe` | 兼容原始开发环境 |
| 5 | **自动下载** | 以上都没有时，下载 Google 官方 platform-tools 到同目录 |

### 自动下载细节

- **bat 脚本**：调用 `_download_adb.ps1`，从
  `https://dl.google.com/android/repository/platform-tools-latest-windows.zip`
  下载并解压；Windows 的 platform-tools 包在 x86_64 与 ARM64 Windows（后者经 x64 模拟）上均可运行。
- **Python 工具**：`adb_auth_mgr.py` 按当前系统自动选择包：
  - Windows → `platform-tools-latest-windows.zip`
  - Linux → `platform-tools-latest-linux.zip`
  - macOS → `platform-tools-latest-darwin.zip`
  下载后解压到脚本同目录 `platform-tools\` 并赋予可执行权限。
- **下载失败**：脚本打印明确错误（含失败原因、手动下载地址、目标目录），并以非 0 退出码结束；不会静默失败。
  手动补救：下载对应 zip，把里面的 `platform-tools` 文件夹放到本目录，或设置 `ADB_BIN` 指向已有的 adb。

> 下载只在**确实找不到任何 adb** 时触发；已有 adb 不会重新下载。
> 自动下载不会改动系统 PATH，也不会覆盖用户通过 `ADB_BIN` 指定的路径。

---

## 四、脚本逐个说明

### 4.1 `adb_auth_mgr.py` —— 核心授权管理工具

**功能**：管理设备已信任的 adb 主机公钥。

**通用格式**：

```bat
python adb_auth_mgr.py [--serial 序列号] <子命令> [子命令参数]
```

**全局参数**：

| 参数 | 必填 | 说明 |
|---|---|---|
| `--serial 序列号` | 否 | 指定目标设备；多台设备同时在线时必填；不填则自动选择唯一的 `device` 设备。**必须写在子命令之前** |

**子命令一览**：

| 子命令 | 功能 | 是否需 root |
|---|---|---|
| `list` | 列出设备已信任的永久公钥与临时公钥 | 否 |
| `verify <公钥文件>` | 校验指定公钥是否已获授权 | 否 |
| `add <公钥文件>` | 写入公钥，授予永久免确认授权 | **是** |
| `export <输出文件>` | 导出设备当前所有永久授权公钥 | 否 |
| `remove <序号或指纹前缀>` | 移除指定公钥（谨慎） | **是** |

#### 4.1.1 `add` 子命令（最常用）

```bat
python adb_auth_mgr.py [--serial 序列号] add 公钥文件路径 [--comment 备注名称] [--dry-run]
```

| 参数 | 必填 | 位置 | 说明 |
|---|---|---|---|
| `pubfile`（公钥文件路径） | 是 | 紧跟 `add` | 要授权的电脑公钥，通常是 `C:\Users\<用户名>\.android\adbkey.pub`；含空格时加英文双引号 |
| `--comment 备注` | 否 | 公钥路径之后 | 给该条授权命名，便于识别；不填则使用公钥文件自带注释 |
| `--dry-run` | 否 | 命令末尾 | 只演示、不写设备，用于预览将写入的内容和流程 |

示例：

```bat
rem 最简：授权本机
python adb_auth_mgr.py add "C:\Users\Arilt\.android\adbkey.pub"

rem 带备注（推荐）
python adb_auth_mgr.py add "C:\Users\Arilt\.android\adbkey.pub" --comment "Arilt@Office-PC"

rem 多设备时指定序列号
python adb_auth_mgr.py --serial 38858e08 add "newhost.pub" --comment "Lab-PC"

rem 先预览再写入
python adb_auth_mgr.py add "newhost.pub" --comment "ZhangSan-ThinkPad" --dry-run
```

**`add` 执行流程**：检查 root → 解析公钥并计算指纹 → 幂等检查（已授权则跳过） → 备份原授权列表 → 合并去重 → push 临时文件并覆盖 `/data/misc/adb/adb_keys` → 修正属主 `system:shell` / 权限 `640` / SELinux 标签 `adb_keys_file` → `sync` → 同步 Magisk 开机公钥源（如存在） → 重启 adbd → 回读验证。

#### 4.1.2 其他子命令示例

```bat
python adb_auth_mgr.py list
python adb_auth_mgr.py verify "newhost.pub"
python adb_auth_mgr.py export "trusted_keys.txt"
python adb_auth_mgr.py remove 3
rem remove 也支持指纹前缀，如：python adb_auth_mgr.py remove 1A540477
```

**注意事项**：
- `--serial` 是全局参数，写在子命令**之前**才生效。
- `add`/`remove` 会在 `adb_auth_backups\` 生成带时间戳的备份，可随时回滚。
- 公钥内容相同即视为同一把钥匙（注释不同也算重复），不会重复写入。

---

### 4.2 `adb-auth-mgr.bat` —— 菜单式包装

**功能**：把 `adb_auth_mgr.py` 的五个子命令做成中文菜单，双击即可交互使用。

**使用命令**：直接双击，或命令行执行 `adb-auth-mgr.bat`。

**参数**：无命令行参数，运行时按提示输入（公钥文件路径可直接拖入窗口）。

**依赖**：Python 3、adb（自动确保）、root（仅选项 3、5）。

**注意事项**：菜单选项 3（写入）与 5（移除）会修改设备授权列表；操作前建议先用选项 1 查看现状。

---

### 4.3 `adb-auth-a.bat` —— 切换到认证模式 A

**功能**：调用设备上的 `/data/adb/adb-mode.sh a`，恢复标准的**密钥认证**模式：只有公钥在 `adb_keys` 中的电脑才能连接，已授权电脑无需再点确认弹窗。

**原理**：把公钥正确写进 /data/misc/adb/adb_keys 并核对属主/标签，再加一段开机脚本兜底恢复 —— 保留密钥认证

**使用命令**：`adb-auth-a.bat`（无参数）。

**依赖**：设备已 root、设备上已安装 `/data/adb/adb-mode.sh`、已有一台 adb 授权设备。

**注意事项**：脚本会自动选取第一台状态为 `device` 的设备；执行后重启 adbd 并等待约 12 秒，然后尝试重连无线 adb。这是**推荐保持的默认模式**。

---

### 4.4 `adb-auth-b.bat` —— 切换到认证模式 B（实验性）

**功能**：调用 `/data/adb/adb-mode.sh b`，尝试用 `resetprop ro.adb.secure 0` 关闭 adb 认证。

**原理**：把 `ro.adb.secure` 置为 0，关闭 adb 认证，完全跳过授权校验，连接无须点确认。

**使用命令**：`adb-auth-b.bat`（无参数，运行前有 Y/N 二次确认）。

**依赖**：同 `adb-auth-a.bat`。

**注意事项**：
- **实测在本项目目标机型（Android 17 / MIUI）上无效**——全新密钥依然被拒绝，切换机制本身可用但“免认证”效果不成立。脚本开头带有明确警告，请保持模式 A，除非你已验证 B 在自己设备上有效。
- 想切回安全模式，运行 `adb-auth-a.bat`。
- Windows 版 adb 有个路径 bug， `adb pull /sdcard/xxx` 会被 Git Bash 转成 Windows 路径而失败。要用的话加 `MSYS_NO_PATHCONV=1`，或者用 `adb exec-out cat` 直取，[上同](###4.3 `adb-auth-a.bat` —— 切换到认证模式 A)。
---

### 4.5 `wifi-adb.bat` —— 一键连接无线 adb

**功能**：获取手机 IP 并通过 5555 端口建立无线 adb 连接。

**使用命令**：

```bat
wifi-adb.bat
wifi-adb.bat 192.168.1.100    rem 已知 IP 时可跳过自动探测
```

**参数**：

| 参数 | 必填 | 说明 |
|---|---|---|
| 手机 IP | 否 | 第 1 个命令行参数；不传则通过 USB adb 自动读取 wlan0 的 IP |

**依赖**：手机与电脑在同一局域网；手机已开启 USB 调试且无线调试端口 5555 可用；自动探测 IP 时需 USB 线连接。

**注意事项**：脚本末尾打印 `adb devices` 结果；看到 `<IP>:5555  device` 即表示无线调试就绪。若手机未开启 5555 监听，需先在开发者选项中开启“无线调试”，或先用 USB 执行过 `adb tcpip 5555`。

---

### 4.6 `cast.bat` —— 一键投屏

**功能**：建立无线 adb 连接后启动 scrcpy 投屏（限宽 1080、保持屏幕常亮）。

**使用命令**：

```bat
cast.bat
cast.bat 192.168.1.100    rem 已知 IP 时直接指定
```

**参数**：同 `wifi-adb.bat`（可选的第 1 个参数为手机 IP）。

**依赖**：`platform-tools\scrcpy.exe` 及其 DLL（**不在 adb 自动下载范围内**，需自行放入）、adb（自动确保）、无线 adb 可用。

**注意事项**：
- 若缺少 scrcpy.exe 会明确报错并提示放置位置，不会静默失败。
- 投屏窗口关闭不影响设备；`--stay-awake` 使投屏期间设备保持唤醒。

---

### 4.7 `_ensure_adb.bat` / `_download_adb.ps1` —— 内部辅助脚本

**功能**：统一负责 adb 的定位与自动安装，被上述所有 bat 脚本在启动时调用。一般无需手动运行。

**使用命令**（供二次开发引用）：

```bat
call "%~dp0_ensure_adb.bat"
if errorlevel 1 exit /b 1
rem 此后 %ADB% 即为 adb.exe 的完整路径
```

**注意事项**：`_ensure_adb.bat` 刻意不使用 `setlocal`，以便把 `ADB` 变量回传给调用方；修改时请勿添加。

---

## 五、ADB 公钥的数据格式

设备端 `/data/misc/adb/adb_keys` 是**明文文本**，每行一条授权：

```
<base64编码的公钥blob>   <注释>
```

公钥 blob 是 AOSP `RSAPublicKey` 结构的二进制序列化：

```
uint32(小端) modulus长度(通常为256) + 256字节 modulus + uint32(小端) exponent长度 + exponent字节
```

工具取 `SHA256(blob)` 的前 4 字节作为指纹（如 `1A:54:04:77`），与 ADB 授权弹窗显示的指纹一致，用于去重和比对。

---

## 六、结果验证方式

1. **工具自动验证**：`add` 完成后会回读 `adb_keys` 并输出 `[OK] 验证通过`。
2. **`verify`**：`python adb_auth_mgr.py verify newhost.pub` → 显示是否已获永久授权及所在条目。
3. **`list`**：查看设备上全部已信任公钥。
4. **实际连接**：被授权电脑执行 `adb devices`，显示 `device` 且**不弹出“允许 USB 调试”**即成功。

---

## 七、安全注意事项

1. **写入公钥 = 交出 shell 钥匙**：设备已 root 时即 root 权限。只写入你持有私钥且确实信任的主机。
2. **全局信任**：`adb_keys` 是设备级列表，不区分用户，任何在列公钥都能获得 shell。
3. **私钥保密**：公钥可分发，`adbkey` 私钥泄露则对方可冒充该电脑连接所有信任它的设备。
4. **端口暴露**：无线调试 5555 端口常开 + 永久授权时，同一局域网内能连到该端口且持有对应私钥的主机可直接进入。仅在可信网络使用，不用时关闭无线调试。
5. **撤销授权**：`python adb_auth_mgr.py remove <序号或指纹>`，或手动删除 `adb_keys` 对应行后重启 adbd。
6. **备份回滚**：`adb_auth_backups\` 中的备份可直接 push 回设备覆盖 `adb_keys` 后重启 adbd。
7. **合法合规**：仅在自己拥有或已获明确授权的设备上使用。

---

## 八、常见问题

| 现象 | 原因 / 处理 |
|---|---|
| 提示 `adb not found`，随后自动下载 | 正常流程；网络不通时会打印手动下载地址，请按提示操作 |
| `more than one device/emulator` | 多设备在线，用 `--serial` 指定目标 |
| `写入授权存储需要 root` | 设备未 root 或 shell 未取得 `su` |
| `cast.bat` 报缺少 scrcpy.exe | scrcpy 不含在自动下载内，需自行放入 `platform-tools\` |
| 模式 B 切换后新密钥仍被拒 | 已在目标机型实测无效，属正常现象；运行 `adb-auth-a.bat` 切回 |
| 开机后授权/无线调试丢失 | 部分 ROM 会重建 `adb_keys`；`add` 已同步 Magisk 开机公钥源，若仍丢失需检查开机脚本 |

---

**文档对应版本**：工具集 2026-12-02 修订版（新增 adb 自动检测与跨平台自动下载；全部 bat 移除硬编码路径）。
