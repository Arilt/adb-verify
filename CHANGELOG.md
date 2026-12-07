# 变更日志

本文件记录本项目所有重要变更。格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循[语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

## [1.5.0] - 2026-12-04

> 本轮迭代：macOS 适配与一键工作流。

### Changed

- **`remove` 与 `purge` 合并为统一命令 `remove`**：原先两者底层清理动作高度重合（都是三层删除 + 文件层回读 + 默认不重启），仅在目标来源与批量能力上有差异。合并后 `remove <序号|指纹前缀>` 为单键三层移除，`remove all [--include-local]` 为批量清理（默认保留本机，`all` 且无法识别本机时拒绝执行）；指纹前缀在 永久+临时+公钥源 三层合并匹配（可命中仅存在于临时层/公钥源的记录，可命中多条——旧 `remove` 只删第一条永久层匹配，已统一为全删）；`--dry-run` 两种模式均可用；`--reboot` / `--restart-adbd` 互斥且两种模式均可选。内部收敛为 `_build_pool` / `_delete_targets` / `_post_remove_actions` 共享实现，移除无调用方的 `clean_key_everywhere`。**兼容迁移**：`purge` 保留为兼容别名，语法不变、行为等价，仅打印迁移提示，旧脚本与 `twrp-keys.bat` 无需修改。README 命令矩阵、撤销说明（3.4/4.7）与迁移对照表同步更新。

### Added

- **macOS 适配（核心工具 + 日常连接/投屏）**：`adb_auth_mgr.py` 补充 macOS Android Studio 默认 SDK 路径（`~/Library/Android/sdk/platform-tools/adb`）探测与 macOS/Linux 用法示例；新增 `lib/_ensure_adb.sh`（等价 `_ensure_adb.bat`：`ADB_BIN` → 项目 `platform-tools` → `PATH` → SDK 路径 → 自动下载，自动 `chmod 755`并清除 Gatekeeper quarantine 属性）、`lib/_download_adb.sh`（curl 下载 darwin/linux platform-tools）、`scripts/tools/wifi-adb.sh`（等价 `wifi-adb.bat`：复用已有 :5555 → USB 探测 IP → connect → 授权等待 → ensure-local）、`scripts/tools/cast.sh`（等价 `cast.bat`：有线优先，缺 scrcpy 按 Y 走 `brew install scrcpy`；Windows 侧的代码页恢复与 DLL 迁移逻辑不适用于 macOS）。Windows 流程零改动；shell 文件由 `.gitattributes` 锁定 LF。README 新增 2.5 节（命令矩阵、权限限制、缩放/深色模式说明与 10 项 macOS 兼容性验证清单）。

- **macOS 一键工作流**：新增 `workflow.sh` 与 Finder 双击入口 `workflow.command`，把 Windows `workflow.bat` 的六阶段完整移植到 macOS/Linux：TWRP 引导、重启等待、开机兜底验收、USB `mtp,adb` 固化、先固化公钥再切模式 A 并自动恢复无线、可选 scrcpy 投屏。系统态设备自动跳过阶段 1/2/3；`WF_ADB_READY` / `WF_DEV` / `WF_KEY_ENSURED` 门控与 Windows 等价。配套新增 `lib/_twrp_common.sh`（设备选择/等待、TWRP 密码读取、解密校验、第二用户检测、辅助文件推送与重试）、`lib/_ensure_local_auth.sh`（macOS 缺 Python 3 时失败而非跳过）、`scripts/twrp/twrp-bootstrap.sh`、`scripts/system/usb-mtp-adb.sh`、`scripts/system/adb-auth-a.sh`。README 的目录树、2.1/2.2/2.5/3.1/3.13 与验证清单同步更新。

### Fixed

- **`remove` 删除后误报“复验通过”且公钥被框架写回**：原实现在 `setprop ctl.restart adbd` 后只固定 `sleep`，既不等待指定 serial 重新上线，也只回读 `adb_keys` 一层；设备重枚举窗口中的空读被当成“目标已删除”，于是打印 `[OK]`，随后 `list` 又看到同一指纹在永久层和临时层。修复：新增 `key_hits_in_layers()` 按 key_id 解析三层文件，`die_if_still_present()` 在任何重启前做文件层回读（三层任一仍存在即报错退出）；`remove` 默认不再主动重启 adbd（避免立刻触发 system_server 内存复活），改为显式 `--reboot`（彻底撤销，推荐）或 `--restart-adbd`（观察复活，等待设备上线后同时回读永久与临时层）。`purge` 也在重启前加入同样的三层文件层回读。删除前新增临时授权存储备份，并补齐 push/写入失败检查。README 的撤销流程与选项说明同步更新。

## [1.4.0] - 2026-12-04

> 提交 `0024e92` - feat: TWRP 公钥管理与工作流阶段重编号。(#9)

### Added

- **TWRP 公钥管理（`--twrp` 模式 + `twrp-keys.bat`）**：设备停在 TWRP（recovery）且 data 已解密时，可读取/导出/移除设备公钥，与系统态共享同一套实现与指纹语义。`adb_auth_mgr.py` 新增全局 `--twrp` 参数：`su()`/`read_remote` 在 TWRP 下不再包装 `su -c`（TWRP adb shell 即 root）；`pick_device`/`wait_device_online` 接受 recovery 状态；新增 data 解密前置检查（未解密时明确报错并提示先 `twrp decrypt`）；`remove` 在 TWRP 下跳过 adbd 重启与"框架内存复活"复验（无 system_server），`purge` 提示同步调整；`backup_raw`/`grep_b64_in_file` 收敛到统一封装。新增 `scripts\twrp\twrp-keys.bat` 包装（双击默认 list，支持 list / export [--temp] / remove <序号|指纹> / purge all|指纹 [--dry-run|--include-local|--reboot]；系统态设备会被拒绝并提示改用系统态工具）。

### Changed

- **阶段显示重新编号（验收独立成阶段 3）**：原 `2.5` 开机兜底验收升级为阶段 3 并加上独立标题横幅，后续 USB 固化 / 认证固化 / 投屏顺延为阶段 4 / 5 / 6（分母 6）；系统态入口提示改为“跳过阶段 1/2/3，从阶段 4 开始”，超时与结束提示中的阶段号同步。仅调整显示文本，跳转标签（`:phase3` / `:phase6`）与执行顺序不变。

## [1.3.2] - 2026-12-04

> 提交 `9bbd665` — bugfix/twrp-push-auth (#8)

### Fixed

- **解密成功后校验误报“data 分区未解密”（校验无重试）**：真机（workflow 阶段 1）中 `twrp decrypt` 已成功，但随后的 `:check_user2` / `:check_decrypted` 两次 shell 校验拿到空结果——解密触发的存储重扫同样会让校验步骤撞上 adbd 不稳定窗口。且原逻辑有两个缺陷：`check_user2` 把“调用失败/空输出”静默当成“无第二用户”（双用户手机会被错误跳过第二用户解锁），`check_decrypted` 把空输出直接判为未解密报错中止。修复：bootstrap 在主/第二用户 `decrypt` 后先 `:wait_device` 等通道稳定；两个校验均改为“无有效结果 → 等待重试”（最多 3 次），只有拿到明确的 `LOCKED` 且重试耗尽才报未解密，`check_user2` 在重试耗尽后按“无第二用户”继续并输出 WARN 提示。
- **TWRP 解密后推送阶段设备短暂掉线导致阶段 1 中止**：真机（workflow 阶段 1）中 `twrp decrypt` 成功、用户检测与解密校验也通过，但紧接着 `:push_helper` 推送时报 `failed to get feature set: device not found`——decrypt 后 TWRP 重新扫描存储可能让 adbd 短暂掉线，而 push 无任何等待/重试，一次失败即中止整个工作流。修复：`_twrp_common.bat` 新增 `:wait_device`（按 serial 轮询 `adb devices`，最长等待可配，超时报错退出）与 `:_push_file`（失败后等待设备重新上线并自动重试一次）；`push_helper` 推送前先等设备在线，三个文件推送全部改走 `:_push_file`。

## [1.3.1] - 2026-12-04

> 提交 `36aaee6` — bugfix/system-auth-failed (#7)

### Changed

- **无线重连职责移入 `adb-auth-a.bat`**：`workflow.bat` 删除原阶段 5（无线连接），阶段 2.5 的跳转目标改为 `:phase6`，阶段显示编号统一重排为 1~5（后续本轮又将验收独立编号为阶段 3、顺延为 1~6）；`adb-auth-a.bat` 在系统态切完模式 A 后自动调用 `scripts\tools\wifi-adb.bat`，复用已有 `*:5555` 无线 IP 完成重连，TWRP 环境无 WiFi 则跳过。调用期间临时置 `WF_NOPAUSE=1` 避免脚本中途暂停并恢复原值；公钥固化成功后设置 `WF_KEY_ENSURED`，避免 `wifi-adb.bat` 重复检查。现在只运行 `adb-auth-a.bat` 即可恢复无线连接，超时提示与 README 同步更新。
- **系统态工作流去重（①②③）**：
  - 阶段 3.5 合并进阶段 4：`adb-auth-a.bat` 自己负责“先固化公钥 → 再切模式 A”，工作流不再单独调用 `ensure-local`；单独运行该脚本时守卫仍在。
  - 删除 `adb-auth-a.bat` 末尾的 IP 探测与 `adb connect`：无线连接统一由 `adb-auth-a.bat` 末尾调用的 `wifi-adb.bat` 处理（原逻辑在 adbd 刚重启时探测经常失败且无人使用）。
  - 三个门控环境变量去掉重复调用：`WF_ADB_READY`（`_ensure_adb.bat` 直接复用已解析的 `%ADB%`）、`WF_DEV`（`:pick_device` 复用已发现的 serial）、`WF_KEY_ENSURED`（阶段 4 成功后 `wifi-adb.bat` / `cast.bat` 跳过重复 `ensure-local`）。子脚本单独运行时变量不存在，行为不变。
  - 系统态一次工作流中 `ensure-local` 调用从 4 次降为 1 次，adb 定位从 5 次降为 1 次，设备扫描从 3 次降为 1 次，无线 connect 从 2~3 次降为 1 次。

### Fixed

- **`ensure-local` 回读假 WARN 与后续阶段设备未上线**：adbd 重启后 USB 重新枚举需要时间，原实现固定 `sleep 6` 后即回读，且紧接着 `kill-server/start-server` 又只等 1 秒；真机上出现“写入成功但回读缺失”的假 WARN，返回码仍为 0，阶段 3.5 误报 [OK]，而阶段 4 的 `:pick_device` 在设备尚未出现时直接报“未找到可用 adb 设备”（用户退出后立刻 `adb devices` 又是 `device`）。修复：新增 `wait_device_online()` 按 serial 轮询等待（最多 120 秒），回读改为 4 次重试；回读仍不完整时返回非零而不是 WARN，避免调用方误判成功。只读核查确认公钥此前已正确写入两层存储。
- **`workflow.bat` 切模式 A 后立刻 `unauthorized`（公钥固化顺序错误）**：原流程只做 USB 固化和切模式 A，从未把本机公钥写入 `adb_keys` / `/data/adb/adb_pubkey.txt`。阶段 4 的 `adb-auth-a.bat` 重启 adbd 后，若当前授权只是弹窗“确定”的会话级内存授权（未勾“一律允许”），当前电脑立即变 `unauthorized`，后续阶段因 `adb shell` 不可用连带失败；用户日志中“模式 A 生效、无线探测报 device unauthorized”即此原因。修复：新增阶段 3.5，在 adbd 重启**之前**调用 `lib\_ensure_local_auth.bat` 固化公钥并回读校验，失败即中止；阶段 2.5 的跳过分支也补做固化自检；`adb-auth-a.bat` 系统态分支前置同样的固化守卫，单独运行也不会把自己锁在外面。开机脚本从公钥源恢复的逻辑因此才有内容可恢复。
- **弹窗“只点确定”导致重启后 adb 失效**：实测确认小米/HyperOS 在只点“确定”、未勾选“一律允许”时，本次授权仅存在于 `system_server` 内存，`adb_keys` / `adb_temp_keys.xml` 均不落盘，`/data/adb/adb_pubkey.txt` 为空；重启后开机脚本虽恢复 USB 调试与 5555，却无公钥可补回，adb 仍 `unauthorized`。新增 `adb_auth_mgr.py ensure-local`：连接可用时把本机公钥同步固化到永久层与开机源（幂等、自动备份、回读校验）；`wifi-adb.bat` 在连接成功后等待授权并自动调用，`cast.bat` 也按当前投屏设备自动调用。`99-adb-auto.sh` 改为逐行去重恢复公钥源，避免整文件匹配在多行时失效。真机复现→修复→重启验证通过：USB 与 `10.0.0.143:5555` 重启后均直接为 `device`。

## [1.3.0] - 2026-12-04

> 提交 `0aebc41` — feat/autodown-scrpy (#6)

### Changed

- **`cast.bat` 投屏智能化 + scrcpy 自动下载 + 有线优先**：scrcpy 改为独立目录 `scrcpy\`（与 adb 的 `platform-tools\` 分离，避免被 adb 自动下载覆盖）；检测不到时提示并在输入 Y 后调用新增的 `_download_scrcpy.ps1`——经 GitHub API 取最新版本号、下载 `scrcpy-win64-vX.Y.Z.zip`、解压 exe/DLL/server 到 `scrcpy\`，旧版位于 `platform-tools\` 的 scrcpy 自动迁移过来，并补齐迁移时遗漏的 SDL/FFmpeg 运行库 DLL 与 `scrcpy-server`（只补缺失文件，已迁移但缺 DLL 的目录也会自动修复，避免报 `avformat-63.dll` / `SDL3.dll` 等找不到；迁移提示文字不使用 `file(s)`，避免 `)` 提前闭合 cmd 括号块并报“此时不应有 from”）。设备选择改为 显式 IP → USB 有线 → 已连接无线 → USB 探测 IP 后无线，有线优先。`.gitignore` 增加 `scrcpy/*`；README 同步更新目录树、依赖表、3.9 节与 FAQ。

### Fixed

- **双用户解密校验 WARN 条件化**：目录级校验失败时的“双用户视图偏差”警告改为仅在检测到第二用户（`HAS_USER2=1`）时输出，单用户场景不再出现误导性警告（提交 `1303d8c`）。
- **投屏结束后中文乱码**：scrcpy 在 Windows 上会把控制台输出代码页切到 UTF-8，`cast.bat` 返回后未恢复，导致调用方 GBK 中文按错误代码页显示。`cast.bat` 现在保存并恢复调用方原代码页；`workflow.bat` 在结束摘要前显式恢复 936 作为防线。

## [1.2.1] - 2026-12-04

> 提交 `c1a4b49` — bugfix-export-and-remove-auth (#5)

### Added

- **`purge` 子命令——彻底清除固化**：将人工清钥方案固化为脚本。`purge all|指纹` 一次处理三层存储（永久 `adb_keys`、临时 `adb_temp_keys.xml`、公钥源 `/data/adb/adb_pubkey.txt`），默认按本机 `~/.android/adbkey.pub` 识别并保留本机；`--include-local` 连本机一起清、`--reboot` 清后自动重启清框架内存、`--dry-run` 预览；修改前自动备份。ABX 临时层无行结构，含目标时整体删除由框架重建。已在真机端到端验证：三层全部清除、本机保留、权限/SELinux 上下文正确。
- **`export --temp` 导出临时公钥**：原 `export` 只导出永久授权，新增 `--temp` 从 `adb_temp_keys.xml`（ABX 二进制 XML）导出临时授权公钥；ABX 无注释字段，注释用 `temp@指纹` 占位以便区分来源，公钥 base64 格式与永久授权一致、可直接用于 `add`。典型用途：手机弹窗手动确认的公钥只进临时授权、易被 MIUI 重建冲掉，可先导出备份再用 `add` 提升为永久免确认。

### Changed

- **`remove` 三层撤销 + 两处清理 bug 修复**：撤销一台电脑的授权只删 `adb_keys` 不够，公钥实际存在于三层——永久授权、框架临时授权、内存中的已确认公钥集合；adbd 重启时框架会把内存集合整体重新落盘（受控实验复现 3 次）。修复：① 临时授权层原用 sha256 十六进制前缀匹配，但临时层里只有公钥 base64，从未匹配成功——改用 `grep -vF` 过滤 + `cat` 回写原文件（保留 inode/属主/权限/SELinux 上下文）并自动清理临时层与公钥源层（各层先备份）；② toybox sed 不支持自定义分隔符导致按 base64 前缀删行失败，已一并替换；③ 补齐公钥源层（缺失会导致每次开机被开机脚本补回）。重启 adbd 后自动复验（最多 20s 轮询），检测到框架复活时打印明确警告与正确流程。README 补三层结构表与正确撤销流程。
- **`pick_device` serial 校验**：指定的 `--serial` 不在线时（典型场景：拔掉数据线后仍传 USB 序列号，实际只剩无线设备），原先不做校验，所有 `adb -s` 命令报 `device not found` 却被静默当作"读取结果为空"显示"0 条"。现在校验 serial 必须在 `adb devices` 列表中，否则明确报错并列出可用设备、提示无线连接应使用 `IP:端口`。
- **`wifi-adb.bat` / `cast.bat` 优先复用已连接的无线设备 + 移除误导性示例 IP**：原检测失败提示里硬编码示例占位 IP，易被误解为真实地址。修复：未指定 IP 时先解析 `adb devices`，若已有 `*:5555` 且状态为 `device` 的无线连接直接提取其 IP 复用，不再依赖 `adb -d` 的 USB 检测；失败提示改为占位符 `wifi-adb.bat <phone IP>`。
- **`README.md` 全面重排**：统一章节编号（原先存在重复编号、小节错位）；重组为 目录 → 一(项目结构与授权原理) → 二(运行环境与快速开始) → 三(脚本与命令详解) → 四(TWRP 专题) → 五(结果验证) → 六(安全注意事项) → 七(常见问题)；交叉引用同步改为新编号；补子命令总表。

### Fixed

- **`export` 目录名诊断**：Windows 会把纯扩展名文件名解析成目录，对目录写入报 `PermissionError`。`cmd_export` 现在给出明确错误与示例文件名，不再抛裸 traceback。

## [1.2.0] - 2026-12-03

> 提交 `2df6d41` — Release/v1.2.0 (#3)

### Added

- **TWRP bootstrap 体系**：把早期"在 TWRP 中启用 ADB"的手工方案沉淀为可复用脚本。
  - `twrp-bootstrap.bat`：一键完成 定位 adb → 选 recovery 设备 → 取密码 → `twrp decrypt` → push 辅助脚本与公钥 → `install-key` → `config` → 模式 A → `status` 校验。
  - `twrp_auth.sh`：手机端认证逻辑，子命令 `install-key / a / b / config / status`；TWRP 自身即 root，无需 `su` / Magisk / `resetprop`。
  - `_twrp_common.bat`：公共逻辑（`:pick_device`、`:get_password`、`:check_decrypted`、`:push_helper`），刻意不使用 `setlocal` 以回传变量。
  - `_twrp_secret.ps1`：密码读取辅助（读 json / `[Console]::ReadKey` 隐藏输入），纯 ASCII 以兼容 PowerShell 5.1。
  - `twrp_secret.example.json`：密码文件模板；真实文件 `twrp_secret.json` 已加入 `.gitignore`。
- **密码不硬编码**：来源优先级为 命令行参数 → `twrp_secret.json` → 隐藏交互输入 → 明文兜底；失败时给出明确提示。
- **USB mtp,adb 固化脚本**：
  - `usb-mtp-adb.bat`：系统态 + Magisk root 下，`su -c` 同时写 `persist.sys.usb.config` 与 `sys.usb.config` 为 `mtp,adb`（持久声明 + USB 立即重配置），带改前/改后属性打印与逐项校验；明确拒绝 TWRP 环境。
  - `99-adb-auto.sh`：Magisk 开机脚本项目副本（boot_completed 后补 `adb_enabled=1`、兜底 `mtp,adb`、5555 无线 adb 常驻、从公钥源自动恢复公钥），由 `usb-mtp-adb.bat` 自动安装到 `/data/adb/service.d/` 并做 `sh -n` 语法校验。
- **双用户（用户 10 / 分身）支持**：`twrp-bootstrap.bat` 在主用户解密成功后用 `:check_user2` 检测是否存在第二用户；存在则询问"是否需要解锁第二用户"，回答 Y 才用第二密码执行 `twrp decrypt`，N 则跳过。第二用户密码与主用户不同，独立获取。
- **密码 json 预留两位**：`twrp_secret.json` / `twrp_secret.example.json` 新增 `password2` 字段；`_twrp_secret.ps1` 增加 `-Field password|password2`；`_twrp_common.bat` 新增 `:get_password2`。旧的单密码 json 仍兼容。
- **`workflow.bat` 根目录入口**：一键完成「TWRP 引导 → 重启等待 → USB 固化 → 认证固化 → 无线连接 → 可选投屏」六阶段；设备已在系统态时自动跳过前两阶段，可重复执行。子脚本增加 `WF_NOPAUSE` 守卫。

### Changed

- **`workflow.bat` 新增阶段 2.5 开机兜底验收**：TWRP 阶段 `install-autoboot` + Magisk 开机兜底已覆盖 USB 固化/认证写入职责后，重启进系统后只读检查三项（`persist.sys.usb.config` 含 mtp、`service.adb.tcp.port`=5555、`sys.usb.state` 含 adb）：全达标则跳过阶段 3/4（打印实际属性值），任一不达标才执行幂等修复。
- **`adb-auth-a.bat` / `adb-auth-b.bat` 改造为 TWRP / 系统双环境**：状态 `recovery` 走 `twrp_auth.sh`，状态 `device` 保留原有 `su -c adb-mode.sh` 逻辑。
- **目录结构重组**：脚本按阶段分类到子文件夹 —— `lib\`（内部辅助）、`scripts\twrp\`（bootstrap/手机端认证/密码文件）、`scripts\system\`（usb-mtp-adb/99-adb-auto/认证A·B）、`scripts\tools\`（Python 授权工具/菜单包装/wifi-adb/cast）；所有跨文件引用路径已同步修正。
- `adb_auth_mgr.py` 的 `platform-tools` / `adb_auth_backups` 路径改为定位到项目根（随目录重组）。

### Fixed

- **开机兜底死锁**：开机脚本原依赖系统态 adb 可用后才安装，一旦某次开机 adb 未起来就永远装不上，形成死锁。修复：`twrp_auth.sh` 新增 `install-autoboot` 子命令——TWRP 阶段直接安装开机脚本（`sh -n` 校验、检查 Magisk、追加本机公钥到公钥源）；bootstrap 在模式 A 后执行它，系统态阶段保留幂等重装。`:push_helper` 对开机脚本也做 push 前 LF 化。开机脚本 USB 逻辑改为无条件纠正 `persist.sys.usb.config=mtp,adb`；`status` 新增 Magisk / 开机脚本 / persist 落盘值诊断行。
- **双用户解密校验前置中止与误导提示**：原流程为"主用户 decrypt → 硬校验 → 询问第二用户"，双用户手机常报"主用户成功、第二用户失败、Data 已解密"却被目录级校验判未解密并中止，导致询问第二用户前就退出。修复：将第二用户检测/询问/跳过前移到校验之前；校验失败时统一询问"是否仍继续后续步骤"（默认 N），但仅在检测到第二用户时输出双用户视图偏差相关的 `[WARN]` 说明，单用户不再出现不适用于当前场景的警告。
- **多用户场景解密被误判失败**：`:check_decrypted` 原只检查单路径，当"主用户成功、第二用户失败"时误判整体未解密。改为多路径检测（任一可读即通过），第二用户未解锁不再拖累主用户。
- **`unknown command twrp` / 目标设备编号为空（换电脑后 bootstrap 失败）**：`_twrp_common.bat` 头部原有 `goto :eof`，而 `call file.bat :label` 是从文件开头顺序执行，导致任何 label 的代码体都从未执行、`TWRP_DEV` 始终为空。修复：头部改为参数分发 `if "%~1"=="" exit /b 0` + `goto %~1`，`get_password` 的真参数位从 `%1` 改为 `%2`。已用模拟 adb 做端到端受控测试。
- **三个 system 脚本编码损坏**：`adb-auth-a.bat` / `adb-auth-b.bat` / `usb-mtp-adb.bat` 曾出现 UTF-8 替换字符与非法 GBK 字节混合。已从 git HEAD 的完好 GBK 版本恢复并重新插入 `TWRP_DEV` 空值 guard，全部 bat 通过「合法 GBK + 纯 CRLF」校验。
- **bat 脚本在其他设备乱码 / 命令被拆散**：此前用 UTF-8 无 BOM + LF 行尾，中文 Windows cmd 按 GBK 解读导致乱码。已全部转为 GBK 编码 + CRLF 行尾，移除无效的 `chcp 65001`，注释行改为 ASCII；新增 `.gitattributes` 阻止 autocrlf 破坏字节。
- **shell 脚本换电脑后语法错误**：手机端 `.sh` 被 git autocrlf 转成 CRLF，导致 `syntax error: unexpected 'in'`。`.gitattributes` 补 `*.sh text eol=lf`，工作区转回 LF，push 前增加 LF 化防线。
- **重启后 `unauthorized`**：开机脚本曾被旧版本覆盖导致无公钥恢复、未解锁时无法点授权弹窗。已恢复公钥文件（正确属主/权限/标签），并在开机脚本顶部补回从公钥源自动恢复公钥并重启 adbd 的步骤。
- **内联 PowerShell 命令中的圆括号干扰 cmd 的 `for /f` 解析**：已抽出独立 `_twrp_secret.ps1`，密码经临时文件回传。
- **PowerShell 5.1 按 ANSI 读取无 BOM 的 UTF-8 导致中文注释乱码、引号解析失败**：`_twrp_secret.ps1` 改为纯 ASCII。

## [1.1.0] - 2026-12-02

> 提交 `3241286` — feat: Enhance ADB management with auto-download and new scripts (#2)

### Added

- `_ensure_adb.bat`：统一 adb 定位入口，优先级 `ADB_BIN` → 同目录 `platform-tools` → `PATH` → 旧路径 → 自动下载；刻意不使用 `setlocal` 以回传 `ADB` 变量。
- `_download_adb.ps1`：`Invoke-WebRequest` + `Expand-Archive` 下载并解压 Google platform-tools，失败时输出明确错误与手动下载地址并以非 0 退出。
- `adb-auth-a.bat` / `adb-auth-b.bat`：A/B 认证模式切换（模式 A 密钥认证为推荐默认；模式 B 尝试 `resetprop ro.adb.secure 0`，实测在目标机型无效，保留为实验性）。
- `wifi-adb.bat`：一键连接无线 adb（5555 端口）。
- `cast.bat`：一键无线 adb + scrcpy 投屏。
- Python 端 `resolve_adb()`：惰性定位 adb，缺失时按平台自动下载对应 platform-tools。

### Changed

- 5 个 bat 脚本移除硬编码本地路径，统一改为 `call "%~dp0_ensure_adb.bat"`。
- `cast.bat` 的 scrcpy 改为同目录引用并检测文件是否存在。
- `README.md` 重写为全项目文档（每个脚本的功能、命令、参数、依赖、注意事项，以及 adb 机制与 FAQ）。
- `.gitignore` 增加忽略项。

## [1.0.0] - 2026-12-02

> 提交 `6bbb606` — 初始版本：ADB 公钥管理工具

### Added

- `adb_auth_mgr.py`：管理设备已信任的 adb 主机公钥，包含 `list` / `verify` / `add` / `export` / `remove` 五个子命令。
- `adb-auth-mgr.bat`：Python 工具的中文菜单式包装（双击即用）。
- `README.md`、`.gitignore`。

### Fixed

- 修复 `tempfile` 未导入却在实际 `add` / `remove` 写入路径被使用的问题（此前 `dry-run` 因提前返回未触发，真实写入必崩）。

---

版本标签（tag）对应：

- `v1.0.0` → `6bbb606`
- `v1.1.0` → `3241286`
- `v1.2.0` → `2df6d41`
- `v1.2.1` → `c1a4b49`
- `Unreleased` → 当前 `main`（`c1a4b49`）之后的待发布变更
