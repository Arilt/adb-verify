# 变更日志

本文件记录本项目所有重要变更。格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循[语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

> 当前工作区（2026-12-02），尚未提交。

### Added

- **TWRP bootstrap 体系**：把早期"在 TWRP 中启用 ADB"的手工方案沉淀为可复用脚本。
  - `twrp-bootstrap.bat`：一键完成 定位 adb → 选 recovery 设备 → 取密码 → `twrp decrypt` → push 辅助脚本与公钥 → `install-key` → `config` → 模式 A → `status` 校验。
  - `twrp_auth.sh`：手机端认证逻辑，子命令 `install-key / a / b / config / status`；TWRP 自身即 root，无需 `su` / Magisk / `resetprop`。
  - `_twrp_common.bat`：公共逻辑（`:pick_device`、`:get_password`、`:check_decrypted`、`:push_helper`），刻意不使用 `setlocal` 以回传变量。
  - `_twrp_secret.ps1`：密码读取辅助（读 json / `[Console]::ReadKey` 隐藏输入），纯 ASCII 以兼容 PowerShell 5.1。
  - `twrp_secret.example.json`：密码文件模板；真实文件 `twrp_secret.json` 已加入 `.gitignore`。
- **密码不硬编码**：来源优先级为 命令行参数 → `twrp_secret.json` → 隐藏交互输入 → 明文兜底；失败时给出明确提示。

### Changed

- `adb-auth-a.bat` / `adb-auth-b.bat` 改造为 **TWRP / 系统双环境**：状态 `recovery` 走 `twrp_auth.sh`（适配 TWRP 命令与路径），状态 `device` 保留原有 `su -c adb-mode.sh` 逻辑；调用方式与项目其他脚本一致。
- `README.md` 扩充为九章，新增第五节「TWRP 启用 ADB」完整方案，并在 5.6 节提供分辨率基础修改命令（仅供手动参考）。

### Fixed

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

- 5 个 bat 脚本移除硬编码 `F:\XiaoMi\...`，统一改为 `call "%~dp0_ensure_adb.bat"`。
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
