#!/system/bin/sh
# fps.sh [seconds]: SurfaceFlinger timestats over a wall-clock window.
# Uses /proc/uptime (toybox date +%s%N is not reliable in this guest).
# Look at displayOnTime, totalFrames, averageFPS, droppedFrames, missedFrames,
# and the per-layer averageFPS / present-to-present histogram.
S=${1:-10}
U0=$(cut -d" " -f1 /proc/uptime)
dumpsys SurfaceFlinger --timestats -enable -clear >/dev/null
sleep "$S"
dumpsys SurfaceFlinger --timestats -dump -maxlayers 8
dumpsys SurfaceFlinger --timestats -disable >/dev/null
U1=$(cut -d" " -f1 /proc/uptime)
echo "uptime_before $U0 uptime_after $U1"
