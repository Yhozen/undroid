#!/bin/sh
# Build the short synthetic clips used for the numbers in the handoff (about 1.6 s, 30 fps, yuv420p).
# Needs ffmpeg with libx264 and libx265.
set -e
out=${1:-.}
mkdir -p "$out"
enc() { # name size codec extra...
	name=$1; size=$2; codec=$3; shift 3
	ffmpeg -loglevel error -y -f lavfi -i "testsrc2=size=$size:rate=30" -t 1.6 \
		-c:v "$codec" -preset fast -pix_fmt yuv420p "$@" "$out/$name.mp4"
}
enc a120 160x120 libx264 -profile:v high -b:v 200k
enc a480 854x480 libx264 -profile:v high -b:v 1500k
enc a720 1280x720 libx264 -profile:v high -b:v 3M
enc a1080 1920x1080 libx264 -profile:v high -b:v 5M
enc h720 1280x720 libx265 -b:v 2M -x265-params log-level=error -tag:v hvc1
enc h1080 1920x1080 libx265 -b:v 4M -x265-params log-level=error -tag:v hvc1
# 1080i (interlaced) H.264, for the deinterlace comparison
ffmpeg -loglevel error -y -f lavfi -i testsrc2=size=1920x1080:rate=30 -t 1.6 \
	-vf "tinterlace=4,setfield=tff" -c:v libx264 -profile:v high -preset fast -b:v 5M \
	-flags +ildct+ilme -x264opts tff=1 -pix_fmt yuv420p "$out/i1080.mp4"
ls -la "$out"/*.mp4
