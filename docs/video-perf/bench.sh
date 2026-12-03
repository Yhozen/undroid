#!/system/bin/sh
# bench.sh [clip stems...]: decode-to-ByteBuffer fps for synthetic clips in CWD or /data/local/tmp/bench.
# Example: sh bench.sh a120 a720 a1080
# Needs Bench on CLASSPATH. A first run just after a codec restart sometimes prints frames=0; rerun.
DIR=${BENCH_DIR:-/data/local/tmp/bench}
DEX=${CLASSPATH:-$DIR/dex/classes.dex}
cd "$DIR" || exit 1
for c in ${@:-a480 a720 a1080 i1080 h720 h1080}; do
	CLASSPATH=$DEX app_process64 /system/bin Bench "$DIR/$c.mp4" 2>&1 \
		| grep -E "frames=|Exception" | sed "s/^/$c /"
done
