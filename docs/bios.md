# BIOS 设置清单 与「打开 DVMT 64MB」的完整做法

> 适用：华为 MateBook 14 2020（KLVC-WXX9，Insyde BIOS，i7-10510U / UHD 630）
> 本文所有结论都在本机验证过，DVMT 修改前后各重启两次确认持久。

---

## 一、必须改的项（按优先级）

| 设置项 | 目标值 | 为什么 |
|---|---|---|
| **DVMT Pre-Allocated** | **64MB** | HiDPI 底图要放得下。**本文第二节**，是 HiDPI 的前提 |
| Secure Boot | Disable | OpenCore 未签名，开着直接不引导 |
| TPM / TCM / PTT | Disable | macOS 用不到，开启后部分机型卡引导 |
| Fingerprint | Disable | 无 macOS 驱动，且会干扰 I2C / 睡眠 |
| OS Auto Recovery / 一键恢复 | Disable | 会重建分区表，可能吃掉引导项 |
| Other Wakeup Source | Disable | 否则合盖后莫名被唤醒、耗电 |
| PXE / 网络启动 | Disable | F12 菜单里少一个无用项，也少一次 DHCP 超时 |
| Fast Boot | Disable | 否则 USB 键盘在引导菜单里可能不认 |

> 华为消费本的 BIOS 界面里**看不到** CFG Lock / DVMT / VMD / Fast Boot 这些高级项，
> 它们藏在 setup 变量里。CFG Lock 靠 OpenCore 的 `AppleCpuPmCfgLock` / `AppleXcpmCfgLock` 绕过，
> **DVMT 必须真改**（Quirk 兜不住），见第二节。

## 二、打开 DVMT 64MB（核心步骤）

### 2.1 为什么非改不可

`config.plist` 里我们要写 `framebuffer-fbmem = 64MB`。这个值**不能超过 BIOS 的实际预分配**，
否则驱动把缓冲写到保留区之外 → 满屏彩条 / 雪花 / 下边缘闪烁。

- BIOS 默认 `32MB`（可用约 19MB）时：2880×1920 底图（21.1MB）直接放不下
- BIOS `64MB` 时：底图放得下，配合正确的 `stolenmem 48M + fbmem 64M` 才不花屏

> **注意**：只改 DVMT、不改 config 参数，照样花屏。
> DVMT 是**前提**，不是解药。两者必须同时成立。

### 2.2 值怎么定

本机 BIOS 变量（`SaSetup` 区）：

| 偏移 | 含义 | 取值 |
|---|---|---|
| `0x107` | **DVMT Pre-Allocated** | `01`=32MB、**`02`=64MB**、`03`=96MB |
| `0x108` | DVMT Total Gfx Mem | `01`=128M、`02`=256M、`03`=MAX —— **不要动** |

`0x108` 是总显存上限，跟预分配无关，动了只会让人误判。

### 2.3 操作（Windows + H2OUVE）

需要的工具：`H2OUVE-W-GUIx64.exe`、`H2OUVE-W-CONSOLEx64.exe`、`WDFInst.exe`、`segwindrv*.sys/inf/cat`
（Insyde BIOS 变量读写工具，网上搜 `H2OUVE-W-GUIx64` 可得；本仓库不转载二进制）

**步骤 0 — 接电源，电量 > 50%。改 BIOS 过程中断电是最坏情况。**

**步骤 1 — 挂载 EFI 分区**（管理员 CMD）

```cmd
mountvol Z: /S
```

**步骤 2 — 装驱动**

```cmd
cd /d Z:\TOOLS\H2OUVE
WDFInst.exe
```

报错就右键 `segwindrv.inf` → 安装。

**步骤 3 — 先备份整个 BIOS（不做这步不要往下）**

```
H2OUVE-W-GUIx64.exe → File → Save BIOS → 存为 bios_backup.bin
```

命令行等价：

```cmd
H2OUVE-W-CONSOLEx64.exe -g bios_backup.bin
```

**立刻把 `bios_backup.bin` 复制到 U 盘 / 另一块盘。这是唯一的后悔药。**

**步骤 4 — 找到 `0x107`**

```
File → Load → 选 SaSetup → 跳到地址 0x107
```

判断：

| 读出值 | 含义 | 动作 |
|---|---|---|
| `01` | 32MB | 改成 `02` |
| `02` | 64MB | 已经够了，**停手** |
| `03` | 96MB | 已经够了，**停手** |
| 其它 | BIOS 布局不同 | **停手**，一个字节都别写 |

**步骤 5 — 改一个字节**

把 `0x107` 的 `01` 改成 `02`。**只改这一个字节，不要顺手改 `0x108`。**

**步骤 6 — 写回**

```
File → Save（或 Write to BIOS）
```

命令行：`H2OUVE-W-CONSOLEx64.exe -f bios_backup.bin`（写入你自己备份的文件时才是回滚，别搞混）

**步骤 7 — 验证持久**

重启进 Windows，重新导出 `SaSetup`，确认 `0x107` 仍是 `02`。
本机两次重启后都保持 `02`，说明华为没有把它重置。

### 2.4 进 macOS 后确认

```bash
# 系统实际拿到的帧缓冲配额
ioreg -l -w0 | grep -i "IOFBMemorySize"
```

本机 64MB DVMT 下报 **256MB**（仅供参考，最终以 `SaSetup 0x107 = 02` 为准）。

### 2.5 风险与回滚

| 情况 | 处理 |
|---|---|
| 还能进 Windows | `H2OUVE → File → Load → bios_backup.bin → Save` 写回 |
| 开不了机（黑屏） | 拔电源等 30 秒再上电；华为部分机型支持 Crisis Recovery（FAT32 U 盘放官方 BIOS，按 Win+B 上电），**本机未验证成功率** |
| 都失败 | 售后刷 BIOS |

**写错地址是最危险的操作**。只要做到「先备份 + 只改 0x107 一个字节 + 改前确认读出值是 01」，风险可控。

## 三、F12 引导菜单里多出来的项

F12 里的 `Open…` 是 OpenCore 工具菜单里的 `OpenShell.efi`（EFI Shell），不是系统引导项。
在 `config.plist → Misc → Tools` 里把 `OpenShell` 的 `Enabled` 设为 `false` 即可消失。

**不要删 `OpenCore` 那一项** —— 那是 macOS 的引导入口本身。

## 四、BIOS 改完之后 config 要同步改

BIOS 到了 64MB 之后，config 里就不能再写「虚报」的 stolenmem 了：

```
DeviceProperties → Add → PciRoot(0x0)/Pci(0x2,0x0)
  framebuffer-stolenmem   = 00000003   (48MB)
  framebuffer-fbmem       = 00000004   (64MB)
```

完整参数见主 README 第三节。
