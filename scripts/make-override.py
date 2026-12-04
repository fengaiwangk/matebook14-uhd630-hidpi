#!/usr/bin/env python3
"""生成/更新 macOS 显示 override（scale-resolutions），加入自定义 3:2 HiDPI 档位。

用法:
    # 先干跑看效果
    python3 make-override.py --vendor 3502 --product 35842 --add 1680x1120,1500x1000,1350x900

    # 确认后写入系统（需要 sudo）
    sudo python3 make-override.py --vendor 3502 --product 35842 \
         --add 1680x1120,1500x1000,1350x900 --apply

格式说明：scale-resolutions 是 12 字节大端三元组 (width, height, flags)。
一对 HiDPI 档写成 (逻辑宽, 逻辑高, 1) + (2x底图宽, 2x底图高, 9)。
"""
import argparse
import os
import plistlib
import struct
import subprocess

BASE = "/Library/Displays/Contents/Resources/Overrides"


def entry(w: int, h: int, flag: int) -> bytes:
    return struct.pack(">III", w, h, flag)


def decode(b: bytes):
    return struct.unpack(">III", b)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--vendor", type=int, required=True, help="十进制 DisplayVendorID，如 3502 (0xDAE)")
    ap.add_argument("--product", type=int, required=True, help="十进制 DisplayProductID，如 35842 (0x8C02)")
    ap.add_argument("--add", required=True, help="逗号分隔的逻辑分辨率，如 1680x1120,1500x1000")
    ap.add_argument("--name", default=None, help="DisplayProductName，可选")
    ap.add_argument("--apply", action="store_true", help="写入系统（需 sudo）")
    args = ap.parse_args()

    vdir = os.path.join(BASE, f"DisplayVendorID-{args.vendor:x}")
    path = os.path.join(vdir, f"DisplayProductID-{args.product:x}")

    if os.path.exists(path):
        d = plistlib.load(open(path, "rb"))
        print(f"读取已有文件: {path}")
    else:
        d = {
            "DisplayProductID": args.product,
            "DisplayVendorID": args.vendor,
            "DisplayProductName": args.name or "Display",
            "IOGFlags": 4,
            "scale-resolutions": [],
        }
        print(f"新建文件: {path}")

    if args.name:
        d["DisplayProductName"] = args.name

    have = {decode(b) for b in d["scale-resolutions"]}
    added = []
    for item in args.add.split(","):
        w, h = (int(x) for x in item.lower().split("x"))
        for e in ((w, h, 1), (w * 2, h * 2, 9)):
            if e not in have:
                d["scale-resolutions"].append(entry(*e))
                have.add(e)
                added.append(e)

    print("新增条目:", added or "无（已存在）")
    print("当前全部条目：")
    for w, h, f in sorted({decode(b) for b in d["scale-resolutions"]}):
        print(f"  {w}x{h} flag={f}")

    out = "/tmp/display-override-new.plist"
    plistlib.dump(d, open(out, "wb"))
    print(f"\n已生成 {out}")

    if args.apply:
        os.makedirs(vdir, exist_ok=True)
        if os.path.exists(path):
            bak = path + ".bak"
            subprocess.run(["cp", "-p", path, bak], check=True)
            print(f"已备份 -> {bak}")
        subprocess.run(["cp", out, path], check=True)
        subprocess.run(["chown", "root:wheel", path], check=True)
        subprocess.run(["chmod", "644", path], check=True)
        print("已写入系统。注销或重启后生效。")
    else:
        print("\n（干跑模式）确认无误后加 --apply 并用 sudo 运行")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
