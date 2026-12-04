# 诊断时间线（2026-12-04 实测记录）

机型：华为 MateBook 14（KLVC-WXX9），i7-10510U / Intel UHD 630 / 2160×1440 3:2 内屏
（面板 P140ZKA-BZ1，VendorID 0xDAE / ProductID 0x8C02）
系统：macOS 26.7.3 黑苹果，OpenCore，WhateverGreen 1.7.1 / Lilu 1.7.2，SIP 全关
症状：HiDPI 调到 1440×960（底图 2880×1920）满屏彩条，1344×896 正常

## 关键数据

| 项目 | 数值 |
|---|---|
| 面板原生 | 2160×1440 @ 206.02 MHz，htotal 2320 / vtotal 1480 |
| 1344×896 HiDPI | 底图 2688×1792，相对面板 **1.244×**，正常 |
| 1440×960 HiDPI | 底图 2880×1920，相对面板 **1.333×**，花屏 |
| 1680×1120 HiDPI | 底图 3360×2240，相对面板 **1.556×**，**修复后正常** |

## 时间线

| 时间 | 动作 | 结果 |
|---|---|---|
| 上午 | BIOS DVMT 改 64MB（0x107=02）+ config 去掉 stolenmem | 2880×1920 仍花屏 |
| 13:54 | 试 platform 0x3EA50009 + stolen 64M + fbmem 48M + device-id 0x3EA5 | 失败（参数填反 + device-id 错误） |
| 14:23 | boot-args 加 `-igfxmpc` | 能开机，花屏不变 → 否证像素时钟假设 |
| 14:29 | 解析 EDID 得上面板原生 2160×1440@206MHz | 出现「1.333 极限」推测（后被推翻） |
| 14:33 | 复刻 yxtxz/MateBook14-Hackintosh 的核显参数（stolen 48M + fbmem 64M + 0x3EA50009，device-id 保持 0x3E9B） | 待验证 |
| 14:41 | 重启 | — |
| 14:44 | 切 1440×960 HiDPI | **正常** ← 首次突破 |
| 14:45 | 切 1680×1120 HiDPI（底图 3360×2240） | **正常**，1.556× 可用 |
| 14:50 | 退出 BetterDisplay 后检查 | 分辨率保持（但后来复测会掉，见下） |
| 14:51 | 改 `target-default-ppmm` 想固定默认档 | 当场掉到 1440×960 **1x**，HiDPI 丢失，已回滚 |

## 结论

0. **前置条件：BIOS 的 DVMT 必须打开到 64MB（本机 `0x107` = `02`）**。
   它是前提不是解药——单独打开时花屏照旧，但少了它，config 里的 fbmem 64MB 也配不成。
   给同款机器做配置时，这一条最容易被漏掉。
1. 花屏与显存容量无关：BIOS 64MB DVMT + 系统实际 256MB 显存下仍花屏。
2. 花屏与像素时钟无关：`-igfxmpc` 无效。
3. **花屏由 framebuffer 参数组合决定**：`stolenmem 48M + fbmem 64M + platform 0x3EA50009 + device-id 0x3E9B` 时，
   连 1.556× 的档都能正常显示。
4. 「Intel Gen9.5 管道缩放器 1.33× 极限」的解释被 1.556× 直接推翻，不要再引用。

## 遗留观察

BetterDisplay 退出时会把显示模式还原成「原始模式」，因此：
- 判断「是否真的不依赖工具」必须看**重启后（App 未自启）**是否恢复该档
- 系统偏好 `~/Library/Preferences/ByHost/com.apple.windowserver.*.plist` 里
  `Height / LimitsHeight / kCGDisplayPixelsHigh` 是判断系统是否记住该档的依据
