# 变更日志

本文件记录本项目所有重要变更。格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循[语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]
- **`adb_auth_mgr.py purge` 彻底清除固化 + `remove` 两处清理 bug 修复**：将本次人工清钥方案固化为脚本。① `remove` 原对临时授权的 sed 用 sha256 十六进制前缀匹配——但 `adb_temp_keys.xml` 里只有公钥 base64，**从未匹配成功过**（临时授权从未被真正清理）；② toybox sed 不支持自定义分隔符 `\#...#d`，按 base64 前缀删行失败；③ 公钥源 `/data/adb/adb_pubkey.txt` 层缺失导致每次开机被 `99-adb-auto.sh` 补回（实测定位：被清的 `u0_a598@localhost` 实为 PUB 中的 `notbody@Xiaomi_14`）。修复/新增：`remove` 改用 `grep -vF` 过滤 + `cat` 回写原文件（保留 inode/属主/权限/SELinux 上下文）并自动清理临时层与公钥源层（各层先备份）；新增 `purge` 子命令一次处理三层——`all` 默认按本机 `~/.android/adbkey.pub` 识别并保留本机、`--include-local` 连本机清、`--reboot` 清后自动重启清框架内存、`--dry-run` 预览、三存储自动备份；ABX 临时层无行结构，含目标时整体删除由框架重建。已在真机端到端实测：恢复小米14公钥到两层存储 → `purge 6A:CA:E5:11` → 三层全部清除、本机保留、权限/上下文正确。
- **`adb_auth_mgr.py export --temp` 导出临时公钥**：原 `export` 只导出永久授权。新增 `--temp` 选项，从 `adb_temp_keys.xml`（ABX 二进制 XML，`get_temporary()` 正则提取）导出临时授权公钥；ABX 中无注释字段，注释用 `temp@指纹` 占位以便区分来源，公钥 base64 格式与永久授权一致、可直接用于 `add`。已实测：导出 2 条临时公钥成功，永久导出回归正常。典型用途：手机弹窗手动确认的公钥只进临时授权、易被 MIUI 重建冲掉，可先 `export --temp` 备份再用 `add` 提升为永久免确认。
- **`adb_auth_mgr.py pick_device` serial 校验**：指定的 `--serial` 不在线时（典型场景：拔掉数据线后仍传 USB 序列号，实际只剩 `IP:5555` 无线设备），原先不做校验，所有 `adb -s` 命令报 `device not found`，被静默当作"读取结果为空"显示"0 条"，误导排查。现在校验 serial 必须在 `adb devices` 的 device 列表中，否则明确报错并列出当前可用设备、提示无线连接应使用 `IP:端口`。附带确认：未解锁状态下 root 直读 `adb_keys` 正常（`read_remote` 走 `su -c cat`），免确认授权闭环在重启后未解锁时验证有效。
- **`adb_auth_mgr.py remove` 三层撤销修复**：撤销一台电脑的授权只删 `adb_keys` 不够。已在 Redmi K40 / MIUI 受控实验证实：公钥实际存在于三层——① `/data/misc/adb/adb_keys`（永久）、② `/data/misc/adb/adb_temp_keys.xml`（框架 always-allow）、③ `system_server` 内存中的已确认公钥集合；**adbd 重启时框架会把内存集合里的所有公钥整体重新落盘**（即使对应 PC 未连接，实测复现 3 次）。修复：`remove` 同步清理 ①②，重启 adbd 后自动复验（最多 20s 轮询），检测到框架复活时打印明确警告与正确流程（清理文件后直接重启手机、中间不重启 adbd，并检查 `/data/adb/adb_pubkey.txt` 公钥源）。已实际完成 Lenovo@IT23030012 公钥的彻底撤销：清理两存储 → 重启手机 → 开机后三存储校验全部为 0，本机公钥由 `99-adb-auto.sh` 自动恢复，USB/TCP adb 正常。README「安全注意事项-撤销授权」补三层结构表与正确流程。
- **wifi-adb.bat / cast.bat 优先复用已连接的无线设备 + 移除误导性示例 IP**：`192.168.1.100` 原是检测失败提示里**硬编码的示例占位 IP**（并非检测到的地址），易被误解为真实手机 IP。修复两点：① 未指定 IP 时先解析 `adb devices`，若已有 `*:5555` 且状态为 `device` 的无线连接（典型场景：阶段 4 切模式 A 重启 adbd 后 USB 设备暂未重新枚举，但 TCP 连接还在），直接提取其 IP 复用，不再依赖 `adb -d` 的 USB 检测；② 检测失败提示改为 `wifi-adb.bat <phone IP>` 占位符。已实测命中真实场景：正确识别已连接的 `10.0.0.143:5555` 并幂等连接。
- **README.md 全面重排**：统一章节编号（原先存在两个"五"两个"六"两个"八"、4.x 小节穿插错位）；重组为 目录 → 一(项目结构与授权原理，目录树与`adb_keys` 格式合并) → 二(运行环境与快速开始，补 2.1 标题) → 三(脚本与命令详解 3.1~3.13，含合并后的内部辅助节与 adb 自动下载细节) → 四(TWRP 专题 4.1~4.6) → 五(结果验证) → 六(安全注意事项，合并两版去重) → 七(常见问题，新增 `.pub` 目录陷阱行)；全部交叉引用（"详见第五节"等）同步改为新编号；`adb_auth_mgr.py` 补子命令总表。
- **`adb_auth_mgr.py export` 目录名诊断**：Windows 会把纯扩展名文件名（如 `.pub`）解析成目录，对目录 `open(w)` 报 `PermissionError`。`cmd_export` 现在：目标是目录时直接给出明确错误与示例文件名；`PermissionError` 时提示避免纯扩展名文件名。不再抛裸 traceback。
- **workflow.bat 新增阶段 2.5 开机兜底验收**：TWRP 阶段 `install-autoboot` + Magisk 开机兜底已覆盖 USB 固化/认证写入职责后，重启进系统后只读检查三项（`persist.sys.usb.config` 含 mtp、`service.adb.tcp.port`=5555、`sys.usb.state` 含 adb）：全达标则跳过阶段 3/4（打印实际属性值），任一不达标才执行幂等修复。阶段 5/6 不变。
- **重启进系统后 USB 调试未开启（开机兜底死锁）**：`99-adb-auto.sh`（补 `adb_enabled=1`、USB 补 adb、5555、公钥恢复）原依赖阶段 3（系统态 adb 可用后 `usb-mtp-adb.bat`）安装；一旦某次开机 adb 未起来，脚本装不上，adb 永远起不来，形成死锁。修复：`twrp_auth.sh` 新增 `install-autoboot` 子命令——TWRP 自身 root 且 data 解密后 `/data/adb` 可写，在 TWRP 阶段直接安装开机脚本（`sh -n` 语法校验、检查 Magisk 存在、追加本机公钥到 `/data/adb/adb_pubkey.txt`）；`twrp-bootstrap.bat` 与 `adb-auth-a.bat` 在模式 A 后执行它，`usb-mtp-adb.bat` 阶段保留为幂等重装。同时 `:push_helper` 对 `99-adb-auto.sh` 也做 push 前 LF 化（与 twrp_auth.sh 相同防线）。`99-adb-auto.sh` 的 USB 逻辑改为**无条件纠正** `persist.sys.usb.config=mtp,adb`（旧逻辑在落盘值被 TWRP resetprop 污染成仅 `adb` 时会跳过纠正）。`status` 新增 Magisk / 开机脚本 / persist 落盘值诊断行。
- **双用户手机解密校验前置中止**：`twrp-bootstrap.bat` 原流程为"主用户 decrypt → :check_decrypted 硬校验 → 询问第二用户"。双用户手机在 TWRP 里常报"用户 0 成功、用户 10 失败、Data 分区已成功解密"，但目录级校验判未解密并 `exit /b 1`，导致**在询问第二用户之前就中止**（`workflow.bat` 阶段 1 同样受影响）。修复：将 `:check_user2` 检测/询问/跳过**前移**到校验之前；校验失败且检测到双用户时，改为询问"是否仍继续写入公钥等后续步骤"（默认 Y），单用户仍按原样报错中止。README.md 流程与说明同步更新。校验失败后的"是否继续"询问不依赖第二用户检测结果，避免 `/data` 视图不可读导致检测不到第二用户时仍被硬中止。

> 当前工作区，尚未提交。

### Added

- **双用户（用户 10 / 分身）支持**：`twrp-bootstrap.bat` 在主用户解密成功后用 `:check_user2` 检测是否存在第二用户（`/data/system/users/10.xml` 或 `/data/user/10`）；存在则询问"是否需要解锁第二用户"，回答 Y 才用第二密码执行 `twrp decrypt`，N 则跳过。第二用户密码与主用户不同，独立获取。
- **密码 json 预留两位**：`twrp_secret.json` / `twrp_secret.example.json` 新增 `password2` 字段；`_twrp_secret.ps1` 增加 `-Field password|password2`；`_twrp_common.bat` 新增 `:get_password2`（回传 `%TWRP_PASS2%` / `%PASS2_SOURCE%`）。旧的单密码 json 仍兼容。`twrp-bootstrap.bat` 第 2 个命令行参数对应第二用户密码。

### Fixed

- **多用户场景解密被误判失败**：`:check_decrypted` 原只检查 `/data/misc/adb` 单路径，当"用户 0 解密成功、用户 10 解密失败"时误判整体未解密。改为多路径检测（`/data/misc/adb`、`/data/data`、`/data/user/0`、`/data/app` 任一可读即通过），第二用户未解锁不再拖累主用户。
- **三个 system 脚本编码损坏**：`adb-auth-a.bat` / `adb-auth-b.bat` / `usb-mtp-adb.bat` 在工作区中是 UTF-8 的 `?` 替换字符 + 非法 GBK 字节混合（此前批量注释 ASCII 化时被破坏，非合法 GBK）。已从 git HEAD 的完好 GBK 版本恢复，并重新插入有效的 `TWRP_DEV` 空值 guard。现全部 10 个 bat 均通过「合法 GBK + 纯 CRLF」校验。
- **`unknown command twrp` / 目标设备编号为空（换电脑后 bootstrap 失败）——真正的根因已定位并修复**：`_twrp_common.bat` 头部原有 `goto :eof`。在 Windows cmd 中，`call file.bat :label` 是**从文件开头顺序执行**的，前置 `goto :eof` 会让脚本在到达任何 label 前就直接返回调用方 —— 于是 `call ... :pick_device` 的代码体从未执行，`TWRP_DEV` 始终为空，`-s %TWRP_DEV% shell twrp decrypt` 里 `-s` 吞掉 `shell`，`twrp` 变成 adb 子命令报 `unknown command twrp`。修复：头部改为参数分发 `if "%~1"=="" exit /b 0` + `goto %~1`（既支持 `call :label`，又防止双击直接执行）；`get_password` 的真参数位从 `%1` 改为 `%2`（因 `%1` 被 label 占用）。已用模拟 adb 做端到端受控测试：`pick_device` 正确回传 `38858e08/recovery`、`get_password` 正确取到密码、`check_decrypted` 正常。此前误判为 unauthorized 授权问题并加的空值保护/guard 保留（作为防御性检查仍有效），并补充 `unauthorized` 状态提示。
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

- `_ensure_adb.bat`：统一 adb 定位入口，优先级 `ADB_BIN` → 同目录 `platform-tools` → `PATH` → 旧路径 `F:\` → 自动下载；刻意不使用 `setlocal` 以回传 `ADB` 变量。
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
