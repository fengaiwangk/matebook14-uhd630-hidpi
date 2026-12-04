#!/usr/bin/env python3
"""把已验证可用的 framebuffer 参数写入 OpenCore config.plist。

用法:
    python3 patch-gpu-props.py /Volumes/OCBOOT/EFI/OC/config.plist

只改 6 个核显键，不动 kext / SMBIOS / boot-args。
自动备份为 config.plist.bak-gpuprops-<HHMM>，写完回读校验。
"""
import plistlib
import shutil
import sys
import time

GPU = "PciRoot(0x0)/Pci(0x2,0x0)"

# 小端 32 位：0x03000000=48MB, 0x04000000=64MB, 0x80000000=2GB
TARGET = {
    "AAPL,ig-platform-id": bytes.fromhex("0900a53e"),   # 0x3EA50009
    "device-id": bytes.fromhex("9b3e0000"),            # 0x3E9B，保持 UHD630
    "framebuffer-stolenmem": bytes.fromhex("00000003"),  # 48MB
    "framebuffer-fbmem": bytes.fromhex("00000004"),      # 64MB
    "framebuffer-unifiedmem": bytes.fromhex("00000080"),  # 2GB
    "framebuffer-portcount": bytes.fromhex("02000000"),
}


def main(path: str) -> int:
    cfg = plistlib.load(open(path, "rb"))
    gpu = cfg["DeviceProperties"]["Add"].setdefault(GPU, {})

    print("改前：")
    for k in TARGET:
        v = gpu.get(k)
        print(f"  {k:28} {v.hex() if isinstance(v, bytes) else '-'}")

    bak = f"{path}.bak-gpuprops-{time.strftime('%H%M')}"
    shutil.copy2(path, bak)
    print(f"\n已备份 -> {bak}")

    gpu.update(TARGET)
    plistlib.dump(cfg, open(path, "wb"))

    chk = plistlib.load(open(path, "rb"))
    assert chk == cfg, "回读不一致，写入失败"
    g2 = chk["DeviceProperties"]["Add"][GPU]
    for k, v in TARGET.items():
        assert g2[k] == v, f"{k} 写入失败"
    print("校验通过。改后：")
    for k in TARGET:
        print(f"  {k:28} {g2[k].hex()}")
    print("\n重启后生效。若开机黑屏，用可启动 U 盘的 EFI 引导回滚：")
    print(f"  cp {bak} {path}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)
    sys.exit(main(sys.argv[1]))
