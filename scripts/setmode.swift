// 系统原生切换主屏分辨率（不依赖第三方 App）
// 编译: swiftc -O setmode.swift -o setmode
// 用法: ./setmode 3360 2240     # 参数是「底图像素」尺寸
//
// 说明：走 CGBeginDisplayConfiguration 事务并 permanently 提交，
// 这是系统设置面板内部走的同一条路径，理论上会被 WindowServer 记住。
// 若执行后画面没变化（err=0 但分辨率未动），改用系统设置 → 显示器 手动选择。
import CoreGraphics
import Foundation

let args = CommandLine.arguments
let wantW = Int(args.count > 1 ? args[1] : "3360") ?? 3360
let wantH = Int(args.count > 2 ? args[2] : "2240") ?? 2240

let d = CGMainDisplayID()
// 不加这个选项，HiDPI 变体会被系统当成「重复低分辨率模式」隐藏掉
let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary

guard let list = CGDisplayCopyAllDisplayModes(d, opts) as? [CGDisplayMode] else {
    print("枚举模式失败"); exit(1)
}

var found: CGDisplayMode? = nil
for m in list where m.pixelWidth == wantW && m.pixelHeight == wantH {
    found = m
    break
}

guard let mode = found else {
    print("未找到底图 \(wantW)x\(wantH) 的模式。可用档位：")
    var seen = Set<String>()
    for m in list {
        let k = "\(m.pixelWidth)x\(m.pixelHeight)"
        if seen.insert(k).inserted {
            print("  逻辑 \(m.width)x\(m.height)  底图 \(k)")
        }
    }
    exit(2)
}

guard let cfg = CGBeginDisplayConfiguration(nil) else {
    print("无法开始显示配置"); exit(3)
}
let e1 = CGConfigureDisplayWithDisplayMode(cfg, d, mode, nil)
let e2 = CGCompleteDisplayConfiguration(cfg, .permanently)
print("逻辑 \(mode.width)x\(mode.height) / 底图 \(mode.pixelWidth)x\(mode.pixelHeight)")
print("配置=\(e1.rawValue) 提交=\(e2.rawValue)（0 为成功）")
