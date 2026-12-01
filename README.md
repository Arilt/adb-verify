# ADB 信任主机授权工具 —— `add` 命令说明

> 用途：在**已获得合法授权**的 Android 设备上，把一台电脑的 ADB 公钥写入设备的永久授权列表，使这台电脑以后连接设备时**无需再点“允许 USB 调试”**，直接获得授权。
>
> 配套脚本：`adb_auth_mgr.py`（Python 3）、`adb-auth-mgr.bat`（菜单式包装，可选）

---

## 一、先理解：ADB 的“授权证书”是什么

ADB 里所说的“授权证书”**不是 X.509 数字证书**，而是电脑上一对 RSA 密钥里的**公钥**：

- 电脑上：`C:\Users\<用户名>\.android\adbkey`（私钥）和 `adbkey.pub`（公钥）
- 首次用 adb 连接设备、在弹窗点“允许”时，设备就把这个**公钥**存进 `/data/misc/adb/adb_keys`
- 之后每次连接，设备用这个公钥校验电脑身份，通过就直接放行

本工具的 `add` 命令，做的就是**把一台电脑的公钥直接写进设备的这个列表**——相当于替你提前点了“允许”，并长期有效。

---

## 二、运行环境与权限要求

| 项目 | 要求 |
|---|---|
| 电脑系统 | Windows |
| Python | Python 3（已验证 3.x） |
| adb 工具 | 放在本脚本同目录的 `platform-tools\adb.exe`；也可用环境变量 `ADB_BIN` 指定其他路径 |
| 设备连接 | `adb devices` 能列出设备，状态为 `device`（已授权） |
| 设备权限 | **必须已 root**（写入 `/data/misc/adb/adb_keys` 需要 `su`）。仅 `list`/`verify`/`export` 不需要 root |
| 使用前提 | 仅在你**本人合法拥有或已获授权**的设备上使用 |

> 多设备同时连接时，必须用 `--serial` 指定目标设备（见下文）。

---

## 三、`add` 命令完整格式

```
python adb_auth_mgr.py [--serial 设备序列号] add 公钥文件路径 [--comment 备注名称] [--dry-run]
```

### 参数说明

| 参数 | 是否必填 | 位置 | 说明 |
|---|---|---|---|
| `--serial 序列号` | 否 | **必须写在 `add` 前面** | 指定目标设备序列号。多台设备同时在线时必填；不填则自动选择唯一处于 `device` 状态的设备 |
| `add` | 必填 | 固定子命令 | 表示执行“写入授权”操作 |
| `公钥文件路径` | 必填 | 紧跟 `add` | 要授权的电脑公钥文件，通常是 `C:\Users\<用户名>\.android\adbkey.pub`；路径含空格时加英文双引号 |
| `--comment 备注` | 否 | 公钥路径之后 | 给这条授权起个名字，便于日后识别（如电脑名、使用者）。**不填则自动使用公钥文件自带的注释** |
| `--dry-run` | 否 | 命令末尾 | 只演示、不写设备。用于先预览将写入的内容和完整流程 |

### 怎么获取公钥文件

- **授权自己这台电脑**：直接用 `C:\Users\<用户名>\.android\adbkey.pub`
- **授权别人的电脑**：让对方把他的 `%USERPROFILE%\.android\adbkey.pub` 发给你，用那个文件执行 `add`
- 若电脑上没有该文件，说明还没用 adb 连过设备；任意执行一次 `adb devices` 并授权后会自动生成

---

## 四、常用命令示例

**1）最简用法 —— 授权本机（备注取自公钥文件自带注释）：**

```bat
python adb_auth_mgr.py add "C:\Users\Gocsen\.android\adbkey.pub"
```

**2）指定备注名称（推荐，便于日后辨认是哪台电脑）：**

```bat
python adb_auth_mgr.py add "C:\Users\Gocsen\.android\adbkey.pub" --comment "Gocsen@Office-PC"
```

**3）多台设备同时连接时，指定目标设备序列号：**

```bat
python adb_auth_mgr.py --serial 38858e08 add "C:\Users\Gocsen\.android\adbkey.pub" --comment "MyPC"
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

## 五、`add` 执行流程（写入时发生了什么）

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

## 六、冲突与错误处理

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
| 原授权列表非空 | 写入前自动备份，可随时回滚 |

**回滚方法**：用备份文件覆盖设备上的 `adb_keys` 即可，例如

```bat
adb push "adb_auth_backups\adb_keys.20261201_190000.bak" /data/local/tmp/adb_keys.bak
adb shell "su -c 'cp /data/local/tmp/adb_keys.bak /data/misc/adb/adb_keys && chown system:shell /data/misc/adb/adb_keys && chmod 640 /data/misc/adb/adb_keys && setprop ctl.restart adbd'"
```

---

## 七、结果验证方式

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

## 八、安全注意事项（务必阅读）

1. **写入公钥 = 交出设备 shell 钥匙**。设备已 root 时，这把钥匙就是 root 钥匙。只写入你本人持有私钥、且**确实信任**的电脑公钥。
2. **全局信任**：`adb_keys` 是设备级列表，不区分用户；任何列在其中的公钥都能获得 shell。
3. **私钥保密**：公钥可以随意分发，但对应的 `adbkey` 私钥一旦泄露，拿到私钥的人就能以该电脑身份连接所有信任它的设备。
4. **端口暴露**：如果设备开启了无线调试（如 `5555` 端口），“端口常开 + 永久授权”意味着同一局域网内能连到该端口、并持有对应私钥的主机可直接进入。建议仅在可信网络使用，不用时关闭无线调试。
5. **合法合规**：仅在自己拥有或已获明确授权的设备上使用；不要用于未经授权的设备。
6. **撤销授权**：若某台电脑不再可信，用 `remove` 子命令移除，或手动删除 `adb_keys` 中对应行后重启 adbd：

   ```bat
   python adb_auth_mgr.py remove 3
   ```
   （`3` 是 `list` 输出中的序号，也可用指纹前缀）

---

## 九、附：公钥文件格式（供进阶了解）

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

<<<<<<< HEAD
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
=======
**文档版本**：对应 `adb_auth_mgr.py`（2026-12-01 修订：修复 `tempfile` 未导入导致写入路径崩溃的问题；adb 默认路径改为脚本同目录 `platform-tools`）。
>>>>>>> 2673c99 (	new file:   .gitignore)
