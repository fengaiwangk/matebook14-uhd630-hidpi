# MateBook 14 黑苹果 HiDPI 花屏：从「只有 1344×896」到 1680×1120

> 华为 MateBook 14（KLVC-WXX9，i7-10510U / UHD 630 / 2160×1440 3:2 内屏）
> macOS 26.7.3 + OpenCore，WhateverGreen 1.7.1
> 结果：**1680×1120 HiDPI（底图 3360×2240）正常显示**，1440×960 同时恢复可用

---

## 一、症状

内屏在 HiDPI 下只要调到 **1440×960 及以上**（底图 2880×1920），满屏就是彩色竖条 / 雪花点 / 撕裂，
只能用 1344×896 及更低的档位。

社区里的说法是「这块屏只能到 1344×896，再高睡眠唤醒会雪花」。本仓库证明，**这是配置问题，不是屏幕极限**。

## 二、结论：真正起作用的是 framebuffer 参数组合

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

正确是 **stolen 48M + fbmem 64M**，且 `device-id` 保持 `0x3E9B`。

## 三、分辨率档位（系统级，非虚拟屏）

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

## 四、操作步骤

```bash
# 0. 挂载 EFI（内置盘 EFI 在本机是 disk0s5，请按实际调整）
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

## 五、验证是否真的生效、是否持久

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

## 六、实测无效的方向（别再试）

| 尝试 | 结果 |
|---|---|
| BIOS DVMT 调到 64MB（`0x107=02`） | 无效。系统实际拿到 256MB 显存，2880×1920 照样花屏 |
| `framebuffer-stolenmem` 加到 64MB | 无效，且与 BIOS 保留区冲突 |
| `-igfxmpc`（像素时钟上限 450→675MHz） | 无效。能正常开机，花屏不变 |
| 删掉 lspcon / hdmi20 属性 | 无效，且有破坏 HDMI 输出的风险 |
| 把 `device-id` 改成 `0x3EA5` | 无效。平台 ID 是 0x3EA50009 时 device-id 仍是 0x3E9B |
| 改 `target-default-ppmm` 想固定默认档 | **危险**：当场掉到 1x，HiDPI 直接丢失 |
| 「Gen9.5 管道缩放器 1.33× 极限」这个解释 | **错的**。1.556× 已实测可用 |

更详细的失败记录见 `docs/failed-attempts.md`，完整诊断时间线见 `docs/diagnosis-log.md`。

## 七、文件说明

```
efi/DeviceProperties-gpu.plist   只含核显段，可直接对照自己的 config
efi/config.plist.sanitized       整份 OpenCore 配置（序列号/MLB/UUID 已替换为占位符）
display/DisplayProductID-8c02    显示 override，含 3:2 各档
scripts/patch-gpu-props.py       写入 framebuffer 参数
scripts/make-override.py         生成显示 override
scripts/setmode.swift            原生切分辨率（CG 配置事务）
scripts/guard-revert.sh          定时自动回退，防花屏卡死
docs/                            诊断时间线、失败清单、override 格式说明
```

## 八、注意

- **`config.plist.sanitized` 里的 SMBIOS 是占位符**，直接拿来用会掉 iCloud / iMessage。
  请自行用 GenSMBIOS 或 OCAT 生成一套属于你的三码，不要抄别人的。
- 改 EFI 前务必备份，并保留一个能启动的 U 盘 EFI 兜底。
- BIOS 里 DVMT 改过之后不要再动。
- 本仓库只针对内屏 HiDPI 花屏，不涉及安全启动、USB 定制等其他课题。

## 九、参考来源

- [WhateverGreen 文档（Intel HD 核显属性说明）](https://github.com/acidanthera/WhateverGreen/blob/master/Manual/FAQ.IntelHD.en.md)
- [yxtxz/MateBook14-Hackintosh](https://github.com/yxtxz/MateBook14-Hackintosh)（同面板可用 EFI 参数来源）
- [xzhih/one-key-hidpi](https://github.com/xzhih/one-key-hidpi)（显示 override 的格式参考）
- 远景论坛 MateBook 14 相关帖子（1344×896 上限说法的出处）

## License

MIT
