#!/bin/bash
# ---------------------------------------------------------------------------
# apply-airdrop.sh -- 给已能启动的 OpenCore 加 ForbiddenItlwm(AWDL) + BTLEAdvFixup
#                     让 Intel 无线网卡(含 9560)拿到 隔空投送 / 接力 / 通用剪贴板
#
# 只用 macOS 自带的 /usr/libexec/PlistBuddy 和 grep, 不需要 python3、不需要联网.
#
# 用法:
#   sudo ./apply-airdrop.sh --efi /Volumes/EFI --macos 26
#   sudo ./apply-airdrop.sh --efi /Volumes/EFI --macos 26 --dry-run
#   sudo ./apply-airdrop.sh --efi /Volumes/EFI --macos 26 --check
# ---------------------------------------------------------------------------
set -u
PB=/usr/libexec/PlistBuddy
GUID="7C436110-AB2A-4BBB-A880-FE41995C9F82"
MACOS="26"
EFI=""
KEXTS=""
MODE="apply"
DIR=$(cd "$(dirname "$0")" && pwd)

while [ $# -gt 0 ]; do
  case "$1" in
    --efi) EFI="$2"; shift 2 ;;
    --kexts) KEXTS="$2"; shift 2 ;;
    --macos) MACOS="$2"; shift 2 ;;
    --check) MODE="check"; shift ;;
    --dry-run) MODE="dry"; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "未知参数: $1"; exit 2 ;;
  esac
done

[ -n "$EFI" ] || { echo "error: 需要 --efi /Volumes/EFI"; exit 2; }
CFG="$EFI/OC/config.plist"
[ -f "$CFG" ] || { echo "error: 找不到 $CFG"; exit 2; }
[ -x "$PB" ] || { echo "note: 未找到 $PB（本脚本需在 macOS 上运行）"; }

case "$MACOS" in
  15) TIER="Sequoia"; MINK="24.0.0"; MAXK="24.99.99"; EXTRA="" ;;
  26) TIER="Tahoe";   MINK="25.0.0"; MAXK="25.99.99"; EXTRA="-ibtcompatbeta" ;;
  *) echo "error: --macos 只支持 15 或 26"; exit 2 ;;
esac
[ -n "$KEXTS" ] || KEXTS="$DIR/kexts/$MACOS"

echo "config: $CFG"
echo "目标  : macOS $MACOS ($TIER) -> 内核 $MINK-$MAXK"

# ---- 工具函数 -------------------------------------------------------------
get() { "$PB" -c "Print $1" "$CFG" 2>/dev/null; }
say() { echo "  * $1"; }

count_add() {
  local i=0
  while get ":Kernel:Add:$i" >/dev/null 2>&1; do i=$((i+1)); done
  echo $i
}

# ---- 1) 先验 kext ---------------------------------------------------------
check_kexts() {
  local ok=1 name tier
  for name in BTLEAdvFixup.kext ForbiddenItlwm.kext; do
    if [ ! -d "$KEXTS/$name" ]; then
      echo "error: 找不到 $KEXTS/$name"; ok=0; continue
    fi
    tier=$("grep" -a -o -m1 "this kext is for macOS [A-Za-z]*" \
             "$KEXTS/$name/Contents/MacOS/${name%.kext}" 2>/dev/null | awk '{print $NF}')
    if [ -n "$tier" ] && [ "$tier" != "$TIER" ]; then
      echo "error: $name 是 macOS $tier 构建, 与 --macos $MACOS ($TIER) 不符"; ok=0
    fi
  done
  [ $ok -eq 1 ] || exit 1
}

# ---- 2) 冲突项检查 --------------------------------------------------------
conflicts() {
  local n i bp
  n=$(count_add)
  i=0
  while [ $i -lt $n ]; do
    bp=$(get ":Kernel:Add:$i:BundlePath")
    case "$bp" in
      AirportItlwm*.kext|itlwm.kext|IntelBTPatcher.kext) echo "$i:$bp" ;;
    esac
    i=$((i+1))
  done
}

# ---- 3) 检查模式 ----------------------------------------------------------
if [ "$MODE" = "check" ]; then
  bad=0
  for k in BTLEAdvFixup.kext ForbiddenItlwm.kext; do
    n=$(count_add); i=0; found=0
    while [ $i -lt $n ]; do
      if [ "$(get ":Kernel:Add:$i:BundlePath")" = "$k" ]; then
        found=1
        [ "$(get ":Kernel:Add:$i:Enabled")" = "true" ] || { echo "  - $k 未启用"; bad=1; }
        [ "$(get ":Kernel:Add:$i:MinKernel")" = "$MINK" ] || { echo "  - $k MinKernel 不是 $MINK"; bad=1; }
      fi
      i=$((i+1))
    done
    [ $found -eq 1 ] || { echo "  - 缺少 $k"; bad=1; }
  done
  c=$(conflicts); [ -z "$c" ] || { echo "  - 冲突驱动仍存在: $c"; bad=1; }
  ba=$(get ":NVRAM:Add:$GUID:boot-args")
  case " $ba " in *" -btleadv "*) ;; *) echo "  - boot-args 缺 -btleadv"; bad=1 ;; esac
  if [ -n "$EXTRA" ]; then
    case " $ba " in *" $EXTRA "*) ;; *) echo "  - boot-args 缺 $EXTRA"; bad=1 ;; esac
  fi
  if [ $bad -eq 0 ]; then echo "检查通过"; exit 0; else echo "检查未通过"; exit 1; fi
fi

# ---- 4) 正式打补丁 --------------------------------------------------------
check_kexts
[ -x "$PB" ] || { echo "error: 找不到 PlistBuddy，本脚本必须在 macOS 上运行"; exit 2; }
BAK="$CFG.bak-$(date +%Y%m%d-%H%M%S)"
cp -p "$CFG" "$BAK" || { echo "error: 备份失败"; exit 1; }
echo "备份: $BAK"

restore() { cp -p "$BAK" "$CFG"; echo "已回滚到备份"; exit 1; }

# 4.1 停用冲突驱动
for entry in $(conflicts); do
  idx=${entry%%:*}; bp=${entry#*:}
  "$PB" -c "Set :Kernel:Add:$idx:Enabled false" "$CFG" || restore
  say "停用冲突驱动: $bp"
done

# 4.2 追加两个条目（按依赖顺序，追加在末尾 = 在 Lilu/蓝牙之后）
add_entry() {
  local name="$1" exe="$2" cmt="$3"
  local n idx i found=-1
  n=$(count_add); i=0
  while [ $i -lt $n ]; do
    if [ "$(get ":Kernel:Add:$i:BundlePath")" = "$name" ]; then found=$i; break; fi
    i=$((i+1))
  done
  if [ $found -ge 0 ]; then
    idx=$found
    "$PB" -c "Set :Kernel:Add:$idx:Enabled true" "$CFG" || restore
    "$PB" -c "Set :Kernel:Add:$idx:MinKernel $MINK" "$CFG" || restore
    "$PB" -c "Set :Kernel:Add:$idx:MaxKernel $MAXK" "$CFG" || restore
    say "修正已有条目: $name (Min $MINK / Max $MAXK)"
    return
  fi
  idx=$(count_add)
  "$PB" -c "Add :Kernel:Add:$idx dict" "$CFG" || restore
  "$PB" -c "Add :Kernel:Add:$idx:Arch string x86_64" "$CFG" || restore
  "$PB" -c "Add :Kernel:Add:$idx:BundlePath string $name" "$CFG" || restore
  "$PB" -c "Add :Kernel:Add:$idx:Comment string $cmt" "$CFG" || restore
  "$PB" -c "Add :Kernel:Add:$idx:Enabled bool true" "$CFG" || restore
  "$PB" -c "Add :Kernel:Add:$idx:ExecutablePath string Contents/MacOS/${name%.kext}" "$CFG" || restore
  "$PB" -c "Add :Kernel:Add:$idx:MaxKernel string $MAXK" "$CFG" || restore
  "$PB" -c "Add :Kernel:Add:$idx:MinKernel string $MINK" "$CFG" || restore
  "$PB" -c "Add :Kernel:Add:$idx:PlistPath string Contents/Info.plist" "$CFG" || restore
  say "追加: $name (Min $MINK / Max $MAXK)"
}

add_entry "BTLEAdvFixup.kext"  "BTLEAdvFixup"  "BTLEAdvFixup 0.9.9 - bluetoothd LE advertising"
add_entry "ForbiddenItlwm.kext" "ForbiddenItlwm" "ForbiddenItlwm 0.7.0 - Intel Wi-Fi with AWDL"

# 4.3 boot-args
cur=$(get ":NVRAM:Add:$GUID:boot-args"); [ -n "$cur" ] || cur=""
want="-btleadv"; [ -n "$EXTRA" ] && want="$want $EXTRA"
new="$cur"
for w in $want; do
  case " $new " in *" $w "*) ;; *) new="$new $w" ;; esac
done
new=$(echo "$new" | sed 's/^ *//; s/ *$//')
if [ "$new" != "$cur" ]; then
  "$PB" -c "Set :NVRAM:Add:$GUID:boot-args \"$new\"" "$CFG" || restore
  say "boot-args: $new"
fi

# 4.4 NVRAM Delete 里必须有 boot-args
have_delete=0
if get ":NVRAM:Delete" >/dev/null 2>&1; then :; else
  "$PB" -c "Add :NVRAM:Delete dict" "$CFG" || restore
fi
if get ":NVRAM:Delete:$GUID" >/dev/null 2>&1; then
  n=$("$PB" -c "Print :NVRAM:Delete:$GUID" "$CFG" | wc -l)
  i=0
  while [ $i -lt "$n" ]; do
    [ "$(get ":NVRAM:Delete:$GUID:$i")" = "boot-args" ] && have_delete=1
    i=$((i+1))
  done
  [ $have_delete -eq 1 ] || { "$PB" -c "Add :NVRAM:Delete:$GUID:$n string boot-args" "$CFG" || restore; say "NVRAM Delete 补上 boot-args"; }
else
  "$PB" -c "Add :NVRAM:Delete:$GUID array" "$CFG" || restore
  "$PB" -c "Add :NVRAM:Delete:$GUID:0 string boot-args" "$CFG" || restore
  say "NVRAM Delete 补上 boot-args"
fi

# 4.5 语法校验
plutil -lint "$CFG" >/dev/null || { echo "error: plist 语法校验失败"; restore; }

if [ "$MODE" = "dry" ]; then
  echo "(dry-run: 已改但未拷 kext；正式运行会拷贝)"
fi

# 4.6 拷 kext
DST="$EFI/OC/Kexts"
mkdir -p "$DST"
for name in BTLEAdvFixup.kext ForbiddenItlwm.kext; do
  rm -rf "$DST/$name"
  cp -R "$KEXTS/$name" "$DST/$name" || restore
  chmod 755 "$DST/$name/Contents/MacOS/${name%.kext}" 2>/dev/null
  say "拷入: $name"
done

echo "完成。重启后验证:"
echo "  ifconfig -l | grep awdl0"
echo "  system_profiler SPAirPortDataType | grep -i airdrop"
echo "回退: cp -p \"$BAK\" \"$CFG\""
