# MIUI「临时公钥变永久」复现实验结论

> 项目：adb-verify（Redmi K40 / MIUI）　日期：2026-12-03 ～ 2026-12-04（实验 B 跑了两轮）
> 实验环境：三台连接方（本机 CLI `arilt@Xiaomi_14`、app 客户端 `u0_a598@localhost`、另一台电脑）

## 一、谜题与根因

**现象**：某客户端只有临时公钥（temp），重启手机后再次连接，其公钥却自动出现在永久层（`adb_keys`），全程无任何确认弹窗。

**主根因（两条叠加，均已实验证实）**：

1. **temp 跨重启存活**：MIUI 开机重建 `adb_keys` 时只清永久层，不清 `/data/misc/adb/adb_temp_keys.xml`（ABX 二进制），temp 里的公钥重启后仍在。
2. **MIUI 框架自动提升**：重连时框架在收到 PK 的**同一秒**把 temp 中命中的公钥直接写入永久层，无需用户确认；AOSP 的 `adb_allowed_connection_time` 时间窗逻辑未生效。

## 二、实验 A：PUB-only 开机自动恢复

- 前置：仅 `/data/adb/adb_pubkey.txt`（Magisk 兜底脚本公钥源）含目标公钥，永久/temp 层均无。
- 操作：重启手机 → `99-adb-auto.sh` 在开机后约 40 秒自动把公钥写回永久层（`adb_keys` mtime = 开机后 40s）。
- **结论**：开机兜底脚本独立生效，PUB 层即"永久授权备份"，重启不丢。

## 三、实验 B：temp 自动提升（核心复现）

- 前置：temp 层含目标公钥，永久层不含；重启清掉框架内存中的已确认公钥。
- 操作：客户端直接重连，全程不动手机。logcat 取证时间线：
  - `23:46:59` 框架收到 PK → **同秒**把 temp 命中的公钥写入 `adb_keys`（永久层）
  - `23:46:59` `UsbDebuggingActivity` 才弹确认框（提示"允许 USB 调试？"）
  - `23:48:00` 弹窗 61s 超时 → `Denying adb confirmation`，仅断开当次连接
- **结论**：提升发生在弹窗之前、无需任何用户交互；弹窗超时也不影响已提升的永久授权。

### 实验 B 第二轮（00:23，干净环境复验）

清永久层（保留 temp）→ 重启 → 客户端连接，**全程不点任何按钮**，完整时间线：

| 时刻 | 事件 |
|---|---|
| `00:23:21.410` | `AdbDebuggingManager` 收到 PK（小米公钥） |
| `00:23:21.483` | `UsbDebuggingActivity` 弹窗启动，`00:23:21.61` 完成绘制 |
| `00:23:21` | `adb_keys` mtime = 00:23:21（与 PK 收包**同秒**，早于任何人工点击）|
| 之后 | 用户未点按钮，重连两次均**直接连上**；logcat 中不再出现任何 PK/CK 收包（adbd 本地放行，不再走框架确认）|

**第二轮新发现**：
- **自动提升写入的条目无注释**（裸公钥）。对照：用户在弹窗点"允许"后框架写入的条目带客户端 PK 包注释。⇒ 注释有无可作为"自动提升 vs 人工确认"的取证标记（结合第四节的修正：有注释时注释值来自客户端，仍不能判写入者）。
- 弹窗与提升并行、弹窗在首次连接时仍会显示，但第一次连接本身即完成永久化；第二次重连起完全静默。
- `settings global adb_allowed_connection_time=0` 依然未能阻止提升。

## 四、修正的旧结论

- **注释 ≠ 写入者**：框架写 `adb_keys` 时的注释来自**客户端 PK 包自带注释**（app 客户端发 `u0_aXXX@localhost`，adb CLI 发 `notbody@Xiaomi_14`），不能凭注释判断是脚本写入还是框架写入。判定应以 logcat 时间线 + mtime 为准。
- **弹窗只是遮眼**：确认弹窗与自动提升并行发生，不是提升的前置条件。

## 五、关键检查点（可复用取证方法）

1. `logcat | grep -E "adb_keys|UsbDebuggingActivity|adb allowed|Denying"`，看框架写 `adb_keys` 与弹窗的先后与时间差。
2. `ls -l /data/misc/adb/adb_keys`：mtime 早于本次连接时间 ⇒ 框架主动重写（含"复活"机制）。
3. `adb shell su -c 'cat /data/misc/adb/adb_temp_keys.xml'`：重启后仍含公钥 ⇒ temp 跨重启存活。
4. `stat /data/misc/adb/adb_keys` 在重启后、重连前后各取一次，对比 mtime 跳变点。
5. 看 `adb_keys` 条目注释：**无注释 + temp 层有同 key** ⇒ 自动提升；有注释 ⇒ 客户端 PK 包自带（弹窗确认路径或其它）。

## 六、实操建议

- 想"临时授权"真的临时：断开前用 `adb_auth_mgr.py purge <指纹>` 清掉 temp 层（脚本已固化此能力），否则重连即自动转永久。
- `remove` 单条公钥失败复活的原因：adbd 重启会触发框架把内存中已确认公钥整体重写 `adb_keys`；必须按脚本的三层清除流程（adb_keys / adb_temp_keys.xml / adb_pubkey.txt）一次清干净再重启 adbd。
- 依赖 PUB 层做免确认部署是可靠的：PUB-only + 重启即可恢复永久授权，无需任何交互。

## 七、边界条件：弹窗只点“确定”且不勾选“一律允许”

2026-12-04 19:34 的真机复现显示，上述“temp 自动提升”并非所有弹窗路径都成立：

- 弹窗在 `19:31:24` 收到 PK，`19:34:09` 只点“确定”（未勾选一律允许），日志仅有 `AdbDebuggingManager: Send packet OK`；
- 当前连接变为 `device`，但 `/data/misc/adb/adb_keys`、`/data/misc/adb/adb_temp_keys.xml` **均不存在**，`/data/adb/adb_pubkey.txt` 为 0 字节；
- 即本次授权只在 `system_server` 内存中，重启后开机脚本虽然恢复 `adb_enabled=1` / `mtp,adb` / 5555，却没有公钥源可恢复，adb 再次变为 `unauthorized`。

这是“临时授权”的另一种表现，与实验 B 的“temp 跨重启存活后自动提升”不同：前者根本没有 temp 文件。修复方式是连接成功后立即执行 `python adb_auth_mgr.py ensure-local`，把本机公钥同步写入永久层与开机公钥源；`wifi-adb.bat` / `cast.bat` 已自动调用该命令。真机验证：固化后重启，USB 与 `*:5555` 均直接为 `device`，无需再点确认。


## 八、补充：`workflow.bat` 中的固化顺序（2026-12-04 复现）

第七节的结论在 `workflow.bat` 里一度没有落地，原因不是 `ensure-local` 失效，而是**调用时机**：

- 原流程阶段 3 只做 USB `mtp,adb` 固化与安装开机脚本，阶段 4 直接调用 `adb-auth-a.bat` 切模式 A；
- 模式 A 会重启 adbd。若当前授权来自第七节的“只点确定”，重启后连接立即变 `unauthorized`；
- 此后所有依赖 `adb shell` 的步骤（无线 IP 探测、`adb connect`、投屏）全部失败，日志表现为
  `device unauthorized. This adb server's $ADB_VENDOR_KEYS is not set`；
- 而 `wifi-adb.bat` / `cast.bat` 里的 `ensure-local` 自动调用也因为 adb 已无授权而根本执行不到。

修复：在阶段 4 **之前**新增阶段 3.5，设备仍为 `device` 时先执行 `ensure-local`（写入 `adb_keys` 与 `/data/adb/adb_pubkey.txt` 并回读校验），失败即中止；
`adb-auth-a.bat` 系统态分支也前置同样的守卫，单独运行不会自锁。这样开机脚本的“从公钥源恢复”才有内容可恢复，
第七节验证过的“固化后重启直接 `device`”才能在整个工作流里成立。


### 时序补充：写成功却报"回读缺失"

真机重跑阶段 3.5 时出现 `[WARN] 固化后回读不完整：adb_keys=缺失 开机源=缺失`，但阶段 4 立刻报
`未找到可用 adb 设备`，用户退出工作流后再查 `adb devices` 又是 `device`。只读复核两层存储后确认：
`adb_keys` 与 `/data/adb/adb_pubkey.txt` 均已包含本机公钥，权限/属主正确，`verify` 也是永久授权——
所谓"缺失"其实是 **adbd 重启后设备尚未重新上线，`su` 读不到文件被当成空结果**。

因此 `ensure-local` 不能靠固定 `sleep` 判断通道恢复：现改为按 serial 轮询等待设备进入 `device`（最多 120 秒），
回读失败重试 4 次；仍失败才返回非零。这样阶段 3.5 的 [OK] 才是真实成功，后续阶段也不会撞上重枚举窗口。
