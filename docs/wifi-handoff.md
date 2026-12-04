# Wi-Fi 接力 / 隔空投送（Intel 网卡，不需要换博通卡）

> 本机实测：**Intel AX201（8086:2034）+ ForbiddenItlwm 0.7.0 + BTLEAdvFixup 0.9.9**
> macOS 26.7.3，`awdl0` 已 UP，AirDrop / 接力 / 通用剪贴板可用。

---

## 一、先说清一件事：普通 itlwm 永远没有接力

| 驱动 | 能上网 | AirDrop | 接力 Handoff | 通用剪贴板 |
|---|---|---|---|---|
| `itlwm.kext` + HeliPort | ✅ | ❌ | ❌ | ❌ |
| `AirportItlwm.kext` | ✅ | ❌/半残 | ❌ | ❌ |
| **`ForbiddenItlwm.kext`** | ✅ | ✅ 双向 | ✅ 双向 | ✅ |

原因：AirDrop / 接力跑在 **AWDL**（Apple Wireless Direct Link）上，是 Wi-Fi 的点对点链路。
原版 itlwm / AirportItlwm 没有实现 AWDL，系统就不会建 `awdl0` 接口，隔空投送面板永远是空的。

`ForbiddenItlwm` 是 AirportItlwm 的分叉，在 Intel 固件里开了第二个 MAC 上下文专门跑 AWDL，
和正常上网的 station 上下文分时复用同一块射频。上层全部交回苹果原生 Wi-Fi 栈。

蓝牙侧还要一个 **BTLEAdvFixup**：让 `bluetoothd` 在 Intel 控制器上开启 BLE 广播。
不做这一步，Mac 根本不会被 iPhone 发现——单向都传不了。

## 二、本机可用组合（照抄）

| 组件 | 版本 | 作用 |
|---|---|---|
| `Lilu.kext` | 1.7.x | 所有补丁的加载器 |
| `IntelBluetoothFirmware.kext` | 2.5.0 | 给 Intel 蓝牙加载固件 |
| `BlueToolFixup.kext` | 2.7.1 | 修 macOS 12+ 蓝牙协议栈 |
| **`BTLEAdvFixup.kext`** | **0.9.9** | **开 BLE 广播，让机器能被发现** |
| **`ForbiddenItlwm.kext`** | **0.7.0** | **AWDL，接力/隔空投送的链路** |

**加载顺序必须是**：

```
Lilu → IntelBluetoothFirmware → BlueToolFixup → BTLEAdvFixup → ForbiddenItlwm
```

（BTLEAdvFixup 钩的是 bluetoothd，必须排在蓝牙 kext 之后）

### 必须禁用 / 删除的东西

| 项 | 原因 |
|---|---|
| `IntelBTPatcher.kext` | 和 BTLEAdvFixup 钩**同一个函数**，两个一起加载 Lilu 会崩 |
| `AirportItlwm.kext` / `itlwm.kext` | 与 ForbiddenItlwm 抢同一块网卡，必须只剩一个 |
| OCLP 的 Modern Wireless 根补丁 | 打了它 Wi-Fi 直接起不来，要先撤销，并删掉 config 里针对 `IOSkywalkFamily` 的 Block 与注入 |
| `IO80211FamilyLegacy.kext` 注入 | 同上，OCLP 路线的残留，走 ForbiddenItlwm 就要清掉 |

### boot-args

```
-btleadv -ibtcompatbeta
```

- `-btleadv`：开蓝牙 LE 广播（**必需**，没有它 iPhone 看不到这台 Mac）
- `-ibtcompatbeta`：Tahoe（macOS 26）上的 Intel 蓝牙兼容开关

> 0.7.0 起 AWDL 默认开启，**不再需要**旧版那一长串 `-itlawdliface -itlawdlcoexmulti …`。
> 如果 `awdl0` 没出现，再按上游 `docs/BOOT-FLAGS.md` 补那一串（约 17 个参数）。
> 版本不同参数不同，**以你下载的那个 release 的文档为准**。

**还有一个容易漏的**：`NVRAM → Delete → 7C436110-…` 里必须有 `boot-args`，
否则 NVRAM 里的旧参数不会被清，改了半天以为没生效。

## 三、装法（三步）

本仓库 `scripts/apply-airdrop.sh` 是干这个的脚本，会自动备份、自动校验 kext 与 macOS 版本是否匹配：

```bash
# 0. 先把 kext 解压到脚本旁边（Release 里的 forbiddenitlwm-0.7.0-kexts.zip）
unzip resource/forbiddenitlwm-0.7.0-kexts.zip -d scripts/    # 得到 scripts/kexts/26、scripts/kexts/15

# 1. 挂载 EFI
sudo diskutil mount disk0s5          # 卷标 OCBOOT

# 2. 先干跑，看它要改什么
sudo ./scripts/apply-airdrop.sh --efi /Volumes/OCBOOT --macos 26 --dry-run

# 3. 正式写入（会自动留 config.plist.bak-时间戳）
sudo ./scripts/apply-airdrop.sh --efi /Volumes/OCBOOT --macos 26

# 4. 重启
```

`--macos 26` 对应 Tahoe，`15` 对应 Sequoia。**kext 必须用对应系统版本的 build，
装错了驱动直接不启动**（脚本会读 kext 里的字符串拦截错配）。

## 四、验证（三层，从下往上）

```bash
# 1) 驱动是否加载
kmutil showloaded | grep -iE "forbiddenitlwm|BTLEAdvFixup"
# 期望看到 org.forbiddenitlwm.ForbiddenItlwm 与 org.forbiddenitlwm.BTLEAdvFixup

# 2) AWDL 链路是否建立（最关键）
ifconfig awdl0
# 期望: flags=8843<UP,BROADCAST,RUNNING,SIMPLEX,MULTICAST>
# 没有 awdl0 = 接力/AirDrop 一定不通

# 3) 系统是否认到能力
system_profiler SPAirPortDataType | grep -iE "AirDrop|Auto Unlock"
# 期望: AirDrop: Supported / Auto Unlock: Supported
```

蓝牙那边看到这个**是正常的，不是出错**：

```
Chipset: THIRD_PARTY_DONGLE
Vendor ID: 0x004C (Apple)
```

Intel 蓝牙加载固件后会伪装成 Apple 厂商 ID，`THIRD_PARTY_DONGLE` 只是外壳描述。

## 五、系统侧还要满足

1. **同一个 Apple ID**，iCloud 已登录（接力是靠 iCloud 账号配对设备的）
2. **Wi-Fi 和蓝牙都打开**（两个都要，缺一不可）
3. **必须连着一个 Wi-Fi 网络** —— 只开 Wi-Fi 不连网，隔空投送会一直卡在「等待」
4. 系统设置 → 通用 → **隔空投送与接力** → 打开「允许在这台 Mac 和 iCloud 设备之间使用接力」
5. 隔空投送可见性设为「仅联系人」或「所有人」

## 六、能用什么、不能用什么

| 功能 | 状态 |
|---|---|
| 隔空投送（双向） | ✅ 可用，实测 Mac→iPhone 约 20MB/s 量级 |
| **接力 Handoff（双向）** | ✅ 可用 |
| 通用剪贴板 | ✅ 可用 |
| iMessage / Wi-Fi 推送 | ✅ 可用 |
| 即时热点 Instant Hotspot | ❌ 不支持，连 iPhone 热点会超时（只能当普通网络输密码） |
| 连续互通相机 Continuity Camera | ❌ 未实现 |
| iPhone 镜像 | ❌ 需要 T2 / Apple 芯片，基本无望 |
| 随航 Sidecar（Wi-Fi） | ❌ 驱动不支持所需流量注册；插 USB 可以 |
| 互联网共享 / 当热点 | ❌ 网卡当不了 AP；走蓝牙或 USB 共享可以 |
| WPA3-only 网络 | ❌ 连不上 |

## 七、代价与注意事项

- **速度**：AWDL 监听跑着时，正常 Wi-Fi 会掉一点速（共用同一块射频）。传大文件时延迟会升高。
- **信道**：iPhone 不在 Wi-Fi 上、或处在 149 信道时最快；挤在别的繁忙 5GHz 信道上会掉到 6MB/s 量级。
- **升级 macOS 前**：先去掉 `-btleadv` 启动一次，再更新。否则增量更新可能中途失败。
- **风险**：这是跑在内核里的 beta 驱动，可能内核崩溃、Wi-Fi/蓝牙失效、甚至这份 EFI 起不来。
  **一定用 U 盘 EFI 兜底测试，不要拿唯一能启动的那份直接上。**
- **版本必须对齐**：Tahoe 26.7.1 / 26.7.2 / 26.7.3、Sequoia 15.8.x 各有独立 build，混用必挂。

## 八、回滚

```bash
# 脚本自动留的备份
ls /Volumes/OCBOOT/EFI/OC/config.plist.bak-*
cp /Volumes/OCBOOT/EFI/OC/config.plist.bak-<时间戳> /Volumes/OCBOOT/EFI/OC/config.plist
```

再把 `Kexts/` 下的 `ForbiddenItlwm.kext`、`BTLEAdvFixup.kext` 挪走，恢复
`AirportItlwm.kext`（或 `itlwm.kext` + HeliPort），重启即可回到「只能上网」的状态。

## 九、上游与致谢

- [ForbiddenItlwm](https://github.com/retropineaple/ForbiddenItlwm)（GPL-2.0，AWDL/AirDrop for Intel Wi-Fi）
- [OpenIntelWireless/itlwm](https://github.com/OpenIntelWireless/itlwm)（Intel Wi-Fi 驱动基础）
- [OpenIntelWireless/IntelBluetoothFirmware](https://github.com/OpenIntelWireless/IntelBluetoothFirmware)
- [acidanthera/BrcmPatchRAM](https://github.com/acidanthera/BrcmPatchRAM)（`BlueToolFixup` 出处）
- 远景搬运帖：`[网卡] 搬运/翻译】Intel 网卡终于能原生隔空投送了`
