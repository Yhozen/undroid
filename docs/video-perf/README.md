# Video performance helper tools

Companion tools for `docs/video-performance-handoff.md`. They have no
dependency on any particular Android app: they exercise the guest's Codec2
software decoders and gralloc on synthetic clips.

## Build the dex files

```sh
D8_JAR=/path/to/r8.jar ./build-dex.sh
```

`out/bench.dex` is `Bench`; `out/gbbench.dex` is `GbBench`. Push them into the
guest (for example with a small base64 `ctl` job) as
`/data/local/tmp/bench/dex/classes.dex` and `/data/local/tmp/gbbench.dex`.

## Clips

```sh
./make-clips.sh /tmp/clips
```

Stems: `a120`, `a480`, `a720`, `a1080` (H.264 progressive), `i1080` (H.264
1080i), `h720`, `h1080` (HEVC Main). Each clip is about 1.6 s at 30 fps.

## Guest commands

The `*.sh` scripts in this directory are for Android's `/system/bin/sh`. Copy
them to `/data/local/tmp` and run them in the guest (nsenter into Android's
init namespaces, with zygote's `BOOTCLASSPATH` and `ANDROID_*` exported, as
`ctl.sh` does in a local mirror).

```sh
sh /data/local/tmp/gb.sh 0x3          # lock costs, idle
sh /data/local/tmp/bench.sh a120 a720 a1080 i1080 h720 h1080
sh /data/local/tmp/fps.sh 10          # SurfaceFlinger timestats
```

`gb.sh` and `bench.sh` should first be run with only the launcher up
(**idle**), then again while a video surface is presenting (**loaded**).
Loaded lock costs on the Mac were several times the idle costs; compare both.

A first `Bench` run just after `media.swcodec` restarts sometimes prints
`frames=0`; run it again.

`fps.sh` window length should be taken from the `uptime_before` /
`uptime_after` line or from `displayOnTime`, not from `date +%s%N`.
