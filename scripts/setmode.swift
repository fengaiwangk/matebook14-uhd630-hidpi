// 系统原生切换主屏分辨率（不依赖任何第三方 App）
// 编译: swiftc -O setmode.swift -o setmode
// 用法: ./setmode 3360 2240      # 参数是「底图像素」尺寸
//       ./setmode --list         # 列出所有可用档位
//       ./setmode --current      # 打印当前模式
//
// 走 CGBeginDisplayConfiguration 事务并 .permanently 提交，
// 与「系统设置 → 显示器」内部是同一条路径，WindowServer 会记住该模式。
import CoreGraphics
import Foundation

func dumpModes(_ list: [CGDisplayMode]) {
    var seen = Set<String>()
    for m in list {
        let key = "\(m.pixelWidth)x\(m.pixelHeight)@\(m.width)x\(m.height)"
        guard seen.insert(key).inserted else { continue }
        let kind = (m.width * 2 == m.pixelWidth) ? "HiDPI" : "1x"
        print(String(format: "  逻辑 %4dx%-4d 底图 %4dx%-4d  %.0fHz  %@",
                     m.width, m.height, m.pixelWidth, m.pixelHeight, m.refreshRate, kind))
    }
}

let args = CommandLine.arguments
let d = CGMainDisplayID()
// 不加这个选项，HiDPI 变体会被系统隐藏
let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary

guard let list = CGDisplayCopyAllDisplayModes(d, opts) as? [CGDisplayMode] else {
    print("枚举模式失败"); exit(1)
}

if args.count > 1 && args[1] == "--list" {
    dumpModes(list); exit(0)
}

if args.count > 1 && args[1] == "--current" {
    if let cur = CGDisplayCopyDisplayMode(d) {
        print("当前: 逻辑 \(cur.width)x\(cur.height) / 底图 \(cur.pixelWidth)x\(cur.pixelHeight)")
    }
    exit(0)
}

let wantW = Int(args.count > 1 ? args[1] : "3360") ?? 3360
let wantH = Int(args.count > 2 ? args[2] : "2240") ?? 2240

// 优先选真正 2 倍渲染的那条（避免误选同名 1x 模式）
var found: CGDisplayMode? = nil
for m in list where m.pixelWidth == wantW && m.pixelHeight == wantH {
    if m.width * 2 == m.pixelWidth { found = m; break }
    if found == nil { found = m }
}

guard let mode = found else {
    print("未找到底图 \(wantW)x\(wantH) 的模式。可用档位：")
    dumpModes(list)
    exit(2)
}

var cfg: CGDisplayConfigRef?
let beginErr = CGBeginDisplayConfiguration(&cfg)
guard beginErr == .success, let config = cfg else {
    print("无法开始显示配置: \(beginErr.rawValue)"); exit(3)
}
let e1 = CGConfigureDisplayWithDisplayMode(config, d, mode, nil)
let e2 = CGCompleteDisplayConfiguration(config, .permanently)
print("目标: 逻辑 \(mode.width)x\(mode.height) / 底图 \(mode.pixelWidth)x\(mode.pixelHeight)")
print("设置=\(e1.rawValue) 提交=\(e2.rawValue)（0 = 成功）")
exit(e1 == .success && e2 == .success ? 0 : 4)
