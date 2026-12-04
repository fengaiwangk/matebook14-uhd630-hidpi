# MateBook 14 黑苹果：HiDPI 花屏打通 + BIOS DVMT 64MB + Intel 网卡接力

> 华为 MateBook 14（KLVC-WXX9，i7-10510U / UHD 630 / 2160×1440 3:2 内屏 / Intel AX201）
> macOS 26.7.3 + OpenCore，WhateverGreen 1.7.1
>
> - 显示：**1680×1120 HiDPI（底图 3360×2240）正常显示**，1440×960 同时恢复可用
> - BIOS：**DVMT 预分配 32MB → 64MB** 的完整做法（含备份、回滚、风险）
> - 网络：**Intel 网卡原生隔空投送 / 接力 / 通用剪贴板**，不用换博通拆机卡

---

## 一、症状

内屏在 HiDPI 下只要调到 **1440×960 及以上**（底图 2880×1920），满屏就是彩色竖条 / 雪花点 / 撕裂，
只能用 1344×896 及更低的档位。

网上（包括远景的同机型帖）流传的说法是「这块屏只能到 1344×896，再高睡眠唤醒会雪花」。
**这个说法是错的**——它是配置问题，不是屏幕极限。本文档把踩过的坑全部写出来，避免下一个人重复。

## 二、⚠️ 前置条件：BIOS 必须先改

**这一步不做，后面的参数全部白搭。**

### 2.1 要改哪些项

| 设置项 | 目标值 | 为什么 |
|---|---|---|
| **DVMT Pre-Allocated** | **64MB** | HiDPI 底图要放得下，**下面 2.2 单独讲** |
| Secure Boot | Disable | OpenCore 未签名，开着不引导 |
| TPM / TCM / PTT | Disable | macOS 用不到，可能卡引导 |
| Fingerprint | Disable | 无驱动，且干扰 I2C / 睡眠 |
| OS Auto Recovery / 一键恢复 | Disable | 会重建分区，可能吃掉引导项 |
| Other Wakeup Source | Disable | 否则合盖后被莫名唤醒 |
| PXE / 网络启动 | Disable | 少一个无用项、少一次超时 |
| Fast Boot | Disable | 否则引导菜单里 USB 键盘可能不认 |

> 华为消费本的 BIOS 界面里**看不到** CFG Lock / DVMT / VMD / Fast Boot 这些项，
> 它们藏在 setup 变量里。CFG Lock 可以用 OpenCore 的 `AppleCpuPmCfgLock` / `AppleXcpmCfgLock` 绕过，
> **但 DVMT 必须真改**，Quirk 兜不住。

### 2.2 怎么打开 DVMT 64MB

变量位置（`SaSetup` 区，Insyde BIOS）：

| 偏移 | 含义 | 取值 |
|---|---|---|
| `0x107` | **DVMT Pre-Allocated** | `01`=32MB、**`02`=64MB**、`03`=96MB |
| `0x108` | DVMT Total Gfx Mem | `01`=128M、`02`=256M、`03`=MAX —— **不要动** |

做法（Windows + H2OUVE，完整步骤见 [`docs/bios.md`](docs/bios.md)）：

```cmd
mountvol Z: /S                       :: 挂载 EFI
cd /d Z:\TOOLS\H2OUVE && WDFInst.exe :: 装驱动
H2OUVE-W-GUIx64.exe                  :: File → Save BIOS 先备份！
                                     :: File → Load → SaSetup → 跳 0x107
                                     :: 01 改成 02 → File → Save
```

**三条铁律**：

1. **先备份整个 BIOS**（`bios_backup.bin`，立刻复制到 U 盘），这是唯一的后悔药
2. **只改 `0x107` 一个字节**，`0x108` 别碰
3. 读出值不是 `01`（比如已经是 `02`/`03`，或是别的值）就**停手**，说明 BIOS 布局不同

改完重启进 Windows 再 dump 一次，确认仍是 `02`（本机两次重启都保持）。

进 macOS 后可以这样看系统实际拿到的配额：

```bash
ioreg -l -w0 | grep -i "IOFBMemorySize"
```

64MB DVMT 下本机报 **256MB**（仅供参考，最终以 `0x107 = 02` 为准）。

> **关键认知**：DVMT 64MB 是**前提**，不是**解决方案**。
> 只打开它、config 用老参数，2880×1920 照样花屏——我们就是这么被误导了半天的。
> 必须「BIOS 64MB」+「config 里 fbmem 64MB」同时成立。

### 2.3 风险

写错地址可能开不了机。备份在手时，进 Windows 用 `H2OUVE → File → Load → bios_backup.bin → Save` 即可写回；
完全黑屏时华为部分机型支持 Crisis Recovery（FAT32 U 盘放官方 BIOS，按 Win+B 上电，**成功率未验证**），兜底是售后刷 BIOS。

## 三、结论：真正起作用的是 framebuffer 参数组合

`DeviceProperties → PciRoot(0x0)/Pci(0x2,0x0)`：

| 键 | 可用值 | 含义 |
|---|---|---|
| `AAPL,ig-platform-id` | `0900a53e` | 0x3EA50009 |
| `device-id` | `9b3e0000` | **0x3E9B（不要改成 0x3EA5）** |
| `framebuffer-stolenmem` | `00000003` | 48 MB (0x03000000) |
| `framebuffer-fbmem` | `00000004` | 64 MB (0x04000000) |
| `framebuffer-unifiedmem` | `00000080` | 2 GB |
| `framebuffer-portcount` | `02000000` | 2 |

**最容易踩的坑**：把 `stolenmem` 和 `fbmem` 填反（64 / 48）。
填反之后 2880×1920 必花屏，而且看起来特别像「显存不够」，会让人一路去调 BIOS DVMT，越走越远。

正确是 **stolen 48M + fbmem 64M**，且 `device-id` 保持 `0x3E9B`（平台 ID 换了，device-id 不跟着换）。

## 四、分辨率档位（系统级，不是虚拟屏）

写 macOS 的显示 override：

```
/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-dae/DisplayProductID-8c02
```

`dae` = 3502，`8c02` = 35842，是这块 P140ZKA-BZ1 面板的 ID（十进制转十六进制）。

`scale-resolutions` 里每 12 字节是一个**大端**三元组 `(width, height, flags)`，
一对 HiDPI 要写两条：`(逻辑宽, 逻辑高, 1)` + `(2×宽, 2×高, 9)`。

本仓库 `display/DisplayProductID-8c02` 里已经包含这组 3:2 档位：

| 逻辑分辨率 | 底图像素 | 相对面板 2160 | 状态 |
|---|---|---|---|
| 1344×896 | 2688×1792 | 1.244 | 一直可用 |
| 1350×900 | 2700×1800 | 1.250 | 可用 |
| 1440×960 | 2880×1920 | 1.333 | 修复后可用 |
| 1500×1000 | 3000×2000 | 1.389 | 可用 |
| **1680×1120** | **3360×2240** | **1.556** | **修复后可用（本机当前使用）** |

用 `scripts/make-override.py` 生成，不要手写十六进制。
### 4.1 让「系统设置里只有 HiDPI 选项」

`scale-resolutions` 里每条 12 字节是 `(宽, 高, flag)`：

- `flag = 1` → 一条 **1x** 声明（列表里会出现「低分辨率」选项）
- `flag = 9` → 一条 **HiDPI** 声明，写的是**底图像素**（逻辑 = 一半）

想要「每个选项都是高清」，就**只保留 flag=9 的条目，加上一条原生 flag=1 兜底**（本机保留 `2160x1440`）。
另外注意：每条 `flag=1` 还会额外派生出一个「半尺寸 HiDPI」（例如 `1440x960` 的 1x 会带出 `720x480` 高清），
所以清掉 1x 条目后，列表会干净很多。

### 4.2 控制「系统设置里的默认档」

默认档（列表里高亮那一条）由 `target-default-ppmm` 决定，**改这个值会让当前分辨率立刻跳档**，
所以适合边写边看效果。经验值（本机 2160×1440）：

| `target-default-ppmm` | 系统选中的默认档 |
|---|---|
| 10.0699301 | 1500×1000 |
| 9.6671329 | 1440×960 |

它是**单调**的：想要的档越小，就把 ppmm 往下调；不对就微调再写一次。
不要再用「按比例硬算」的公式，那个算出来会掉到 1x（我们踩过）。



## 五、操作步骤

```bash
# 0. BIOS 先打开 DVMT 64MB（见第二节），然后：
osascript -e 'do shell script "diskutil mount disk0s5" with administrator privileges'

# 1. 套用 framebuffer 参数（自动备份 + 回读校验）
python3 scripts/patch-gpu-props.py /Volumes/OCBOOT/EFI/OC/config.plist

# 2. 加入分辨率档位
sudo python3 scripts/make-override.py \
     --vendor 3502 --product 35842 --name P140ZKA-BZ1 \
     --add 1680x1120,1500x1000,1350x900 --apply

# 3. 重启（必须先重启，让 framebuffer 参数生效）

# 4. 切分辨率（二选一）
swiftc -O scripts/setmode.swift -o /tmp/setmode && /tmp/setmode 3360 2240
# 或在 系统设置 → 显示器 → 更多空间 / 显示全部分辨率 里直接点
```

切换时如果担心花屏，用 `scripts/guard-revert.sh 3360 2240 90` 起一个定时回退：
90 秒内没执行 `touch /tmp/mode-test-ok` 就自动退回去。

## 六、验证是否生效、是否持久

```bash
# 当前值
system_profiler SPDisplaysDataType | grep -E "Resolution|UI Looks"
# 期望: Resolution 3360 x 2240 / UI Looks like 1680 x 1120

# 系统是否记住（重启后自动恢复的依据）
plutil -p ~/Library/Preferences/ByHost/com.apple.windowserver.*.plist \
  | grep -E '"Height"|kCGDisplayPixelsHigh'
# 期望出现 Height = 1120 / kCGDisplayPixelsHigh = 2240
```

**这套方案不需要任何第三方 App（含 BetterDisplay）**。分辨率由系统 override 提供，
`CGDisplayCopyAllDisplayModes` 能枚举到，系统设置里能直接选。

**重启实测（2026-12-04 15:35）**：BetterDisplay 未运行、不在登录项、没有任何自定义 LaunchAgent，
开机后直接就是 `Resolution 3360 x 2240 / UI Looks like 1680 x 1120` —— 系统自己记住了该档。

命令行切换也可以用 `scripts/setmode.swift`（走 `CGBeginDisplayConfiguration` 事务 + `.permanently` 提交，
和系统设置面板内部同一条路径）：

```bash
swiftc -O scripts/setmode.swift -o ~/bin/setmode
~/bin/setmode --list        # 列出全部档位（含 HiDPI 变体）
~/bin/setmode --current     # 当前模式
~/bin/setmode 3360 2240     # 切到 1680x1120 HiDPI
```

> ⚠️ 早期版本这里有个 bug：`CGBeginDisplayConfiguration(nil)` 的返回值被当成了配置引用，
> 实际它返回的是 `CGError`，配置引用要通过 `&cfg` 取出。症状是「设置=0 但画面不动」。
> 正确写法是先 `var cfg: CGDisplayConfigRef?`，再 `CGBeginDisplayConfiguration(&cfg)`。

⚠️ 另一个容易误判的坑：**BetterDisplay 退出时会把分辨率还原成「原始模式」**。
所以「退出后恢复了」不能证明「依赖它」，要判断是否真依赖，看重启后（App 未自启）是否还在该档。

## 七、实测无效的方向（别再试，我们替你都试过了）

| 尝试 | 结果 |
|---|---|
| BIOS DVMT 调到 64MB（`0x107=02`）**单独做** | 无效。系统实际拿到 256MB 显存，2880×1920 照样花屏 |
| `framebuffer-stolenmem` 加到 64MB | 无效，且与 BIOS 保留区冲突 |
| `-igfxmpc`（像素时钟上限 450→675MHz） | 无效。能正常开机，花屏不变 |
| 删掉 lspcon / hdmi20 属性 | 无效，且有破坏 HDMI 输出的风险 |
| 把 `device-id` 改成 `0x3EA5` | 无效。平台 ID 是 0x3EA50009 时 device-id 仍是 0x3E9B |
| 改 `target-default-ppmm` 时用「按比例硬算」的公式 | 会掉到 1x。它是**单调**的，只能用实测表（4.2 节）逐格微调 |
| 「Gen9.5 管道缩放器 1.33× 极限」这个解释 | **错的**。1.556× 已实测可用 |

更详细的失败记录见 `docs/failed-attempts.md`，完整诊断时间线见 `docs/diagnosis-log.md`。

### 7.1 「高清忽然没了 / 分辨率自己跳」怎么查

如果开机正常、用一会儿画面忽然变糊，或分辨率自己换档，**先查有没有自动切模式的守护进程**：

```bash
launchctl list | grep -iE "display|hidpi|setmode"
ls -la ~/Library/LaunchAgents/ | grep -iE "display|hidpi"
tail -20 ~/Library/Application\ Support/DisplayFix/apply.log 2>/dev/null
```

本机就踩过这个坑：早期写的「保持 1440×960」看门狗每 **180 秒**跑一次，
里面的选模式逻辑把 `tpw` 写成了 `tw`，于是每次都切到 **1x 标清**，
还因为 `CGCompleteDisplayConfiguration` 返回 0 而打印「已切换 err=0」。

两个识别特征：

- 日志里出现 `px 1440`（底图只有逻辑宽度的 1 倍 = 标清）
- 会把 `ByHost` 记录写成 `kCGDisplayPixelsHigh = 960`，导致**重启后也不是高清**

判断「当前到底是不是高清」不要看「UI Looks like」，要看**底图是否 = 逻辑 × 2**：

```bash
system_profiler SPDisplaysDataType | grep -E "Resolution|UI Looks"
# 高清：Resolution 2880x1920 / UI Looks like 1440x960   ← 2880 = 1440×2 ✓
# 标清：Resolution 1440x960  / UI Looks like 1440x960   ← 相等 = 1x ✗
```

**结论**：不要用「定时轮询 + 强制设模式」维持分辨率。系统自己会从 `ByHost` 恢复，
轮询只会和用户抢控制权，而且一旦逻辑写错就会持续降级。我们已把三个这类守护
（`com.user.displayfix`、`com.user.hidpi-1440x960`、`com.user.hidpi-1344x896`）全部停用。

**关于「打开显示器设置面板会不会跳档」**：面板会按 `target-default-ppmm` 重算一次并回写
`ByHost`，但只要 `ppmm` 已经对齐你想要的档，算出来还是同一档。实测（2026-12-04）：
面板打开 6 秒再关闭，全程 `2880x1920 / 1440x960` 无变化，只读监视日志零新增。
如果打开面板就跳档，说明 `ppmm` 指向了别的档位，那才是需要修的地方。

## 八、文件说明

```
efi/DeviceProperties-gpu.plist   只含核显段，可直接对照自己的 config
efi/config.plist.sanitized       整份 OpenCore 配置（序列号/MLB/UUID 已替换为占位符）
efi/Kexts-清单.md                本机 31 个 kext 的版本与内核范围，照着去上游取
display/DisplayProductID-8c02    显示 override，含 3:2 各档
docs/bios.md                     BIOS 设置清单 + 打开 DVMT 64MB 的完整步骤与回滚
docs/wifi-handoff.md             Wi-Fi 接力 / 隔空投送（Intel 网卡方案）
docs/iphone-mirroring.md         iPhone 镜像为什么不可用（缺 T2 的判定）与替代方案
resource/MateBook14-UHD630-EFI-OC.zip   完整 EFI 包（OpenCore + Kexts + Drivers + ACPI + Tools）
resource/forbiddenitlwm-0.7.0.zip       AWDL 驱动 + BTLEAdvFixup（接力/隔空投送用）
resource/matebook14-hidpi-hackintosh.zip  WorkBuddy 技能包，装上后可让 AI 直接按本文档排障
scripts/patch-gpu-props.py       写入 framebuffer 参数
scripts/make-override.py         生成显示 override
scripts/setmode.swift            原生切分辨率（CG 配置事务）
scripts/guard-revert.sh          定时自动回退，防花屏卡死
scripts/apply-airdrop.sh         一键加 ForbiddenItlwm + BTLEAdvFixup（带备份与版本校验）
docs/                            诊断时间线、失败清单、override 格式说明
```

### 完整 EFI 包怎么用

`resource/MateBook14-UHD630-EFI-OC.zip` 解压得到 `EFI/` 目录，结构与 OC 标准一致：

```
EFI/Boot/BOOTx64.efi
EFI/OC/{config.plist,OpenCore.efi,ACPI,Kexts,Drivers,Tools,Resources}
```

**使用前必须做两件事**：

1. 替换 `EFI/OC/config.plist` 里 `PlatformInfo → Generic` 的
   `SystemSerialNumber` / `MLB` / `SystemUUID` / `ROM`（现在是 `PUT-YOUR-OWN-HERE`），
   否则 iCloud / iMessage 会异常。用 GenSMBIOS 或 OCAT 生成自己的三码。
2. 备份你现有的 EFI，并且保留一个能启动的 U 盘 EFI 作为兜底。

包内已经包含本次修复的 framebuffer 参数和显示 override 对应的分辨率档位。

## 九、Wi-Fi 接力 / 隔空投送（Intel 网卡，不用换博通卡）

这台机器是 **Intel AX201（8086:2034）**。网上通行的说法是「想用隔空投送/接力必须换博通拆机卡」——
**不用换**。本机实测 `awdl0` 已 UP，隔空投送、接力、通用剪贴板都通。

| 驱动 | 上网 | 隔空投送 | 接力 | 通用剪贴板 |
|---|---|---|---|---|
| `itlwm.kext` + HeliPort | ✅ | ❌ | ❌ | ❌ |
| `AirportItlwm.kext` | ✅ | ❌/半残 | ❌ | ❌ |
| **`ForbiddenItlwm.kext`** | ✅ | ✅ 双向 | ✅ 双向 | ✅ |

原理：隔空投送跑在 **AWDL** 上，原版 itlwm 没实现 AWDL，系统就不会建 `awdl0`。
ForbiddenItlwm 是 AirportItlwm 的分叉，在 Intel 固件里加第二个 MAC 上下文专门跑 AWDL，
和正常上网分时复用同一块射频；蓝牙侧再用 `BTLEAdvFixup` 打开 BLE 广播，iPhone 才能发现这台 Mac。

### 可用组合（本机验证）

| 组件 | 版本 |
|---|---|
| `Lilu` | 1.7.x |
| `IntelBluetoothFirmware` | 2.5.0 |
| `BlueToolFixup` | 2.7.1 |
| **`BTLEAdvFixup`** | **0.9.9** |
| **`ForbiddenItlwm`** | **0.7.0** |

加载顺序：`Lilu → IntelBluetoothFirmware → BlueToolFixup → BTLEAdvFixup → ForbiddenItlwm`

**必须禁用**：`IntelBTPatcher`（与 BTLEAdvFixup 钩同一函数，同开会崩）、
`AirportItlwm` / `itlwm`（抢同一块网卡）、OCLP 的 Modern Wireless 补丁（留着 Wi-Fi 起不来）。

**boot-args**：`-btleadv -ibtcompatbeta`
0.7.0 起 AWDL 默认开，不需要旧版那串 `-itlawdl*`；若 `awdl0` 不出现再按上游 `docs/BOOT-FLAGS.md` 补。
另外 `NVRAM → Delete` 里必须有 `boot-args`，否则旧参数残留会让人误判。

### 装 + 验证

```bash
sudo diskutil mount disk0s5
unzip resource/forbiddenitlwm-0.7.0-kexts.zip -d scripts/   # 得到 scripts/kexts/26、kexts/15
sudo ./scripts/apply-airdrop.sh --efi /Volumes/OCBOOT --macos 26 --dry-run   # 先干跑
sudo ./scripts/apply-airdrop.sh --efi /Volumes/OCBOOT --macos 26             # 正式写入
# 重启后
ifconfig awdl0                                                   # 期望 UP,RUNNING
system_profiler SPAirPortDataType | grep -iE "AirDrop|Auto Unlock"  # 期望 Supported
```

蓝牙里显示 `Chipset: THIRD_PARTY_DONGLE / Vendor 0x004C (Apple)` 是**正常的**（Intel 固件伪装成 Apple）。

系统侧还要：同一 Apple ID、Wi-Fi 与蓝牙都打开、**必须连着一个 Wi-Fi 网络**（只开不连会一直卡「等待」）、
系统设置 → 通用 → 隔空投送与接力 → 打开接力。

### 能用 / 不能用

| ✅ 可用 | ❌ 不可用 |
|---|---|
| 隔空投送（双向，约 20MB/s 量级） | 即时热点（连 iPhone 热点会超时） |
| 接力 Handoff（双向） | 连续互通相机 |
| 通用剪贴板 | [iPhone 镜像](docs/iphone-mirroring.md)（需 T2 / Apple 芯片，硬件门槛） |
| iMessage / Wi-Fi 推送 | 随航 Sidecar（Wi-Fi 下；USB 可以） |
|  | 互联网共享 / 当热点；WPA3-only 网络 |

**代价与红线**：AWDL 与上网共用射频，会掉一点速；这是内核级 beta 驱动，可能 panic 或让这份 EFI 起不来，
**一定用 U 盘 EFI 兜底测试**；**升级 macOS 前先去掉 `-btleadv` 启动一次**，否则增量更新可能失败；
kext 必须用对应系统版本的 build（Tahoe 26 与 Sequoia 15 各一套），混用必挂。

完整说明见 [`docs/wifi-handoff.md`](docs/wifi-handoff.md)。

## 十、注意

- **`config.plist.sanitized` 里的 SMBIOS 是占位符**，直接拿来用会掉 iCloud / iMessage。
  请自行用 GenSMBIOS 或 OCAT 生成一套属于你的三码，不要抄别人的。
- 改 EFI 前务必备份，并保留一个能启动的 U 盘 EFI 兜底。
- BIOS 里 DVMT 改过之后不要再动，64MB 已是本机上限。
- 本仓库只针对内屏 HiDPI 花屏，不涉及安全启动、USB 定制等其他课题。

## 十一、参考来源

- [WhateverGreen 文档（Intel HD 核显属性说明）](https://github.com/acidanthera/WhateverGreen/blob/master/Manual/FAQ.IntelHD.en.md)
- [yxtxz/MateBook14-Hackintosh](https://github.com/yxtxz/MateBook14-Hackintosh)（同面板可用 EFI 参数来源）
- [xzhih/one-key-hidpi](https://github.com/xzhih/one-key-hidpi)（显示 override 的格式参考）
- [retropineaple/ForbiddenItlwm](https://github.com/retropineaple/ForbiddenItlwm)（Intel 网卡 AWDL / 隔空投送）
- [OpenIntelWireless/itlwm](https://github.com/OpenIntelWireless/itlwm) 与 [IntelBluetoothFirmware](https://github.com/OpenIntelWireless/IntelBluetoothFirmware)
- 远景论坛 MateBook 14 相关帖子（1344×896 上限说法的出处）

## License

MIT
