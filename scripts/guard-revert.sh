#!/bin/bash
# 切分辨率时带定时自动回退，防止切到花屏档后无法操作。
# 用法: ./guard-revert.sh <回退目标mode编号或底图尺寸> [等待秒数]
#   ./guard-revert.sh 6 90            # 90 秒后未见 /tmp/mode-test-ok 就切回 BetterDisplay 的 mode 6
#   ./guard-revert.sh 2880x1920 90    # 或用底图尺寸指定回退目标（需 setmode 已编译）
#
# 确认画面正常后执行: touch /tmp/mode-test-ok
set -u
B=/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay
TARGET="${1:-6}"
WAIT="${2:-90}"
LOG=/tmp/mode-test.log

rm -f /tmp/mode-test-ok
sleep "$WAIT"

if [ -f /tmp/mode-test-ok ]; then
  echo "$(date '+%H:%M:%S') KEEP (已确认)" >> "$LOG"
  exit 0
fi

if [[ "$TARGET" == *x* ]]; then
  W=${TARGET%x*}; H=${TARGET#*x}
  [ -x /tmp/setmode ] && /tmp/setmode "$W" "$H" >> "$LOG" 2>&1
else
  "$B" set -tagID=2 -displayModeNumber="$TARGET" >> "$LOG" 2>&1
fi
echo "$(date '+%H:%M:%S') AUTO-REVERT -> $TARGET" >> "$LOG"
