# iPhone 镜像（iPhone Mirroring）为什么在黑苹果上不可用

## 一句话结论

**缺 T2 安全芯片，属硬件门槛，任何 config / kext / SMBIOS 改动都无法解决。**
不要为此换博通网卡、不要越狱 iPhone、不要重装系统 —— 都是无效投入。

## 30 秒判定

```bash
system_profiler SPiBridgeDataType
```

- 输出为空 → **没有 T2**，iPhone 镜像确定不可用
- 有输出（显示 "Apple T2 Security Chip"）→ 才有讨论余地

本机（MateBook 14 / i7-10510U / UHD 630 / macOS 26.7.3）输出为空。
`kmutil showloaded | grep AppleSEPManager` 能看到 `AppleSEPManager` 已加载，
但那只是**软件栈**，没有对应的 SEP 硬件，属于「有驱动无硬件」。

## 官方要求

Apple 支持文档与 MacRumors 均明确：Mac 必须满足二者之一

| 条件 | 说明 |
|---|---|
| Apple silicon（M1 及以后） | 黑苹果不可能 |
| **Apple T2 Security Chip** | Intel Mac 的 2018–2020 机型（MacBookPro16,x / Macmini8,1 等） |

外加：macOS 15 Sequoia 及以上、iPhone iOS 18 及以上、同一 Apple ID（开启双重认证）、
蓝牙与 Wi-Fi 都开、两台设备在同一网络、iPhone 处于**锁屏**状态、非欧盟地区。

## 为什么「伪装成 MacBookPro16,4」只能骗过第一关

本机 SMBIOS 已伪装成 `MacBookPro16,4`（真机带 T2），于是：

| 阶段 | 表现 | 是否能过 |
|---|---|---|
| App 启动 / 显示「欢迎使用 iPhone 镜像」 | 正常 | ✅ 骗过了机型检查 |
| BLE 发现附近的 iPhone | 正常，`iPhone 12` RSSI -39 可见 | ✅ 蓝牙 + BTLEAdvFixup 工作 |
| AirDrop / 接力 / 通用剪贴板 | 正常，`awdl0` UP,RUNNING | ✅ ForbiddenItlwm 工作 |
| **点「继续」建立加密会话** | 卡住 / 报「无法连接到 iPhone」 | ❌ **需要真 SEP 硬件** |

iPhone 镜像的屏幕流与输入事件走的是**端到端加密通道**，密钥协商由 T2 的 SEP（Secure Enclave
Processor）完成。SMBIOS 只是"告诉系统我是谁"，SEP 是"真的要做密码学运算"——
没有这颗芯片，握手必然失败，且**不会给出明确的"缺少硬件"报错**，只会表现为超时或泛化的连接失败。

## 现场证据（本机实测，2026-12-04）

```
system_profiler SPiBridgeDataType          → 空
sysctl -n hw.model                         → MacBookPro16,4（伪装值）
kmutil showloaded | grep SEP               → AppleSEPManager 1.0.1（无配套硬件）
defaults read com.apple.iPhoneMirroring    → 不存在（从未完成过配置，无配对记录）
system_profiler SPBluetoothDataType        → State On；iPhone 12 已发现 RSSI -39
ifconfig awdl0                             → UP,RUNNING
```

结论：除了硬件，其余前置条件全部满足。这就是判据 —— **当"其他都对、只有它不行"时，先查 T2。**

## 替代方案（按"你要什么"选）

| 需求 | 方案 | 依赖 | 能否操作 iPhone |
|---|---|---|---|
| 看屏幕 / 录屏 / 演示 | **QuickTime Player + USB 线** | 系统自带，零安装 | ❌ 只能看 |
| 无线看屏幕 | UxPlay / AirServer / LetsView | 第三方 | ❌ 只能看 |
| 在 Mac 上点 iPhone 的 App | **无原生方案** | — | 需越狱类工具，不建议 |

### QuickTime USB 方案（推荐，最稳）

1. iPhone 用**数据线**直连 Mac（不是充电线）
2. iPhone 弹「要信任此电脑吗？」→ 点**信任**并输入锁屏密码
3. 打开 QuickTime Player → 菜单栏 **文件 → 新建电影录制**
4. 点录制按钮旁的**下拉箭头** → 摄像头选 `iPhone`，麦克风按需选
5. iPhone 屏幕实时出现在窗口里，可直接录制

走的是 USB + AVFoundation，**不经过 SEP**，所以在黑苹果上可用。
限制：只能看和录，不能在 Mac 上点按手机；手机端会有录屏指示。

### 关于 AirPlay 接收器（隔空播放到这台 Mac）

系统设置 → 通用 → 隔空投送与接力 → 「隔空播放接收器」。
`com.apple.AirPlayXPCHelper` 在跑、`awdl0` 也 UP，看起来满足条件，但 **Intel 网卡（itlwm 系）
上该功能实际不工作** —— 它依赖博通 AirPort 驱动的硬件路径。
可以点开试一次，失败属预期，别在这上面耗时间。

## 不要做的事

| 尝试 | 结果 |
|---|---|
| 换博通 BCM94360 拆机卡 | 对 iPhone 镜像**无效**，仍需 T2；只对隔空投送/接力有意义（本机已用 ForbiddenItlwm 解决） |
| 换更多 SMBIOS 机型（MacBookPro16,1/16,4、Macmini8,1） | 都是伪装，拦不住 SEP 缺失 |
| 重装 macOS / 换 OCLP 版本 | 与系统版本无关，是硬件 |
| 越狱 iPhone + Mirra 类工具 | 可行但代价大，且需保持越狱环境 |
| 装第三方"iPhone 镜像"App | 大部分只是 AirPlay 接收器，与上面同理 |

## 一句话给同款机型用户

**iPhone 镜像 = Apple Silicon 或 T2 专属功能，Intel 黑苹果一律没有。**
要传文件用隔空投送，要看屏幕用 QuickTime + USB，要操作手机请直接拿手机。
