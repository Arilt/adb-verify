# adb-verify —— ADB 授权 / TWRP 解救 / 无线投屏工具集

> 用途：在**已获得合法授权**的 Android 设备上管理 ADB 主机公钥（永久免确认授权）；并在手机停在 TWRP / 黑屏、系统未开 USB 调试时，把 ADB 通道完整建立起来（解密 → 写公钥 → 开调试 → 无线连接 → 投屏）。
>
> 核心工具：`adb_auth_mgr.py`（Python 3）、`adb-auth-mgr.bat`（菜单式包装）、`workflow.bat`（一键完整工作流）

## 目录

- 一、项目结构与 ADB 授权原理
- 二、运行环境与快速开始
- 三、脚本与命令详解（3.1 ~ 3.13）
- 四、TWRP 启用 ADB 专题
- 五、结果验证方式
- 六、安全注意事项（务必阅读）
- 七、常见问题

---

## 一、项目结构与 ADB 授权原理

```
adb-verify/
├─ workflow.bat               ★ 一键完整工作流（Windows，双击即用）
├─ workflow.sh                ★ 一键完整工作流（macOS/Linux，bash 运行）
├─ workflow.command           ★ macOS Finder 双击入口（自动打开 Terminal 运行 workflow.sh）
├─ README.md                  本说明文档
├─ CHANGELOG.md               版本变更记录
├─ lib/                       【内部辅助】被上层脚本调用，一般无需手动运行
│  ├─ _ensure_adb.bat           adb 定位/自动下载的统一入口（platform-tools 落在项目根）
│  ├─ _download_adb.ps1         下载并解压 Google platform-tools
│  ├─ _ensure_adb.sh            adb 定位/自动下载的统一入口（macOS/Linux 版）
│  ├─ _download_adb.sh          下载并解压 Google platform-tools（macOS/Linux 版）
│  ├─ _download_scrcpy.ps1      下载最新版 Windows scrcpy 到独立目录 scrcpy\
│  ├─ _twrp_common.bat          TWRP 公共逻辑（设备检测/密码获取/解密校验/推送）
│  ├─ _twrp_common.sh           TWRP 公共逻辑（macOS/Linux 版，供 workflow.sh 各阶段复用）
│  ├─ _ensure_local_auth.bat    本机公钥固化包装（Windows）
│  ├─ _ensure_local_auth.sh     本机公钥固化包装（macOS/Linux）
│  └─ _twrp_secret.ps1          密码读取辅助（读 json / 隐藏交互输入，纯 ASCII 兼容 PS 5.1）
├─ scripts/
│  ├─ twrp/                   【TWRP 阶段】手机停在 recovery 时使用
│  │  ├─ twrp-bootstrap.bat       在 recovery 中启用 ADB 的一键引导（Windows）
│  │  ├─ twrp-bootstrap.sh        在 recovery 中启用 ADB 的一键引导（macOS/Linux）
│  │  ├─ twrp_auth.sh             手机端认证/授权逻辑（install-key/a/b/config/install-autoboot/status）
│  │  ├─ twrp-keys.bat            【TWRP】公钥读取/导出/移除（包装 adb_auth_mgr.py --twrp，双击默认 list）
│  │  ├─ twrp_secret.example.json 密码模板（password 主用户 / password2 第二用户）
│  │  └─ twrp_secret.json         真实密码文件（运行时生成，已被 git 忽略）
│  ├─ system/                 【系统阶段】手机已开机进系统时使用
│  │  ├─ usb-mtp-adb.bat          USB 复合设备设为 mtp,adb 并固化（Windows）
│  │  ├─ usb-mtp-adb.sh           USB 复合设备设为 mtp,adb 并固化（macOS/Linux）
│  │  ├─ 99-adb-auto.sh           Magisk 开机脚本（TWRP 阶段 install-autoboot 安装；usb-mtp-adb.sh 阶段幂等重装）
│  │  ├─ adb-auth-a.bat           切换到认证模式 A（Windows，TWRP/系统双环境，安全，推荐）
│  │  ├─ adb-auth-a.sh            切换到认证模式 A（macOS/Linux，TWRP/系统双环境，安全，推荐）
│  │  └─ adb-auth-b.bat           切换到认证模式 B（TWRP/系统双环境，实验性，实测无效）
│  └─ tools/                  【日常工具】连接、投屏与授权管理
│     ├─ adb_auth_mgr.py          核心 Python 工具（list / verify / add / export / remove）
│     ├─ adb-auth-mgr.bat         Python 工具的菜单式包装（双击即用）
│     ├─ wifi-adb.bat             一键连接无线 adb（5555 端口，Windows）
│     ├─ wifi-adb.sh              同上（macOS/Linux，Git Bash 亦可运行）
│     ├─ cast.bat                 一键投屏（有线优先，缺 scrcpy 时按 Y 自动下载，Windows）
│     └─ cast.sh                  同上（macOS/Linux，缺 scrcpy 时按 Y 走 brew install）
├─ .pub/                      示例公钥目录（可放待授权的 *.pub 文件）
├─ platform-tools/            adb.exe、fastboot.exe 等（可缺失，会自动补装到根目录）
├─ scrcpy/                    scrcpy.exe 及 DLL/server（与 adb 分离；缺失时 cast.bat 按 Y 自动下载最新版）
└─ adb_auth_backups/          写入授权前的自动备份目录（首次 add 后生成）
```

说明：`.gitignore` 默认忽略 `platform-tools/*`、`scrcpy/*`、`.pub/*`、`__pycache__/*`、`twrp_secret.json`（任意层级），因此通过 Git 分发时这些目录/文件不会随仓库传输——这正是脚本内置 adb / scrcpy 自动下载、以及密码文件不落库的原因。


### 1.1 ADB 公钥与授权列表（adb_keys）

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

## 二、运行环境与快速开始

### 2.1 运行环境与权限要求

| 项目 | 要求 |
|---|---|
| 操作系统 | Windows（bat 脚本）；macOS / Linux（sh 脚本）；Python 工具本身跨平台 |
| bat 文件编码 | **GBK + CRLF**（适配中文 Windows 的 cmd 936 代码页）。所有 `.bat` 均为该格式，`.gitattributes` 已锁定禁止转换；**请用记事本/VS Code 按 GBK 保存**，若另存为 UTF-8 会出现乱码或命令被拆散（详见常见问题） |
| Python | Python 3（`adb_auth_mgr.py` / `adb-auth-mgr.bat` 需要；macOS 上命令为 `python3`，一键工作流固化公钥时必需） |
| macOS | 完整支持一键工作流，见 **2.5 macOS 支持**：`workflow.command` 双击或 `bash workflow.sh` 串接 TWRP、系统态、无线与投屏全流程 |
| adb | **无需预先安装**——脚本会自动检测，缺失则自动下载到本目录 `platform-tools\` |
| scrcpy | **无需预先安装**——仅 `cast.bat` 投屏需要，缺失时按 Y 自动下载最新版到 `scrcpy\`（与 `platform-tools\` 分离） |
| 设备 | 已开启 USB 调试；`adb devices` 显示 `device` |
| 设备 root | **写入/移除授权需要 root**（`add`、`remove`、`adb-auth-a/b`）；`list`、`verify`、`export` 不需要 |

### 2.2 一键完整工作流（推荐）

- **Windows**：双击根目录 `workflow.bat`。
- **macOS**：双击根目录 `workflow.command`（自动打开 Terminal），或在终端执行 `bash workflow.sh`。
- **Linux / Git Bash**：执行 `bash workflow.sh`。

脚本自动按顺序执行六个阶段：

| 阶段 | 动作 | Windows 调用 | macOS/Linux 调用 |
|---|---|---|---|
| 1/6 | TWRP 引导（解密+写公钥+usb config+模式A） | `scripts\twrp\twrp-bootstrap.bat` | `scripts/twrp/twrp-bootstrap.sh` |
| 2/6 | 自动重启进系统并轮询等待 adb 就绪 | （内置） | （内置） |
| 3/6 | **验收**：只读检查 `persist.sys.usb.config` 含 mtp、`service.adb.tcp.port`=5555、`sys.usb.state` 含 adb；三项全达标（开机兜底已自动固化）则**跳过阶段 4/5**，否则照常执行 | （内置） | （内置） |
| 4/6 | USB 固化 mtp,adb + 安装开机脚本（幂等修复，兜底未生效时才会跑到） | `scripts\system\usb-mtp-adb.bat` | `scripts/system/usb-mtp-adb.sh` |
| 5/6 | **认证固化**：先固化本机公钥（`adb_keys` + `/data/adb/adb_pubkey.txt`），再切模式 A；公钥必须在 adbd 重启前写入；末尾自动调用无线重连 | `scripts\system\adb-auth-a.bat` → `scripts\tools\wifi-adb.bat` | `scripts/system/adb-auth-a.sh` → `scripts/tools/wifi-adb.sh` |
| 6/6 | scrcpy 投屏（Y/N 询问） | `scripts\tools\cast.bat` | `scripts/tools/cast.sh` |

- 设备**已在系统态**时，阶段 1/2/3 自动跳过，从阶段 4 开始，可重复执行。
- 阶段 3 验收通过（开机兜底 `99-adb-auto.sh` 已自动完成固化）时，阶段 4/5 整体跳过——TWRP 阶段的 `install-autoboot` + Magisk 开机兜底已覆盖其写入职责；但该分支仍会执行一次公钥自检，确认公钥确实已固化。
- 阶段 5 的“先固化公钥、再切模式 A”是“弹窗只点确定、未勾一律允许”场景的关键：MIUI/HyperOS 此时只在内存放行，`adb_keys` 不落盘；模式 A 会重启 adbd，若不先固化公钥，当前电脑立刻变 `unauthorized`，后续阶段因 `adb shell` 不可用而全部失败。
- 工作流内部用 `WF_ADB_READY` / `WF_DEV` / `WF_KEY_ENSURED` 三个环境变量去重：adb 只定位一次、设备 serial 复用一次、公钥只固化一次；各子脚本单独运行时门控变量不存在，行为不变。
- 密码处理与 `twrp-bootstrap.bat` 相同（`scripts\twrp\twrp_secret.json` / 运行时隐藏输入）；macOS 上使用 `read -s` 隐藏输入，非交互终端下第二用户解锁与投屏询问默认 N。
- macOS 上 `workflow.sh` 的 `WF_ADB_READY` / `WF_DEV` / `WF_KEY_ENSURED` 门控与 Windows 完全等价，避免 adb 定位、设备扫描和公钥固化重复执行。
- 任一阶段失败即中止并提示排查方向。

### 2.3 分步使用（系统已能进、adb 已连通）

```bat
rem 1) 查看设备是否连上（脚本会自动确保 adb 可用）
scripts\tools\wifi-adb.bat

rem 2) 用菜单工具把本机公钥写入设备（永久免确认授权）
scripts\tools\adb-auth-mgr.bat

rem 3) 投屏操作
scripts\tools\cast.bat
```

### 2.4 若手机停在 TWRP / 黑屏、尚未建立 ADB 通道

先运行 TWRP 引导脚本解密并打开 ADB（详见第四节）：

```bat
rem 方式一：密码写进 scripts\twrp\twrp_secret.json，直接运行
scripts\twrp\twrp-bootstrap.bat

rem 方式二：命令行即时传入密码（注意会留在命令行历史中）
scripts\twrp\twrp-bootstrap.bat 222222
```

### 2.5 macOS 支持

macOS 已提供**完整的一键工作流**：`workflow.sh` 串接 TWRP 引导 → 重启等待 → 开机兜底验收 → USB 固化 → 公钥与模式 A 固化 → 可选投屏；对应 Windows 的每个 BAT 阶段都有原生 `.sh` 实现，不需要 Wine，也不依赖 Windows 批处理解释器。

**环境要求**：macOS 13+；Python 3（`python3`，用于读取 `twrp_secret.json` 和固化公钥，必需）；`curl` / `unzip`（系统自带）；系统态阶段需要 Magisk root；TWRP 阶段需要在 TWRP 中开启 ADB 并已解密 data；投屏需要 Homebrew（`brew install scrcpy`）。

**一键入口**：

```bash
bash workflow.sh                                     # Terminal / Linux / Git Bash 入口
open workflow.command                                # 或 Finder 双击 workflow.command，自动打开 Terminal
```

`workflow.command` 需要可执行位；通过 Git 检出时已保留，若解压后丢失可执行位，执行一次：

```bash
chmod +x workflow.sh workflow.command lib/*.sh scripts/twrp/*.sh scripts/system/*.sh scripts/tools/*.sh
```

**分步命令**：

```bash
python3 scripts/tools/adb_auth_mgr.py list            # 核心授权工具
bash scripts/twrp/twrp-bootstrap.sh [password] [password2]  # TWRP 引导（macOS 版）
bash scripts/system/usb-mtp-adb.sh                    # USB 固化 mtp,adb + 开机脚本（macOS 版）
bash scripts/system/adb-auth-a.sh                     # 先固化公钥再切模式 A，并恢复无线（macOS 版）
bash scripts/tools/wifi-adb.sh                        # 无线 adb 连接（等价 wifi-adb.bat）
bash scripts/tools/wifi-adb.sh 192.0.2.10             # 指定 IP
bash scripts/tools/cast.sh                            # 投屏（有线优先；缺 scrcpy 按 Y 走 brew install scrcpy）
```

**adb 定位顺序**（`lib/_ensure_adb.sh`）：`ADB_BIN` 环境变量 → 项目 `platform-tools/adb` → `PATH`（含 `/opt/homebrew/bin`）→ Android Studio 默认 SDK `~/Library/Android/sdk/platform-tools/adb` → 自动下载 darwin 版 platform-tools 并 `chmod 755`。

**权限限制处理**：
- **Gatekeeper 隔离**：浏览器手动下载的 adb/scrcpy 会带 `com.apple.quarantine` 属性，首次运行被 macOS 拦截。`_ensure_adb.sh` 与 `_download_adb.sh` 会自动 `xattr -d` 清除；手动安装的包需自行执行 `xattr -dr com.apple.quarantine <目录>`。
- **本地网络权限**（macOS 13+ 首次）：无线 `adb connect` 时系统可能弹"允许 Terminal 访问本地网络"，允许一次即可。
- USB 访问：adb 走 IOKit，无需安装驱动，无需额外授权。

**窗口缩放与深色模式**：scrcpy 原生支持 Retina/HiDPI，无需额外参数；深色模式跟随系统，无适配工作。终端工具不涉及 GUI 主题。

**键盘习惯**：Y/N 询问均为 `read` 交互，回车默认 N；TWRP 密码用 `read -s` 隐藏输入；中断用 `Ctrl-C`（Windows 的 `pause` / `choice` 习惯在 macOS 上以 `Ctrl-C` / 回车代替）。

**已知限制**：`workflow.bat` 与其余 `.bat` 文件仍为 Windows 专属；macOS 一键流程使用对应的 `.sh` 文件。`twrp-keys.bat` 与实验性的 `adb-auth-b.bat` 尚未提供 `.sh` 等价实现；TWRP 公钥管理可直接调用 `python3 scripts/tools/adb_auth_mgr.py --twrp ...`。

**macOS 兼容性验证清单**（发布前建议逐项过一遍）：

| # | 场景 | 预期 |
|---|---|---|
| 1 | 无 adb 时 `bash workflow.sh` | 自动下载 darwin platform-tools 到 `platform-tools/`，`chmod 755` 生效，可执行 |
| 2 | 手动解压的 adb 带 quarantine | `_ensure_adb.sh` 自动清除，无 Gatekeeper 弹窗 |
| 3 | `python3 scripts/tools/adb_auth_mgr.py list` | 中文输出无乱码（UTF-8 终端）；`~/.android/adbkey.pub` 指纹与 Windows 侧一致 |
| 4 | `ensure-local` 写入 + 手机重启 | 重启后 USB / 无线均直接 `device`（与 Windows 端到端结论一致） |
| 5 | `brew install scrcpy` 后 `bash scripts/tools/cast.sh` | 有线设备优先投屏，Retina 窗口缩放正常 |
| 6 | 无线 `adb connect`（macOS 13+） | 首次弹"本地网络"权限，允许后连接成功 |
| 7 | 大小写敏感文件系统 | 项目放在默认 APFS（大小写敏感与否均可）下，`platform-tools/adb` 小写路径解析正确 |
| 8 | 同一 `adb_auth_backups/` 与公钥在 Windows/macOS 间共用 | 路径分隔符无残留；备份文件可互相读取 |
| 9 | `Ctrl-C` 中断脚本 | 无残留 adb server / 进程 |
| 10 | 深色模式下终端与 scrcpy | 输出可读、窗口主题正常 |
| 11 | 系统态设备运行 `bash workflow.sh` | 跳过阶段 1/2/3，从阶段 4 开始；adb 定位与设备扫描不重复 |
| 12 | TWRP 设备运行 `bash workflow.sh` | 阶段 1 完成解密、推送与公钥写入，阶段 2 等待系统态上线，阶段 3 只读验收 |
| 13 | Finder 双击 `workflow.command` | Terminal 自动打开并在项目根目录运行 `workflow.sh` |
| 14 | `scripts/twrp/twrp_secret.json` 含主用户与第二用户密码 | 阶段 1 隐藏读取主密码，检测到用户10时按提示解锁第二用户 |


---

## 三、脚本与命令详解

### 3.1 `workflow.bat` —— ★ 一键完整工作流（根目录入口）

**功能**：把六个阶段串成一次执行：TWRP 引导 → 重启进系统并等待 → 验收（开机兜底是否已固化）→ USB 固化（mtp,adb + 开机脚本）→ 认证固化（本机公钥 + 模式 A，并自动恢复无线连接）→ 可选投屏。自动探测设备状态：已在系统态则跳过阶段 1/2/3 从阶段 4 开始，可重复执行。

**使用命令**：Windows 双击运行，或 `workflow.bat`（无参数）；macOS 双击 `workflow.command`，或执行 `bash workflow.sh`（无参数）。

**macOS 入口**：`workflow.sh` 与 `workflow.bat` 使用相同阶段编号、门控变量与失败即中止策略；内部依次调用 `scripts/twrp/twrp-bootstrap.sh`、`scripts/system/usb-mtp-adb.sh`、`scripts/system/adb-auth-a.sh`、`scripts/tools/wifi-adb.sh`、`scripts/tools/cast.sh`。`workflow.command` 只是 Finder 双击包装，负责切换项目根目录并启动 Terminal。

**依赖**：见各阶段对应脚本（第三节其余小节）；阶段 1 需 TWRP 密码（`scripts/twrp/twrp_secret.json` 或运行时隐藏输入），阶段 3/4 需系统态 root；macOS 上 Python 3 为必需依赖。

**注意事项**：子脚本以 `WF_NOPAUSE` 模式串联，中途不逐个暂停；任一阶段失败立即中止并提示排查方向。若阶段 2 等待超时（5 分钟），按提示单独重跑阶段 3/4 对应脚本即可（`adb-auth-a.bat` 末尾会自动恢复无线连接）。

---

### 3.2 `adb_auth_mgr.py` —— 核心授权管理工具

**功能**：管理设备已信任的 adb 主机公钥。

**子命令一览**：

| 子命令 | 功能 | 需要 root |
|---|---|---|
| `list` | 列出设备已信任的主机公钥 | 否 |
| `verify` | 校验指定公钥是否已获授权 | 否 |
| `add` | 写入公钥，授予永久免确认授权 | 是 |
| `ensure-local` | 把本机公钥固化到永久层与开机源（修复弹窗只点“确定”的临时授权） | 是 |
| `export` | 导出已信任公钥到本地文件（`--temp` 导出临时授权） | 否 |
| `remove` | **统一移除/清理入口**（原 remove+purge 合并）：`remove <序号|指纹前缀>` 单键三层移除；`remove all [--include-local]` 批量清理（默认保留本机） | 是 |
| `purge` | [兼容别名] 等价于 `remove`，语法不变，建议改用 `remove` | 是 |

**TWRP 模式（`--twrp`）**：设备处于 recovery（TWRP）时，adb shell 本身即 root（无需 su），
可对同一套存储（`adb_keys` / `adb_temp_keys.xml` / 公钥源）执行 list / verify / export / remove（含 purge 兼容别名）。
前提：data 已解密（`twrp decrypt`），否则工具报错并提示先解密。与系统态的差异：
接受 recovery 状态设备；无需 adbd 重启与"框架内存复活"复验（TWRP 无 system_server）。日常用 `scripts\twrp\twrp-keys.bat` 包装（详见 4.7 节）。

**`remove`（统一移除/清理入口，原 `remove` + `purge` 合并）**：公钥实际存在于 4 层——① `adb_keys`（永久）、② `adb_temp_keys.xml`（临时，
ABX 二进制 XML）、③ `/data/adb/adb_pubkey.txt`（开机公钥源，`99-adb-auto.sh` 每次开机整份追加回
`adb_keys`）、④ `system_server` 内存中的已确认公钥集合。`remove` 通过目标参数区分两种行为：

```bat
rem —— 单键移除：序号或指纹前缀（三层联动清理）——
python adb_auth_mgr.py remove 3                         rem 按 list 序号移除；只做文件层校验，不重启 adbd
python adb_auth_mgr.py remove C6:5F:41:5A               rem 按指纹前缀移除（三层匹配，含仅存在于临时层/公钥源的记录）
python adb_auth_mgr.py remove C6:5F:41:5A --reboot      rem 三层清除后直接重启手机，彻底清空框架内存 ④（推荐）
python adb_auth_mgr.py remove 3 --restart-adbd          rem 仅观察是否会被框架复活；等待设备上线后回读三层
python adb_auth_mgr.py remove C6:5F:41:5A --dry-run     rem 预览将移除的公钥及其所在层

rem —— 批量清理：all（原 purge all）——
python adb_auth_mgr.py remove all                       rem 清除全部非本机公钥（三层），保留本机
python adb_auth_mgr.py remove all --dry-run             rem 预览将清除/保留的公钥清单
python adb_auth_mgr.py remove all --reboot              rem 清除后自动重启（清空框架内存 ④）
python adb_auth_mgr.py remove all --include-local       rem 连本机一起清（公钥源清空，开机不再自动恢复）
```

**兼容迁移**：`purge` 保留为兼容别名，语法不变、行为等价，仅打印迁移提示；旧脚本（含 `twrp-keys.bat`）无需修改即可继续使用，建议今后统一使用 `remove`：

| 旧写法 | 等价新写法 |
|---|---|
| `purge all` | `remove all` |
| `purge <指纹前缀>` | `remove <指纹前缀>` |
| `purge all --include-local / --reboot / --dry-run` | `remove all --include-local / --reboot / --dry-run` |
| `remove <序号|指纹前缀>` | 不变 |

- 序号按 `list` 永久层编号；指纹前缀在 永久+临时+公钥源 三层合并匹配，可命中多条（旧 `remove` 只删第一条永久层匹配，已统一为全删）。
- 默认通过本机 `~/.android/adbkey.pub` 识别"本机公钥"并保留；`all` 且无法识别本机时会拒绝执行以防误清。
- ② 为 ABX 二进制无行结构，含目标公钥时**整体删除**（框架自动重建，永久授权不受影响）。
- ①③ 按公钥 base64 前缀过滤后 cat 回写原文件（保留 inode/属主/权限/SELinux 上下文）。
- 默认**不重启 adbd**——重启 adbd 会让 ④ 内存中的已确认公钥集合重新落盘，造成“删完又出现”。三层文件删除后会按 key_id 回读校验，任一仍存在即报错退出，不再误报成功；彻底撤销用 `--reboot`。
- `--reboot` 与 `--restart-adbd` 互斥。若移除的是当前电脑的公钥，重启后本机可能变 `unauthorized`，需改用另一台已授权电脑或 TWRP 校验。
- 删除前备份 `adb_keys`、`adb_temp_keys.xml` 与 `/data/adb/adb_pubkey.txt`（存在时）；push 或写入失败会中止并保留备份。

**`export --temp`（导出临时授权公钥）**：手机弹窗手动确认的公钥只进入临时授权存储
`/data/misc/adb/adb_temp_keys.xml`，**不进** `/data/adb/adb_pubkey.txt` 公钥源——MIUI 每次开机重建
`adb_keys` 时会被冲掉，该设备下次连接需重新授权。可先导出临时公钥再用 `add` 提升为永久免确认：

```bat
python adb_auth_mgr.py export temp_keys_backup.pub --temp   rem 导出临时授权
python adb_auth_mgr.py add temp_keys_backup.pub --comment "另一台设备"  rem 提升为永久
```

临时授权存储为 ABX 二进制 XML，无注释字段，导出时注释以 `temp@指纹` 占位；公钥 base64 与永久授权
格式一致，导出文件可直接用于 `add`。

**`ensure-local`（固化本机公钥）**：在小米/HyperOS 上，弹窗只点“确定”而不勾选“一律允许使用这台
计算机进行调试”时，本次授权可能只存在于 `system_server` 内存——`adb_keys` 与 `adb_temp_keys.xml`
都不落盘，重启后即使 `99-adb-auto.sh` 开启了 adb/5555，也会因为没有公钥源而再次 `unauthorized`。
连接成功后执行：

```bat
python adb_auth_mgr.py ensure-local
```

即可把本机 `~/.android/adbkey.pub` 同步写入永久层和 `/data/adb/adb_pubkey.txt`；命令是幂等的，
已存在时不会重复写入。`wifi-adb.bat` / `cast.bat` 在连接成功后会自动调用这条命令；首次连接时会
等待你在手机上点“确定”（最长 60 秒）。

**1）最简写法**：

```bat
python adb_auth_mgr.py add "C:\Users\Arilt\.android\adbkey.pub"
```

**2）指定备注名称（推荐，便于日后辨认是哪台电脑）：**

```bat
python adb_auth_mgr.py add "C:\Users\Arilt\.android\adbkey.pub" --comment "Arilt@Office-PC"
```

**3）多台设备同时连接时，指定目标设备序列号：**

```bat
python adb_auth_mgr.py --serial 38858e08 add "C:\Users\Arilt\.android\adbkey.pub" --comment "MyPC"
```

> 注意 `--serial` 是全局参数，必须放在 `add` 之前，写成 `add ... --serial xxx` 会不生效。

**4）先用 dry-run 预览，确认无误再真正写入：**

```bat
python adb_auth_mgr.py add "newhost.pub" --comment "ZhangSan-ThinkPad" --dry-run
```

**5）adb 不在默认目录时，用环境变量指定：**

```bat
set ADB_BIN=D:\tools\adb.exe
python adb_auth_mgr.py add "newhost.pub" --comment "MyPC"
```

---

### 3.3 `add` 命令完整格式

```
python adb_auth_mgr.py [--serial 设备序列号] add 公钥文件路径 [--comment 备注名称] [--dry-run]
```

| 优先级 | 来源 | 说明 |
|---|---|---|
| 1 | 环境变量 `ADB_BIN` | 可指向 `adb.exe` 文件，也可指向其所在目录；用于手动覆盖 |
| 2 | 项目根目录 `platform-tools\adb.exe` | 随包分发的版本，优先使用 |
| 3 | 系统 `PATH` 中的 `adb` | 检测系统是否已安装（`where adb`） |
| 4 | 旧路径 `F:\platform-tools\adb.exe` | 兼容原始开发环境 |
| 5 | **自动下载** | 以上都没有时，下载 Google 官方 platform-tools 到项目根目录 |

| 参数 | 是否必填 | 位置 | 说明 |
|---|---|---|---|
| `--serial 序列号` | 否 | **必须写在 `add` 前面** | 指定目标设备序列号。多台设备同时在线时必填；不填则自动选择唯一处于 `device` 状态的设备 |
| `add` | 必填 | 固定子命令 | 表示执行“写入授权”操作 |
| `公钥文件路径` | 必填 | 紧跟 `add` | 要授权的电脑公钥文件，通常是 `C:\Users\<用户名>\.android\adbkey.pub`；路径含空格时加英文双引号 |
| `--comment 备注` | 否 | 公钥路径之后 | 给这条授权起个名字，便于日后识别（如电脑名、使用者）。**不填则自动使用公钥文件自带的注释** |
| `--dry-run` | 否 | 命令末尾 | 只演示、不写设备。用于先预览将写入的内容和完整流程 |

- **授权自己这台电脑**：直接用 `C:\Users\<用户名>\.android\adbkey.pub`
- **授权别人的电脑**：让对方把他的 `%USERPROFILE%\.android\adbkey.pub` 发给你，用那个文件执行 `add`
- 若电脑上没有该文件，说明还没用 adb 连过设备；任意执行一次 `adb devices` 并授权后会自动生成

---

### 3.4 `add` 执行流程（写入时发生了什么）

1. **检查 root** —— 确认设备 shell 能取得 `su`，否则报错退出
2. **解析公钥** —— 读取公钥文件，校验格式，计算指纹（SHA256，用于去重和比对）
3. **幂等检查** —— 若该公钥已在授权列表中，直接提示“已授权”并退出，**不重复写入**
4. **备份** —— 把当前授权列表备份到脚本同目录的 `adb_auth_backups\adb_keys.<时间戳>.bak`
5. **合并写入** —— 原列表 + 新公钥合并去重，push 到设备 `/data/local/tmp/`，再覆盖写入 `/data/misc/adb/adb_keys`
6. **修复权限** —— 设置属主 `system:shell`、权限 `640`、SELinux 标签 `u:object_r:adb_keys_file:s0`，然后 `sync`
7. **同步开机脚本** —— 若设备存在 Magisk 开机公钥源 `/data/adb/adb_pubkey.txt`，同步追加，防止某些 ROM 开机时重建 `adb_keys` 把新公钥冲掉
8. **重启 adbd** —— `setprop ctl.restart adbd` 让调试守护进程重新读取授权列表
9. **回读验证** —— 等待通道恢复后重新读取 `adb_keys`，确认新公钥已在其中

---

### 3.5 冲突与错误处理（`add` / `remove`）

| 情况 | 工具行为 |
|---|---|
| 公钥已存在（内容相同） | 幂等跳过，提示“已获永久授权，无需写入”，不做任何修改 |
| 公钥内容相同、注释不同 | 视为同一把钥匙（ADB 认证只认公钥本身），跳过 |
| 没有设备处于 `device` 状态 | 报错：`没有处于 device 状态的设备` |
| 多台设备未指定 `--serial` | 报错并列出所有设备，要求用 `--serial` 指定 |
| 设备未 root | 报错：`写入授权存储需要 root` |
| 公钥文件不存在 / 格式无效 | 报错并退出，不修改设备 |
| push / 写入失败 | 报错并给出原因，本地临时文件会被清理 |
| 写入后回读不到公钥 | 输出 `[WARN]`，提示检查 |
| `remove` 文件层回读仍发现目标公钥 | 报错退出，不继续重启，避免框架复活后误判成功 |
| `remove --restart-adbd` 后公钥被框架写回 | 明确警告 `system_server` 内存复活，并提示改用 `--reboot` |
| 原授权列表非空 | 写入前自动备份，可随时回滚 |

**回滚方法**：用备份文件覆盖设备上的 `adb_keys` 即可，例如

```bat
adb push "adb_auth_backups\adb_keys.20261201_190000.bak" /data/local/tmp/adb_keys.bak
adb shell "su -c 'cp /data/local/tmp/adb_keys.bak /data/misc/adb/adb_keys && chown system:shell /data/misc/adb/adb_keys && chmod 640 /data/misc/adb/adb_keys && setprop ctl.restart adbd'"
```

---

### 3.6 `adb-auth-a.bat` —— 切换到认证模式 A（TWRP / 系统双环境）

**功能**：恢复标准的**密钥认证**模式——只有公钥在 `adb_keys` 中的电脑才能连接，已授权电脑无需再点确认弹窗。

**按设备状态自动选择路径**：
- **TWRP（状态 `recovery`）**：调用手机端 `twrp_auth.sh a`。因 TWRP 自身即 root，**无需 su / Magisk**；脚本会先校验 data 已解密、推送 `twrp_auth.sh` 与本机公钥，再执行：保留 `adb_keys`、修正 `640 system:shell` + `adb_keys_file` 标签、`ro.adb.secure=1`。
- **系统（状态 `device`，需 root）**：走原有逻辑 `su -c 'sh /data/adb/adb-mode.sh a'`。

**使用命令**：`adb-auth-a.bat`（无参数）。

**依赖**：adb（自动确保）、一台状态为 `recovery` 或 `device` 的设备；TWRP 路径需 data 已解密（未解密先跑 `twrp-bootstrap.bat`）；系统路径需已 root 且装有 `/data/adb/adb-mode.sh`。

**注意事项**：设备选择、adb 定位与项目其他脚本一致（复用 `_ensure_adb.bat` 与 `_twrp_common.bat`）。执行后等待约 12 秒，随后自动调用 `wifi-adb.bat` 复用已有无线 IP 重连（TWRP 环境无 WiFi 则跳过）；单独运行本脚本即可恢复无线连接，无需再手动运行 `wifi-adb.bat`。这是**推荐保持的默认模式**。


---

### 3.7 `adb-auth-b.bat` —— 切换到认证模式 B（实验性，TWRP / 系统双环境）

**功能**：尝试用 `resetprop ro.adb.secure 0` 关闭 adb 认证。TWRP 下调用 `twrp_auth.sh b`，系统下走 `su -c 'sh /data/adb/adb-mode.sh b'`。

**使用命令**：`adb-auth-b.bat`（无参数，运行前有 Y/N 二次确认）。

**依赖 / 路径选择**：同 `adb-auth-a.bat`。

**注意事项**：
- **实测在本项目目标机型（Android 17 / MIUI）上无效**——全新密钥依然被拒绝，切换机制本身可用但"免认证"效果不成立。脚本开头带明确警告，请保持模式 A。
- TWRP 通常没有 `resetprop`，`setprop` 对只读属性 `ro.adb.secure` 多无效；`twrp_auth.sh b` 会如实打印设置结果，不静默。且 TWRP 的 adbd 本就常不校验认证，B 的实际意义有限。
- 想切回安全模式，运行 `adb-auth-a.bat`。
- Windows + Git Bash 的 adb 路径转换 bug：`adb pull /sdcard/xxx` 会被转成 Windows 路径而失败。用 `MSYS_NO_PATHCONV=1` 或 `adb exec-out cat`；本项目的 bat 在 cmd 下运行，不受此问题影响。

---

### 3.8 `wifi-adb.bat` —— 一键连接无线 adb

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

### 3.9 `cast.bat` —— 一键投屏

**功能**：启动 scrcpy 投屏（限宽 1080、保持屏幕常亮）。**设备选择优先级**：① 显式指定的 IP → ② USB 有线设备 → ③ 已连接的无线设备 → ④ 经 USB 探测手机 IP 后无线连接。有线连接存在时优先使用有线投屏。

**使用命令**：

```bat
cast.bat
cast.bat 192.168.1.100    rem 已知 IP 时直接指定（此时跳过有线优先）
```

**参数**：可选的第 1 个参数为手机 IP；不传则自动按上述优先级选设备。

**依赖**：adb（自动确保）、scrcpy（缺失时按 Y 自动下载最新版到独立目录 `scrcpy\`）。

**注意事项**：
- 若缺少 `scrcpy\scrcpy.exe`，脚本会提示并在你输入 Y 后调用 `_download_scrcpy.ps1` 从 GitHub 下载最新版 Windows 64 位 scrcpy 并解压到 `scrcpy\`；旧版位于 `platform-tools\` 的 scrcpy 会自动迁移到该独立目录，同时补齐缺失的 SDL/FFmpeg 运行库 DLL 与 `scrcpy-server`（只补缺失文件，不覆盖新版本）；这一修复对已经迁移过、但缺少 DLL 的目录同样生效。选择 N 则退出并给出手动下载地址。
- 投屏退出后自动恢复调用方控制台代码页，避免工作流后续中文乱码。
- 投屏窗口关闭不影响设备；`--stay-awake` 使投屏期间设备保持唤醒。

---

### 3.10 `twrp-bootstrap.bat` —— 【TWRP】一键启用 ADB

**功能**：在 TWRP(recovery) 中完成"解密 → 写公钥 → 打开 ADB"的完整引导，是"在 TWRP 中启用 ADB"方案的可复用脚本。完整流程见第四节。

**使用命令**：

```bat
twrp-bootstrap.bat                 rem 两个密码均来自 twrp_secret.json 或交互输入
twrp-bootstrap.bat 222222          rem 第1参数=主用户密码（会留在命令行历史中）
twrp-bootstrap.bat 222222 333333   rem 第1参数=主用户，第2参数=第二用户(用户10)密码
```

**参数**：
| 参数 | 说明 |
|---|---|
| 第 1 个 | 主用户（用户 0）解密密码；不传则按 `twrp_secret.json` → 交互输入获取 |
| 第 2 个 | 第二用户（用户 10 / 分身）解密密码；仅在确认解锁第二用户时用到，不传则读 `password2` 或交互输入 |

**第二用户处理（在解密校验之前）**：主用户 `twrp decrypt` 执行后，脚本**先**检测是否存在第二用户（`/data/system/users/10.xml` 或 `/data/user/10`）并询问"是否需要解锁第二用户"（回答 `Y` 才用第二密码再执行一次 `twrp decrypt`，回答 `N`（默认）则跳过），**然后**才做解密校验。这样即使双用户手机在 TWRP 里报"用户 0 成功、用户 10 失败"，也不会在询问之前就被校验中止。若校验仍失败，脚本会再询问"是否仍继续写入公钥等后续步骤"（默认 `N`），由用户决定是否带着未完全解密的 data 继续——这一步不依赖第二用户是否检测成功，确保双用户手机在任何情况下都能选择跳过并继续。

**环境变量**：
| 变量 | 说明 |
|---|---|
| `ADB_PUB` | 指定要写入的本机公钥路径；不设则用 `%USERPROFILE%\.android\adbkey.pub` |

**依赖**：手机处于 TWRP、USB/无线 adb 通道可用（状态 `recovery`）、adb（自动确保）、本机 adb 公钥。

**注意事项**：
- 解密是**会话级**的：每次重启进 TWRP 都要重跑。
- 密码**不硬编码**：来源优先级为 命令行参数 > `twrp_secret.json` > 隐藏式交互输入；详见第四节。
- 双重密码分别取 `json` 的 `password` / `password2` 字段；`password2` 留空时若确认解锁第二用户会转为交互输入。
- 解密校验采用**多路径**（`/data/misc/adb`、`/data/data`、`/data/user/0`、`/data/app` 任一可读即通过），因此"用户 0 成功、用户 10 失败"不会被误判为整体失败。
- 失败时给出明确原因（密码错误、通道 offline 等），不会静默。

---

### 3.11 `twrp_auth.sh` —— 【TWRP】手机端认证/授权逻辑

**功能**：由 PC 端通过 `adb shell sh /data/local/tmp/twrp_auth.sh <子命令>` 调用的手机端脚本，实现 A/B 认证逻辑的 TWRP 等价版。TWRP 自身即 root，不依赖 `su` / Magisk / `resetprop`。

**子命令**：

| 子命令 | 功能 |
|---|---|
| `install-key` | 从 `/data/local/tmp/twrp_adb_pubkey.txt` 安装公钥到 `adb_keys`（幂等去重），修正 `640 system:shell` + `adb_keys_file` 标签，并同步开机公钥源 |
| `a` | 模式 A：保留密钥认证，`ro.adb.secure=1` |
| `b` | 模式 B：尽力置 `ro.adb.secure=0`，并如实打印是否生效 |
| `config` | 写 `persist.sys.usb.config=adb`、`service.adb.tcp.port=5555` |
| `install-autoboot` | 把 `/data/local/tmp/99-adb-auto.sh` 安装到 `/data/adb/service.d/`（Magisk 开机兜底），并确保本机公钥进入开机公钥源 `/data/adb/adb_pubkey.txt`。TWRP 自身 root、data 解密后 `/data/adb` 可写，**在 TWRP 阶段即可完成安装**，不依赖系统态 adb 通道 |
| `status` | 只读打印当前认证相关状态（含 Magisk / 开机脚本 / persist 落盘值） |

**注意事项**：`ro.adb.secure` 是只读属性，只有 `resetprop` 能真正改；TWRP 通常没有，此时 `setprop` 仅当会话有效。脚本对失败做容错并说明，不静默。运行日志写入 `/data/local/tmp/twrp_auth.log`。

---

### 3.12 `usb-mtp-adb.bat` —— 【系统态】USB 复合设备设为 mtp,adb 并固化

**功能**：在**系统运行态**（设备状态 `device`）+ Magisk root 下，把 USB 复合设备设置为 `mtp,adb`（文件传输与 adb 并存），并安装 Magisk 开机脚本固化，重启后自动兜底。

**实现方式**（与 2026-11-10 22:17 实测成功的写法一致）：

```sh
su -c 'setprop persist.sys.usb.config mtp,adb; setprop sys.usb.config mtp,adb'
```

- `persist.sys.usb.config`：持久声明，开机后由 init 读取；
- `sys.usb.config`：运行期属性，触发 USB **立即**重配置，无需重启。

**主要流程**：定位 adb → 挑选系统态设备 → root 检查（`su -c id`）→ 打印改前属性 → 双属性写入 → 等待 4 秒 → 校验 `sys.usb.state` 含 `adb`、`persist` 回读为 `mtp,adb` → 推送 `99-adb-auto.sh` 到 `/data/adb/service.d/`（`chmod 755`、`chown root:root`、`sh -n` 语法校验；该脚本现已在 TWRP 阶段由 `install-autoboot` 预装，此处幂等重装）→ 打印改后属性与设备列表。

**使用命令**：`usb-mtp-adb.bat`（无参数）。

**依赖**：系统已启动、已 root（Magisk，需在弹窗中授权 shell）。

**注意事项**：
- **不适用于 TWRP（状态 `recovery`）**：TWRP 的精简 init 没有 `su`，且 `setprop persist.*` 不落盘（详见第四节与常见问题）。TWRP 场景请用 `twrp-bootstrap.bat`。
- 配套的 `99-adb-auto.sh` 为 Magisk `late_start service` 脚本，开机后自动：**恢复 `adb_keys` 公钥**（MIUI 每次开机重建 `adb_keys` 会冲掉手写公钥，公钥源为手机上的 `/data/adb/adb_pubkey.txt`；恢复后重启 adbd）→ 补 `adb_enabled=1`（绕过 MIUI 开机不挂 ADB 的拦截）→ 无条件纠正 `persist.sys.usb.config=mtp,adb`（TWRP 会话的 resetprop 可能把落盘值污染成仅 `adb`；`sys.usb.config` 运行期缺 `adb` 时也补写）→ `service.adb.tcp.port=5555` 并按需重启 adbd（无线 adb 常驻）。
- 改动 `sys.usb.config` 时 USB 会瞬间重配置，adb 可能短暂掉线后自动恢复；若掉线未恢复，重新插拔 USB 即可。

---

### 3.13 内部辅助脚本 —— `_ensure_adb` / `_download_adb` / `_twrp_common` / `_ensure_local_auth` / `_twrp_secret`

**功能**：统一负责 adb 定位与自动安装、TWRP 设备选择/等待/解密校验/推送、本机公钥固化，以及 JSON 密码读取与隐藏输入。上层工作流脚本在启动时调用，一般无需手动运行。Windows 使用 `.bat` / `.ps1`；macOS/Linux 使用 `.sh`（见 2.5 节）。

`_twrp_common.sh` 提供与 Windows 侧同名函数：`pick_device`、`wait_device`、`get_password`、`get_password2`、`check_user2`、`check_decrypted`、`push_helper`、`_push_file`，并额外提供 `shell_quote` 以安全传递含特殊字符的 TWRP 密码。`_ensure_local_auth.sh` 在 macOS 上把“找不到 Python 3”视为错误而不是跳过，避免在公钥未固化时继续切换到模式 A。

**使用命令**（供二次开发引用）：

```bat
call "%~dp0_ensure_adb.bat"
if errorlevel 1 exit /b 1
rem 此后 %ADB% 即为 adb.exe 的完整路径
```

**注意事项**：`_ensure_adb.bat` 刻意不使用 `setlocal`，以便把 `ADB` 变量回传给调用方；修改时请勿添加。

**adb 自动下载细节**（bat 与 Python 两条路径）：

- **bat 脚本**：调用 `_download_adb.ps1`，从
  `https://dl.google.com/android/repository/platform-tools-latest-windows.zip`
  下载并解压；Windows 的 platform-tools 包在 x86_64 与 ARM64 Windows（后者经 x64 模拟）上均可运行。
- **Python 工具**：`adb_auth_mgr.py` 按当前系统自动选择包：
  - Windows → `platform-tools-latest-windows.zip`
  - Linux → `platform-tools-latest-linux.zip`
  - macOS → `platform-tools-latest-darwin.zip`
  下载后解压到项目根目录 `platform-tools\` 并赋予可执行权限。
- **下载失败**：脚本打印明确错误（含失败原因、手动下载地址、目标目录），并以非 0 退出码结束；不会静默失败。
  手动补救：下载对应 zip，把里面的 `platform-tools` 文件夹放到本目录，或设置 `ADB_BIN` 指向已有的 adb。

**scrcpy 自动下载细节**：`cast.bat` 检测不到 `scrcpy\scrcpy.exe` 时询问是否下载；输入 Y 后调用 `_download_scrcpy.ps1`，先从 GitHub API（`https://api.github.com/repos/Genymobile/scrcpy/releases/latest`）取最新版本号，再下载对应 `scrcpy-win64-vX.Y.Z.zip`（可用 `-ZipUrl` 指定固定版本），解压后的 exe / DLL / server 全部落到独立目录 `scrcpy\`，与 `platform-tools\` 分离，避免 adb 自动下载时被覆盖。手动补救：从 `https://github.com/Genymobile/scrcpy/releases/latest` 下载 win64 zip 并解压到 `scrcpy\`。

---

`_twrp_common.bat` 被 `twrp-bootstrap.bat`、`adb-auth-a.bat`、`adb-auth-b.bat` 复用，一般无需手动运行。提供以下可在 bat 中 `call` 的标签：

| 标签 | 作用 |
|---|---|
| `:pick_device` | 挑选状态为 `recovery`（或退而求其次 `device`）的设备，回传 `%TWRP_DEV%` / `%TWRP_STATE%` |
| `:get_password` | 获取主用户密码（第 2 位参数为命令行值），回传 `%TWRP_PASS%` / `%PASS_SOURCE%` |
| `:get_password2` | 获取第二用户密码（读 `password2` 字段），回传 `%TWRP_PASS2%` / `%PASS2_SOURCE%` |
| `:check_decrypted` | 多路径校验 data 已解密；无有效结果（含 adbd 短暂掉线）时自动等待重试最多 3 次，仍失败才报错 `exit /b 1` |
| `:check_user2` | 检测第二用户，回传 `%HAS_USER2%`（0/1）；区分“无第二用户”（`USER2_NO`）与“检测无响应”（自动重试，3 次后按无第二用户继续并给出 WARN） |
| `:push_helper` | 推送 `twrp_auth.sh` 与本机公钥到 `/data/local/tmp`；推送前先 `:wait_device` 确认设备在线 |
| `:wait_device` | 按 `%TWRP_DEV%` 轮询 `adb devices`（recovery/device/sideload），直到设备重新上线或超时（参数为最长等待秒数，默认 60）；设备本就在线时静默返回 |
| `:_push_file` | 单文件推送，失败后 `:wait_device` 等待设备重新上线并自动重试一次 |

注意：通过 `call file.bat :label [args]` 调用时，`%1` 是 label 名本身，真参数从 `%2` 起。脚本头部用 `goto %~1` 分发（不能用 `goto :eof`，否则 label 代码体不执行）。

密码读取由同目录 `_twrp_secret.ps1` 承担（`-Field password|password2` 读 json / 隐藏交互输入，结果经临时文件回传，规避 cmd 括号转义问题）。该 ps1 刻意保持纯 ASCII 以兼容 Windows PowerShell 5.1。

`_twrp_common.bat` 调用示例（供二次开发）：

```bat
call "%~dp0_ensure_adb.bat"
call "%~dp0_twrp_common.bat" :pick_device
if errorlevel 1 exit /b 1
```

`_twrp_common.bat` 同样刻意不使用 `setlocal`，以保证变量回传给调用方。

---

## 四、TWRP 启用 ADB：适用范围、前提与完整流程

本节说明"在 TWRP 中启用 ADB"方案的复用方式。该方案已由 `twrp-bootstrap.bat` + `twrp_auth.sh` 沉淀为可复用脚本。

### 4.1 适用范围

- 手机停在 TWRP、黑屏无法操作、或系统尚未开启 USB 调试、ADB 通道尚未建立的场景。
- 需要先解密 data（FBE）、再把本机公钥写入授权列表，从而开机进系统后免弹窗连接。
- 目标机型为 Redmi K40（alioth）及同类采用 FBE 加密、TWRP recovery 的设备；原理通用，路径/属性名按 Android 标准。

### 4.2 执行前提

| 项 | 要求 |
|---|---|
| 设备状态 | `adb devices` 显示 `recovery`（TWRP）；部分 TWRP 需在 Mount 里勾选 Enable ADB |
| 通道 | USB 数据线 + 驱动正常，或无线 adb 已连（5555） |
| 公钥 | 本机 `%USERPROFILE%\.android\adbkey.pub` 存在，或用 `ADB_PUB` 指定 |
| 密码 | 主用户与第二用户各一条，通过参数 / `twrp_secret.json` / 交互输入提供；注意改过锁屏密码后 TWRP 密码会同步变化 |
| adb | 无需预装，脚本自动检测/下载 |

### 4.3 主要流程

```
_ensure_adb（定位/下载 adb）
  → :pick_device（选 recovery 设备）
  → :get_password（主用户：参数 > json.password > 交互输入）
  → adb shell twrp decrypt <主密码>（解密 data 用户0，会话级）
  → :wait_device（等通道稳定——decrypt 触发存储重扫可能让 adbd 短暂掉线）
  → :check_user2（检测是否存在用户10；无响应自动重试）
      → 存在则询问是否解锁第二用户
          → Y：:get_password2（json.password2 / 参数2 / 交互）
                 → adb shell twrp decrypt <第二密码>
          → N：跳过
  → :check_decrypted（多路径校验 data 已挂载；无有效结果自动重试）
      → 失败且检测到双用户：询问是否仍继续（默认 Y）
      → 失败且单用户：报错中止
  → :push_helper（先 :wait_device 确认设备在线——decrypt/存储重扫可能让 adbd 短暂掉线）
      → 三个文件均经 :_push_file 推送，失败自动等待重试一次
  → twrp_auth.sh install-key（写 adb_keys，640 system:shell + 标签）
  → twrp_auth.sh config（persist.sys.usb.config=adb，无线 adb 5555）
  → twrp_auth.sh a（安全默认：密钥认证）
  → twrp_auth.sh install-autoboot（把 99-adb-auto.sh 装进 Magisk service.d，不依赖系统态 adb）
  → twrp_auth.sh status（回读校验）
```

> 多用户：FBE 设备每个用户有独立解密密码。`twrp decrypt` 对每个用户分别尝试并用同一密码；用户 10（分身/工作资料）密码通常不同，故脚本单独询问、单独解密。第二用户的询问/跳过被安排在解密校验**之前**，确保双用户手机不会因为"用户 10 失败"而在询问前就中止；若校验仍判定未解密，会再给用户一次"是否继续"的选择。

> 关键经验：`persist.sys.usb.config` 必须是 `adb`。历史上写成 `mtp,adb` 会导致 TWRP 里挂不了 MTP、整个 USB 复合配置失败，把 adb 一起带崩、recovery 下 adb 掉线。

### 4.4 密码处理（不硬编码）

主用户与第二用户**各自独立**按以下优先级获取（第二用户仅在确认解锁时才取）：

1. **命令行参数**：`twrp-bootstrap.bat <主密码> [第二密码]`——即时，但会留在命令行历史，适合临时使用。
2. **`twrp_secret.json`**：复制 `scripts\twrp\twrp_secret.example.json` 为同目录 `twrp_secret.json`，填写：

   ```json
   {
     "password": "主用户密码",
     "password2": "第二用户密码（无第二用户可留空）"
   }
   ```

   该文件已被 `.gitignore` 忽略（任意层级），不会随仓库分发。
3. **交互输入**：运行时由 PowerShell 隐藏回显输入（PS 不可用时退回明文 `set /p`）。`password2` 留空但确认解锁第二用户时，会转到交互输入。

均无密码时，脚本打印明确的三种提供方式并退出，不会猜密码、不会静默失败。旧的仅含 `password` 的单密码 json 仍兼容（第二用户走交互输入）。

### 4.5 注意事项

- 解密是会话级的，每次进 TWRP 都要重跑；用户 10 / 分身空间密码可能与主用户不同。
- TWRP 里 scrcpy 用不了（minui 渲染，无 SurfaceFlinger），投屏需进系统后用 `cast.bat`。
- `ro.adb.secure` / persist 属性跨重启是否保持取决于 ROM；TWRP 里的 `resetprop persist.*` **不保证落盘**（本次会话的 `persist.usb.config=adb` 只是会话值）。系统启动后的持久化由 Magisk 开机脚本 `/data/adb/service.d/99-adb-auto.sh` + `/data/adb/adb_pubkey.txt` 兜底——该脚本现已在 TWRP 阶段直接安装（`install-autoboot`），即使开机后 adb 不通也能生效，不再形成"阶段 3 装不上 → adb 不通"的死锁。
- 分辨率属硬件面板问题，本方案不处理；如需基础修改命令见 4.6。

### 4.6 分辨率基础命令（仅供参考，本脚本集不自动执行）

屏幕物理分辨率为 1080x2400。以下为手动修改/查看的基础命令，**不建议**在面板异常时盲目改系统显示覆盖值：

```bat
rem 查看当前状态
adb shell wm size
adb shell settings get global display_size_forced

rem 设置为 1080x2400（系统运行期，需 adb 已通）
adb shell wm size 1080x2400
adb shell settings put global display_size_forced 1080,2400

rem 恢复默认
adb shell wm size reset
adb shell settings delete global display_size_forced
```

> 早期在 TWRP 中对 `settings_global.xml` 做等长字节替换（`1080,1920` → `1080,2400`，偏移 32913/32939 与 fallback 32712/32738）属于底层修复手段，需先备份、逐字节校验，风险较高；该操作是硬件面板异常时的应急方案，不作为常规脚本提供。

### 4.7 `twrp-keys.bat` —— 【TWRP】公钥读取/导出/移除

**功能**：设备停在 TWRP（recovery）且 data 已解密时，读取、导出、移除设备公钥。内部包装
`python adb_auth_mgr.py --twrp --serial <recovery设备>`，指纹/三层存储语义与系统态完全一致。

**使用前提**：
- 手机处于 TWRP（`adb devices` 显示 recovery）；系统态设备会被拒绝并提示改用系统态工具。
- data 已解密（`twrp decrypt` 成功），否则 `/data/misc/adb` 不可读，工具会明确报错。

**用法**（双击默认执行 `list`）：

```bat
scripts\twrp\twrp-keys.bat list                        rem 列出公钥（永久 + 临时）
scripts\twrp\twrp-keys.bat export twrp_keys.pub        rem 导出永久授权公钥到本地
scripts\twrp\twrp-keys.bat export t.pub --temp         rem 导出临时授权公钥
scripts\twrp\twrp-keys.bat remove 1                    rem 按序号移除（自动备份并清理三层）
scripts\twrp\twrp-keys.bat remove 1A:54:04:77          rem 按指纹移除
scripts\twrp\twrp-keys.bat remove all --dry-run        rem 预览清除非本机公钥的效果
scripts\twrp\twrp-keys.bat remove all                  rem 清除全部非本机公钥（永久+临时+公钥源）
rem 兼容：twrp-keys.bat 旧 purge 语法仍可用（等价 remove，仅多打印迁移提示）
```

**与系统态 `adb_auth_mgr.py` 的差异**：TWRP 的 adb shell 即 root，无需 su；TWRP 的 adbd 不校验
`adb_keys`，因此 `remove` 无需重启 adbd、也不存在 system_server"框架内存复活"问题，文件层删除即生效；
`remove all --reboot`（兼容别名 `purge --reboot`）在 TWRP 中会直接重启进入系统。所有写入前仍会自动备份到 `adb_auth_backups\`。

---

## 五、结果验证方式

**方式一：写入后工具自动验证**
命令末尾会输出 `[OK] 验证通过：该公钥已在 /data/misc/adb/adb_keys 中（共 N 条）`。

**方式二：用 `verify` 单独校验**

```bat
python adb_auth_mgr.py verify "newhost.pub"
```

输出示例：
```
公钥文件 : newhost.pub
指纹     : 1A:54:04:77
sha256   : 9f2c...
------------------------------------------------------------
[OK] 已获【永久】授权：adb_keys 第 3 条，注释=ZhangSan-ThinkPad
```

**方式三：用 `list` 查看设备已信任的全部公钥**

```bat
python adb_auth_mgr.py list
```

**方式四：实际连接测试（终极验证）**
让被授权的那台电脑执行 `adb devices`，若显示 `device` 且**没有弹出“允许 USB 调试”对话框**，说明永久授权已生效。

---

## 六、安全注意事项（务必阅读）

1. **写入公钥 = 交出设备 shell 钥匙**。设备已 root 时，这把钥匙就是 root 钥匙。只写入你本人持有私钥、且**确实信任**的电脑公钥。
2. **全局信任**：`adb_keys` 是设备级列表，不区分用户；任何列在其中的公钥都能获得 shell。
3. **私钥保密**：公钥可以随意分发，但对应的 `adbkey` 私钥一旦泄露，拿到私钥的人就能以该电脑身份连接所有信任它的设备。
4. **端口暴露**：如果设备开启了无线调试（如 `5555` 端口），“端口常开 + 永久授权”意味着同一局域网内能连到该端口、并持有对应私钥的主机可直接进入。建议仅在可信网络使用，不用时关闭无线调试。
5. **合法合规**：仅在自己拥有或已获明确授权的设备上使用；不要用于未经授权的设备。
6. **撤销授权**：若某台电脑不再可信，用 `remove` 子命令移除：

   ```bat
   python adb_auth_mgr.py remove 3
   ```
   （`3` 是 `list` 输出中的序号，也可用指纹前缀）

   **撤销是三层结构，只删 `adb_keys` 不够**（已在 Redmi K40 / MIUI 实测）：

   | 层 | 位置 | 说明 |
   |---|---|---|
   | 永久授权 | `/data/misc/adb/adb_keys` | `remove` 会清理 |
   | 临时授权 | `/data/misc/adb/adb_temp_keys.xml` | 框架的 always-allow 记录，`remove` 会同步清理 |
   | 框架内存 | `system_server` 的已确认公钥集合 | **重启 adbd 时会把集合内所有公钥重新落盘**（实测即使该 PC 未连接） |

   `remove` 会先删除三层文件并按 key_id 回读校验；默认**不重启 adbd**，避免 `system_server` 内存把公钥重新写回后误报成功。彻底撤销请加 `--reboot` 直接重启手机清空框架内存；若移除的是当前电脑的公钥，重启后需改用另一台已授权电脑或 TWRP 运行 `list` 校验。若只想观察是否被框架复活，可加 `--restart-adbd`，脚本会等待设备重新上线后同时回读永久层与临时层。本项目设备上被 `install-autoboot` 加入 `/data/adb/adb_pubkey.txt` 公钥源的公钥也会在每次开机被 `99-adb-auto.sh` 补回，撤销前需确认源中无此公钥。
7. **备份回滚**：`adb_auth_backups\` 中的备份可直接 push 回设备覆盖 `adb_keys` 后重启 adbd（命令见 3.5）。

---

## 七、常见问题

| 现象 | 原因 / 处理 |
|---|---|
| 运行 bat 时满屏乱码、`'xxx' 不是内部或外部命令`、中文行被拆散 | **bat 编码被破坏**：本项目的 `.bat` 必须是 **GBK 编码 + CRLF 行尾**。若被另存为 UTF-8（尤其无 BOM），cmd 在 936 代码页下会把中文拆成乱码命令。用 VS Code 右下角编码选「GBK 重新打开」再保存，或直接重新拉取仓库文件（`.gitattributes` 已锁定 `-text` 防止转换）。不要用 `chcp 65001` 试图解决——cmd 会预读整份 bat，为时已晚 |
| 提示 `adb not found`，随后自动下载 | 正常流程；网络不通时会打印手动下载地址，请按提示操作 |
| `more than one device/emulator` | 多设备在线，用 `--serial` 指定目标 |
| `写入授权存储需要 root` | 设备未 root 或 shell 未取得 `su` |
| `cast.bat` 提示下载 scrcpy | 正常流程：输入 Y 自动下载最新版到 `scrcpy\`；网络不通时按提示手动下载 win64 zip 解压到该目录 |
| 投屏结束后中文乱码 | 已修复：scrcpy 会切控制台代码页，`cast.bat` 退出时恢复原代码页；若仍出现请在 cmd 先执行 `chcp 936` |
| 模式 B 切换后新密钥仍被拒 | 已在目标机型实测无效，属正常现象；运行 `adb-auth-a.bat` 切回 |
| 开机后授权/无线调试丢失 | 部分 ROM 会重建 `adb_keys`；`add` 已同步 Magisk 开机公钥源，若仍丢失需检查开机脚本 |
| `twrp-bootstrap.bat` 报设备 offline | ADB 通道未建立：确认手机在 TWRP、USB 为数据线、驱动正常，并在 TWRP 里开启 Enable ADB |
| TWRP 解密失败 | 密码可能已随锁屏密码变化；多用户/分身空间密码不同；重跑并换密码 |
| `twrp_auth.sh status` 显示 `data decrypted = no` | 先运行 `twrp-bootstrap.bat` 完成解密，再执行 A/B 切换 |
| TWRP 下 `ro.adb.secure` 改不动 | 只读属性需 `resetprop`，TWRP 通常没有；`setprop` 仅当会话有效，属正常现象 |
| `export` 到 `.pub` 报 Permission denied | Windows 会把纯扩展名的 `.pub` 解析成**目录**（本仓库曾因此生成过 `.pub\` 目录）；换显式文件名（如 `adb_pubkeys.pub`）导出 |

---

**文档对应版本**：2026-12-03 修订版（v3：开机兜底闭环——`install-autoboot`、workflow 阶段 3 验收跳过、`.sh` LF 锁定与 push 前 LF 化、`export` 目录名诊断、`export --temp` 临时公钥导出、`remove` 三层撤销、`pick_device` serial 校验；v2：TWRP bootstrap 体系——`twrp-bootstrap.bat` / `twrp_auth.sh` / `_twrp_common.bat`，双用户密码支持；v1：adb 自动检测与跨平台自动下载、全部 bat 移除硬编码路径）。
