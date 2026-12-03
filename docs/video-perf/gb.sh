#!/system/bin/sh
# gb.sh [usage]: YV12 gralloc lock round-trip at 160x120, 1280x720, 1920x1080.
# Needs GbBench on CLASSPATH (see docs/video-perf/README.md). Default usage 0x3 (CPU_READ_OFTEN).
for s in "160 120" "1280 720" "1920 1080"; do
	CLASSPATH=${CLASSPATH:-/data/local/tmp/gbbench.dex} app_process64 /system/bin GbBench $s 15 ${1:-0x3} 2>&1 \
		| grep -E "per-frame|Exception|Error" | head -3
done
