# 失败尝试清单（全部实测，不要重复）

## 1. 提高 BIOS DVMT

- 操作：BIOS 隐藏项 `0x107` 改为 `02`（64MB），config 里删掉 `framebuffer-stolenmem`
- 结果：启动后 `IOFBMemorySize = 256MB`，2880×1920 仍花屏
- 教训：容量不是瓶颈。已顶格不要再动，写回 stolenmem 会和 BIOS 保留区打架

## 2. 加大 `framebuffer-stolenmem` 到 64MB

- 结果：无效，而且与 BIOS 保留区冲突风险
- 注意：`framebuffer-stolenmem` 和 `framebuffer-fbmem` 的值是**小端 32 位**：
  `00000003` = 0x03000000 = 48MB，`00000004` = 64MB。极容易把两者填反

## 3. `-igfxmpc`（enable-max-pixel-clock-override）

- 操作：boot-args 末尾加 `-igfxmpc`，把像素时钟上限从 450MHz 抬到 675MHz
- 结果：正常开机，1440×960 仍花屏
- 教训：不是时钟问题。该参数可保留（对外接 4K 有用）但解决不了内屏缩放

## 4. 删掉 lspcon / hdmi20 属性

- 结果：未采用。远景案例里这套是给「DVMT 64M + 4K 内屏」用的，但本机实测方向已指向
  framebuffer 参数，且删掉会破坏 HDMI 输出

## 5. `device-id` 改成 0x3EA5

- 结果：失败。`AAPL,ig-platform-id` 用 0x3EA50009 时，`device-id` 应保持 **0x3E9B**
- 教训：「平台 ID 换了，device-id 也要跟着换」是错的

## 6. 修改 `target-default-ppmm` 固定默认分辨率

- 操作：`/Library/Displays/.../DisplayProductID-8c02` 里把 `target-default-ppmm`
  从 `10.0699301` 改成 `8.991009`（按 1500×ppmm 常数线性推算 1680 宽）
- 结果：**当场掉到 1440×960 的 1x 档，HiDPI 直接丢失**
- 教训：ppmm 不是线性关系，绝对不要碰。要固定默认档请用系统设置面板选择一次即可

## 7. 「Intel Gen9.5 管道缩放器最大降采样 1.33×」这个理论

- 曾有三次实测数据都指向它（1.244 正常 / 1.333 花屏）
- 被 1680×1120（底图 3360 = **1.556×**）正常显示直接推翻
- 教训：相关性和因果性。参数组合对了以后，之前的「硬极限」全部消失

## 8. 一个容易误判的坑：BetterDisplay 退出会还原分辨率

- 现象：App 在运行时切到 3360×2240 正常；`quit` 之后分辨率掉回 1x
- 误判风险：以为「依赖 BetterDisplay」，或以为「系统没记住」
- 正确判据：看 windowserver 偏好里的 `kCGDisplayPixelsHigh`，
  并以「App 未自启的情况下重启」为最终验证
