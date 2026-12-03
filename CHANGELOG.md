# 变更日志

本文件记录本项目所有重要变更。格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循[语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

> 当前工作区，尚未提交。

### Fixed

- **bat 脚本在其他设备乱码 / 命令被拆散**：此前 `.bat` 用 UTF-8 无 BOM + LF 行尾写成，中文 Windows 的 cmd（936 代码页）会按 GBK 解读并把中文行拆成乱码命令。已将全部 10 个 `.bat` 转为 **GBK 编码 + CRLF 行尾**（936 原生支持），移除无效的 `chcp 65001`，注释行改为 ASCII；新增 `.gitattributes`（`*.bat -text`、`*.ps1 -text`）阻止 autocrlf 破坏字节。已用 936 代码页模拟验证：中文显示正常、无解析错误。

### Added

- **TWRP bootstrap 体系**：把早期"在 TWRP 中启用 ADB"的手工方案沉淀为可复用脚本。
  - `twrp-bootstrap.bat`：一键完成 定位 adb → 选 recovery 设备 → 取密码 → `twrp decrypt` → push 辅助脚本与公钥 → `install-key` → `config` → 模式 A → `status` 校验。
  - `twrp_auth.sh`：手机端认证逻辑，子命令 `install-key / a / b / config / status`；TWRP 自身即 root，无需 `su` / Magisk / `resetprop`。
  - `_twrp_common.bat`：公共逻辑（`:pick_device`、`:get_password`、`:check_decrypted`、`:push_helper`），刻意不使用 `setlocal` 以回传变量。
  - `_twrp_secret.ps1`：密码读取辅助（读 json / `[Console]::ReadKey` 隐藏输入），纯 ASCII 以兼容 PowerShell 5.1。
  - `twrp_secret.example.json`：密码文件模板；真实文件 `twrp_secret.json` 已加入 `.gitignore`。
- **密码不硬编码**：来源优先级为 命令行参数 → `twrp_secret.json` → 隐藏交互输入 → 明文兜底；失败时给出明确提示。
- **USB mtp,adb 固化脚本**（2026-11-10 22:17 实测方案的沉淀）：
  - `usb-mtp-adb.bat`：系统态 + Magisk root 下，`su -c` 同时写 `persist.sys.usb.config` 与 `sys.usb.config` 为 `mtp,adb`（持久声明 + USB 立即重配置），带改前/改后属性打印与逐项校验；明确拒绝 TWRP 环境（TWRP 无 `su`、`setprop persist.*` 不落盘）。
  - `99-adb-auto.sh`：11月10日 写入手机的 Magisk 开机脚本项目副本（boot_completed 后补 `adb_enabled=1`、兜底 `mtp,adb`、5555 无线 adb 常驻），由 `usb-mtp-adb.bat` 自动安装到 `/data/adb/service.d/` 并做 `sh -n` 语法校验。

### Changed

- `adb-auth-a.bat` / `adb-auth-b.bat` 改造为 **TWRP / 系统双环境**：状态 `recovery` 走 `twrp_auth.sh`（适配 TWRP 命令与路径），状态 `device` 保留原有 `su -c adb-mode.sh` 逻辑；调用方式与项目其他脚本一致。
- **目录结构重组**：脚本按阶段分类到子文件夹 —— `lib\`（内部辅助：`_ensure_adb.bat`、`_download_adb.ps1`、`_twrp_common.bat`、`_twrp_secret.ps1`）、`scripts\twrp\`（bootstrap/手机端认证/密码文件）、`scripts\system\`（usb-mtp-adb/99-adb-auto/认证A·B）、`scripts\tools\`（Python 授权工具/菜单包装/wifi-adb/cast）。所有跨文件引用路径已同步修正，`platform-tools\`、`adb_auth_backups\`、`.pub\` 仍在项目根。
- `workflow.bat`（新增根目录入口）：一键完成「TWRP 引导 → 重启等待 → USB 固化 → 认证固化 → 无线连接 → 可选投屏」六阶段；设备已在系统态时自动跳过前两阶段，可重复执行。子脚本增加 `WF_NOPAUSE` 守卫，串联执行时不逐个暂停。
- `adb_auth_mgr.py` 的 `platform-tools` / `adb_auth_backups` 路径改为定位到项目根（随目录重组）。
- `README.md` 扩充为九章，新增第五节「TWRP 启用 ADB」完整方案，并在 5.6 节提供分辨率基础修改命令（仅供手动参考）。

### Fixed

- **重启后 `unauthorized`**：`usb-mtp-adb.bat` 曾把 11月10日 初版（不含公钥恢复）的 `99-adb-auto.sh` 覆盖到手机，导致 MIUI 开机重建 `adb_keys` 后无脚本补回公钥、未解锁时无法点授权弹窗 → `unauthorized`。已恢复 `adb_keys`（640 system:shell + `adb_keys_file` 标签），并在 `99-adb-auto.sh` 顶部补回步骤 0：开机后从 `/data/adb/adb_pubkey.txt` 自动恢复公钥并重启 adbd。
- 内联 PowerShell 命令中的圆括号会干扰 cmd 的 `for /f` 解析 —— 已抽出独立 `_twrp_secret.ps1`，密码经临时文件回传。
- Windows PowerShell 5.1 按 ANSI 读取无 BOM 的 UTF-8 导致中文注释乱码、引号解析失败 —— `_twrp_secret.ps1` 改为纯 ASCII。

## [1.1.0] - 2026-12-02

> 提交 `88d3f22` — feat: Enhance ADB management with auto-download and new scripts

### Added

- `_ensure_adb.bat`：统一 adb 定位入口，优先级 `ADB_BIN` → 同目录 `platform-tools` → `PATH` → 旧路径 `F:\XiaoMi` → 自动下载；刻意不使用 `setlocal` 以回传 `ADB` 变量。
- `_download_adb.ps1`：`Invoke-WebRequest` + `Expand-Archive` 下载并解压 Google platform-tools，失败时输出明确错误与手动下载地址并以非 0 退出。
- `adb-auth-a.bat` / `adb-auth-b.bat`：A/B 认证模式切换（模式 A 密钥认证为推荐默认；模式 B 尝试 `resetprop ro.adb.secure 0`，实测在本项目目标机型无效，保留为实验性）。
- `wifi-adb.bat`：一键连接无线 adb（5555 端口）。
- `cast.bat`：一键无线 adb + scrcpy 投屏。
- Python 端 `resolve_adb()`：惰性定位 adb，缺失时按平台（Windows / Linux / macOS）自动下载对应 platform-tools。

### Changed

- 5 个 bat 脚本移除硬编码 `F:\...`，统一改为 `call "%~dp0_ensure_adb.bat"`。
- `cast.bat` 的 scrcpy 改为同目录引用并检测文件是否存在。
- `README.md` 重写为全项目文档（每个脚本的功能、命令、参数、依赖、注意事项，以及 adb 机制与 FAQ）。
- `.gitignore` 增加忽略项。

## [1.0.0] - 2026-12-02

> 提交 `2673c99` — 初始版本：ADB 公钥管理工具

### Added

- `adb_auth_mgr.py`：管理设备已信任的 adb 主机公钥，包含 `list` / `verify` / `add` / `export` / `remove` 五个子命令。
- `adb-auth-mgr.bat`：Python 工具的中文菜单式包装（双击即用）。
- `README.md`、`.gitignore`。

### Fixed

- 修复 `tempfile` 未导入却在实际 `add` / `remove` 写入路径被使用的问题（此前 `dry-run` 因提前返回未触发，真实写入必崩）。

---

版本对应的提交（本项目尚无远程仓库，故直接标注本地 commit hash）：

- `1.1.0` → `88d3f22`
- `1.0.0` → `2673c99`
- `Unreleased` → 当前工作区，基于 `88d3f22`，尚未提交
