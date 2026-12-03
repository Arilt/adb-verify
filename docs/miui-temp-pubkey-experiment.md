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
