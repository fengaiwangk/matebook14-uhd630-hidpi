# macOS 显示 override 与 HiDPI 档位

## 位置

```
/Library/Displays/Contents/Resources/Overrides/
└── DisplayVendorID-<vendorHex>/
    └── DisplayProductID-<productHex>     # 一个无后缀的 plist
```

MateBook 14 这块面板：`DisplayVendorID-dae/DisplayProductID-8c02`
（= 厂商 3502，产品 35842，来自 ioreg 的十进制值）

## 查自己的 ID

```bash
ioreg -lw0 | grep -E '"DisplayVendorID"|"DisplayProductID"' | head -4
# 输出十进制，需转十六进制作为目录名/文件名：
printf '%x\n' 3502    # -> dae
printf '%x\n' 35842   # -> 8c02
```

## 文件结构

```xml
DisplayProductID      = 35842          (整数)
DisplayVendorID       = 3502           (整数)
DisplayProductName    = "P140ZKA-BZ1"  (字符串，显示用)
IOGFlags              = 4
target-default-ppmm   = 10.0699301     ← 不要改，改错会掉 1x
scale-resolutions     = [ <data 12字节>, ... ]
```

## scale-resolutions 编码

每条是 12 字节**大端**三元组 `(width, height, flags)`：

```
00000 5a0 000003c0 00000001
└─ w ─┘  └─ h ─┘  └ flags ┘
```

- `flag = 1`：声明一个**逻辑分辨率**（HiDPI 的"看起来像"那档）
- `flag = 9`：声明对应的 **2× 底图像素**档
- 一对 HiDPI 要同时写两条

例：1440×960 HiDPI
```
1440x960  flag=1    0x000005a0 0x000003c0 0x00000001
2880x1920 flag=9    0x00000b40 0x00000780 0x00000009
```

MateBook 14 上一组可用的 3:2 档：

| 逻辑 | 底图 | 相对 2160 | flag=9 条目 |
|---|---|---|---|
| 1350×900 | 2700×1800 | 1.250 | 0x00000a8c / 0x00000708 |
| 1440×960 | 2880×1920 | 1.333 | 0x00000b40 / 0x00000780 |
| 1500×1000 | 3000×2000 | 1.389 | 0x00000bb8 / 0x000007d0 |
| 1680×1120 | 3360×2240 | 1.556 | 0x00000d20 / 0x000008c0 |

（用 `scripts/make-override.py` 生成，不要手写十六进制）

## 生效与验证

- 写入后**注销或重启**才被 WindowServer 读取
- 不要用 `killall WindowServer` 之类的暴力手段
- 改完立刻观察：文件被重新读取时系统可能顺手改一次当前分辨率，属正常现象，重新选回即可

## 与「虚拟屏」的区别

这套方案**不是**虚拟屏/镜像：分辨率由系统原生提供，`CGDisplayCopyAllDisplayModes`
能枚举到，系统设置里能直接选，不需要 BetterDisplay 之类的 App 常驻。

注意：枚举 HiDPI 变体时必须带选项，否则会被当成重复模式隐藏：

```swift
CGDisplayCopyAllDisplayModes(display, [
    kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue
] as CFDictionary)
```

## 持久化

系统把最后选中的模式记录在：

```
~/Library/Preferences/ByHost/com.apple.windowserver.<UUID>.plist
```

关键字段：`Height`、`LimitsHeight`、`kCGDisplayPixelsHigh`、`kCGDisplayBytesPerRow`。
记录为该档后，重启会自动恢复，不需要任何辅助 App。
