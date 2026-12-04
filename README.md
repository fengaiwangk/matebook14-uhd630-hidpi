# MateBook 14 黑苹果 HiDPI 花屏：从「只有 1344×896」到 1680×1120

> 华为 MateBook 14（KLVC-WXX9，i7-10510U / UHD 630 / 2160×1440 3:2 内屏）
> macOS 26.7.3 + OpenCore，WhateverGreen 1.7.1
> 结果：**1680×1120 HiDPI（底图 3360×2240）正常显示**，1440×960 同时恢复可用

---

## 一、症状

内屏在 HiDPI 下只要调到 **1440×960 及以上**（底图 2880×1920），满屏就是彩色竖条 / 雪花点 / 撕裂，
只能用 1344×896 及更低的档位。

网上（包括远景的同机型帖）流传的说法是「这块屏只能到 1344×896，再高睡眠唤醒会雪花」。
**这个说法是错的**——它是配置问题，不是屏幕极限。本文档把踩过的坑全部写出来，避免下一个人重复。

## 二、⚠️ 前置条件：BIOS 必须先打开 DVMT 64MB

**这一步不做，后面的参数全部白搭。**

进 BIOS 高级设置，把 **DVMT Pre-Allocated 设为 64MB**。
华为消费本默认隐藏该项，需要 `setup_var` 类工具写 UEFI 变量：

| 机型 | 变量 | 值 |
|---|---|---|
| MateBook 14（本机） | `0x107` | `02`（64MB） |

进系统后可以这样确认系统实际拿到的显存配额：

```bash
ioreg -l -w0 | grep -i "IOFBMemorySize"
```

64MB DVMT 下，本机 `AppleIntelFramebuffer` 报的配额是 **256MB**。

> **关键认知**：DVMT 64MB 是**前提**，不是**解决方案**。
> 只打开它、config 用老参数，2880×1920 照样花屏——我们就是这么被误导了半天的。
> 必须「BIOS 64MB」+「config 里 fbmem 64MB」同时成立。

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

**这套方案不需要 BetterDisplay 之类的 App 常驻**。分辨率由系统 override 提供，
`CGDisplayCopyAllDisplayModes` 能枚举到，系统设置里能直接选。

⚠️ 一个容易误判的坑：**BetterDisplay 退出时会把分辨率还原成「原始模式」**。
所以「退出后恢复了」不能证明「依赖它」，要判断是否真依赖，看重启后（App 未自启）是否还在该档。

## 七、实测无效的方向（别再试，我们替你都试过了）

| 尝试 | 结果 |
|---|---|
| BIOS DVMT 调到 64MB（`0x107=02`）**单独做** | 无效。系统实际拿到 256MB 显存，2880×1920 照样花屏 |
| `framebuffer-stolenmem` 加到 64MB | 无效，且与 BIOS 保留区冲突 |
| `-igfxmpc`（像素时钟上限 450→675MHz） | 无效。能正常开机，花屏不变 |
| 删掉 lspcon / hdmi20 属性 | 无效，且有破坏 HDMI 输出的风险 |
| 把 `device-id` 改成 `0x3EA5` | 无效。平台 ID 是 0x3EA50009 时 device-id 仍是 0x3E9B |
| 改 `target-default-ppmm` 想固定默认档 | **危险**：当场掉到 1x，HiDPI 直接丢失 |
| 「Gen9.5 管道缩放器 1.33× 极限」这个解释 | **错的**。1.556× 已实测可用 |

更详细的失败记录见 `docs/failed-attempts.md`，完整诊断时间线见 `docs/diagnosis-log.md`。

## 八、文件说明

```
efi/DeviceProperties-gpu.plist   只含核显段，可直接对照自己的 config
efi/config.plist.sanitized       整份 OpenCore 配置（序列号/MLB/UUID 已替换为占位符）
efi/Kexts-清单.md                本机 31 个 kext 的版本与内核范围，照着去上游取
display/DisplayProductID-8c02    显示 override，含 3:2 各档
resource/MateBook14-UHD630-EFI-OC.zip   完整 EFI 包（OpenCore + Kexts + Drivers + ACPI + Tools）
resource/matebook14-hidpi-hackintosh.zip  WorkBuddy 技能包，装上后可让 AI 直接按本文档排障
scripts/patch-gpu-props.py       写入 framebuffer 参数
scripts/make-override.py         生成显示 override
scripts/setmode.swift            原生切分辨率（CG 配置事务）
scripts/guard-revert.sh          定时自动回退，防花屏卡死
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

## 九、注意

- **`config.plist.sanitized` 里的 SMBIOS 是占位符**，直接拿来用会掉 iCloud / iMessage。
  请自行用 GenSMBIOS 或 OCAT 生成一套属于你的三码，不要抄别人的。
- 改 EFI 前务必备份，并保留一个能启动的 U 盘 EFI 兜底。
- BIOS 里 DVMT 改过之后不要再动，64MB 已是本机上限。
- 本仓库只针对内屏 HiDPI 花屏，不涉及安全启动、USB 定制等其他课题。

## 十、参考来源

- [WhateverGreen 文档（Intel HD 核显属性说明）](https://github.com/acidanthera/WhateverGreen/blob/master/Manual/FAQ.IntelHD.en.md)
- [yxtxz/MateBook14-Hackintosh](https://github.com/yxtxz/MateBook14-Hackintosh)（同面板可用 EFI 参数来源）
- [xzhih/one-key-hidpi](https://github.com/xzhih/one-key-hidpi)（显示 override 的格式参考）
- 远景论坛 MateBook 14 相关帖子（1344×896 上限说法的出处）

## License

MIT
