# Video playback performance handoff

Self-contained notes so another agent can pick up and fix slow software-decoded
video in Undroid, especially on a Mac with Chrome's ANGLE Metal backend. All
frame-rate numbers come from synthetic clips or from SurfaceFlinger while a
third-party video app was presenting; this document does not depend on any
particular app.

**Do not push.** This branch is local documentation only. The media work on
`feat/media-playback` will be reworked by the author; push only if they ask.

Measurements: 2026-12-03, America/Santiago (UTC−3).

## Background

Undroid is Android 13 (LineageOS 20, Waydroid images) running in the browser
on [unkernel](https://unkernel.dev): Linux compiled to WebAssembly, with an
arm64 user-mode JIT (kwemu). Graphics go virgl → virglrenderer (wasm) →
WebGL2. Audio is a guest ALSA device played through Web Audio.

### Versions and commits

| Item | Pin |
| --- | --- |
| Branch to start from | `feat/media-playback` at `148957e` (`148957eee97344aa49592e6964d4cffb4bf0be98`) on `Yhozen/undroid` |
| unkernel npm package | `0.3.0-261130-3ef745b` (git commit `3ef745b` of [pithings/unkernel](https://github.com/pithings/unkernel)) |
| wland npm package | `0.1.0-261125-0023837` |
| Android | LineageOS 20 / API 33, `waydroid_arm64` |
| Guest display | 540×960, 60 Hz, WebGL2 / virgl, Wayland when enabled |

`package.json` pins those unkernel and wland versions. The page boots
`kernel.wasm`, `base.cpio`, `system.img`, `vendor.img`, and a writable `/data`
disk (OPFS, origin-scoped).

### What `feat/media-playback` already adds

Commits on top of `main`, oldest first:

| Commit | What it does |
| --- | --- |
| `07fa334` `fix(gl): fit out-of-bounds transfer boxes to their resource` | unkernel source patch `patches/unkernel/0003-virtio-gpu-fit-transfer-boxes-to-their-resource.patch`. Gralloc BLOB buffers are a 4096-wide R8 texture transferred as one row of the buffer's size in bytes. virglrenderer rejected that box, marked the context failed, and every later transfer in that process died (black video). `VirglGpuBackend.#fitBox()` in `js/core/gl-gpu.ts` reshapes an over-wide one-row box at (0,0) into the resource's rows. |
| `cfd0833` `feat(media): enable Codec2 decoders with a gralloc buffer pool` | `docker/android-media.sh` turns Codec2 on and sets the pool mask (see below). |
| `f7e422a` `feat(media): add stub media resource manager service` | `docker/resource-manager-stub/` and `android-media-rm.dex.gz`. |
| `4216b59` `feat(audio): add audio HAL and Web Audio output` | `docker/audio-hal/`, `android-audio-hal.so.gz`, `createAudioOut` in `web/android.js`. |
| `fd7ef0f` `fix(gl): transfer the last partial row of an over-wide box` | `#fitBox` also sends the leftover `w % rw` bytes as a second 1-row box, and resets stride. |
| `fe513bc` `feat(media): make the Codec2 decoders opt in with ?codec2=1` | Codec2 props and the resource-manager stub apply only when `UNDROID_CODEC2=1`. The page passes that for `?codec2=1`. Default stays off because the npm `unkernel` package does **not** include patch 0003; without it, software decode still yields black video. |
| `7ccfe86` `fix(audio): refuse unsupported output flags…` | HAL rejects direct/offload/MMAP flags so audioserver falls back to the mixer. |
| `148957e` `build: record the toolchain versions…` | Reproducible builds of the `.gz` blobs. |

Hook: `docker/android-init.sh` calls `A=$A /mnt/host/android-media.sh` before
Android's init. `web/android.js` adds those scripts to `SCRIPTS`, creates
`createAudioOut`, passes `sound: audio` into `createKernel`, and starts init
with `UNDROID_CODEC2=${codec2 ? 1 : 0}`.

**Not on this branch (local workaround only):** restart `media.swcodec` whenever
the gralloc allocator starts. See [Fixes that worked](#fixes-that-worked). The
patch lives at `docs/video-perf/android-media-swcodec-follow.patch`.

## Environments

| | Mac | Box (Linux CI / agent host) |
| --- | --- | --- |
| GPU path | Chrome, ANGLE Metal, Apple M5 Pro | Headless Chrome, SwiftShader |
| Present pacing | Visible tab, ~60 Hz, real vsync | No visible vsync to speak of |
| Typical lock cost (idle GbBench, 160×120, total ms/frame) | ~10 ms (also 2.6 ms on a fresh boot) | ~5.5 ms |
| Decode-only 160×120 H.264 (idle) | ~11–20 fps depending on session | **39 fps** |
| Loaded lock cost (GbBench while a video surface is presenting) | **40–58 ms/frame** | not the limiter for the Mac bug |

The Mac is the target. The box is useful for functional tests (allocator
restart, decode correctness) but **understates** lock latency and does not
reproduce the ~2.5–4 fps presentation rate.

### How to run a local mirror (Mac or any host)

`/data` is stored per origin. Keep the **same port** or the guest's data disk
(installed apps, settings) will not be the one you expect. A working setup
used `http://127.0.0.1:9335/` for that reason.

A convenient layout:

1. A tiny Node proxy on `127.0.0.1:9335` that:
   - serves this branch's `web/android.js`, `scripts/` (`docker/*.sh` and the
     media `.gz` files), and a **patched** `sdk/web.mjs` (unkernel built with
     `patches/unkernel/0003`; the npm file is not enough for video);
   - proxies everything else (kernel, images, Alpine) to `https://undroid.dev`;
   - runs a **local Wisp relay** on `/{token}/wisp/` so the guest has a
     network without depending on the hosted relay;
   - optionally exposes a control queue (below).
2. Open the page with Codec2 on and enough RAM, and keep the tab visible:

   `http://127.0.0.1:9335/?codec2=1&cpus=4&mem=2048`

   A test-only `ctl=1` query (not in the committed `web/android.js`) makes the
   page poll a local `/dev/cmd` and POST results to `/dev/result`, running each
   job via `vm.exec` inside Android's init namespaces. That is how the numbers
   below were gathered. Official `npm run dev` serves on `127.0.0.1:8788` and
   has no control channel; you can still `adb`-style work by adding a similar
   hook, or by extending the page.

3. Cross-origin isolation and `SharedArrayBuffer` must be on (`worker: true`,
   `cpus=4` boots). Chrome **throttles or freezes background tabs**, which
   stalls both playback and any control polling. Measure only with the Undroid
   tab visible.

4. Do not log out of, or wipe `/data` for, apps you are not asked to reset.
   Do not leave `vendor.gralloc-2-0` running (see caveats below).

The stock `npm run dev` path (`README.md`) is also valid once `run/` has the
kernel and images and the SDK includes patch 0003. Query flags are documented
in the root `README.md` (`cpus`, `mem`, `net=0`, `wayland=0`, `codec2=1`).

## Fixes that worked (correctness, not frame rate)

### 1. Codec2, pool mask, stub resource manager, GL transfer fit

Without these, the guest has no video decoder (vendor `build.prop` sets
`debug.stagefright.ccodec=0` and OMX is gone) or decode works but the picture
stays black.

In `docker/android-media.sh`, when `UNDROID_CODEC2=1`:

```sh
debug.stagefright.ccodec=4
debug.stagefright.c2-poolmask=851968
```

851968 is ION | BUFFERQUEUE | BLOB (bits 16, 18, 19). This kernel has no ION
or dma-buf heap, so the codec's buffers come from **gralloc BLOB** buffers
(minigbm `gbm_mesa`, allocated as a GR88 / R8 texture: width/2 aligned to 512,
height×1.5 for YV12; BLOB is an R8 4096×N texture).

The stub `media.resource_manager` (`ResourceManagerStub`) is required because
mediaserver was removed with the 32-bit strip and Codec2 still registers with
that service. It answers every call with success. Init starts it on
`sys.boot_completed=1`.

Patch 0003 (`VirglGpuBackend.#fitBox` in `js/core/gl-gpu.ts`, plus the
partial-row fix in `fd7ef0f`) is required on the **host SDK**. You will see
one kernel log line like:

```
[virtio-gpu] transfer box 0,0 32768x1 does not fit resource 4096x8 (format 64): 4096x8 (said once)
```

That is the fit path working, not a failure.

### 2. Restart `media.swcodec` when the allocator starts

**Symptom.** After a successful Codec2 start, decode fails with:

```
GraphicBufferAllocator: Failed to allocate (W x H) ... format 842094169 (YV12) usage 33: 5
C2SoftAvcDec: fetchGraphicBlock for Output failed with status 14
```

and the surface stays black.

**Root cause.** `5` is `Error::NO_RESOURCES`. In libui `Gralloc4Allocator` a
failed HIDL transaction is also mapped to that code, so it does **not** mean
the device is out of memory. `media.swcodec` opens the gralloc allocator once
and keeps the binder proxy. On ANGLE Metal, `android.hardware.graphics.allocator@4.0-service.minigbm_gbm_mesa`
has been observed to **SIGSEGV during boot** (and sometimes again later):

- tombstone: null deref in `libgallium_dri.so`, `dri_flush` ← `gbm_mesa_alloc`
  ← `gbm_mesa_bo_create` ← `CrosGralloc4Allocator::allocate`
- **The cause of that crash is still unknown.** YV12 384×240 usage `0x33`
  allocates fine from a fresh process once a live allocator is up, so this is
  not a format or caps rejection.

init restarts the allocator and, via the allocator service's `onrestart`,
surfaceflinger (and then zygote). It does **not** restart `media.swcodec`.
The codec service keeps a dead binder; every later `fetchGraphicBlock` fails.
The allocator is started from `unkernel.rc` on `vendor.unkernel.hwc.ready=1`,
which is **after** `media.swcodec` has already started, so the same stale
binder also happens on a clean boot if the first allocator instance dies.

**Fix (verified on the Mac live and on the box).** Append to the launcher rc
from `android-media.sh` (inside the `UNDROID_CODEC2=1` block):

```sh
on property:init.svc.vendor.graphics.allocator-4-0=running
    restart media.swcodec
```

Full patch: `docs/video-perf/android-media-swcodec-follow.patch`. It is **not**
on `feat/media-playback` yet.

On the box: the trigger fires at boot (swcodec is killed and restarted after
the allocator). A simulated `kill -9` of the allocator restarts allocator +
surfaceflinger + swcodec, and a 31-frame H.264 decode then completes 31/31.

**Caveat.** Do not run `lshal` lookups of `allocator@2.0`. That lazily starts
`vendor.gralloc-2-0`, which cannot register (not in VINTF), exits, and init
restarts it every 5 s; its `onrestart restart surfaceflinger` then restarts
SF and zygote in a loop. If that happens: `stop vendor.gralloc-2-0`. Leave
`vendor.gralloc-2-0` stopped.

## The performance investigation

### Pipeline (why fps is low even when decode "works")

Waydroid's frameworks patch
`0018-Use-SoftwareRenderer-for-c2.android-codecs.patch` forces
`using-sw-renderer=1` for every `c2.android.*` component. Observed on the
wire:

1. `c2.android.avc.decoder` or `c2.android.hevc.decoder` in `media.swcodec`
   writes a **YV12 gralloc** buffer (virgl / GPU-backed BO). Output block
   pool id 1 is `BASIC_GRAPHIC`.
2. CCodec / `SoftwareRenderer` **CPU-locks** that buffer, copies it, converts
   (YV12 → the window format), and CPU-locks the app's BufferQueue / BLAST
   surface to write the result.
3. SurfaceFlinger composites **client-side** (GLES), not device overlays.
   `usesClientComposition=true`, `usesDeviceComposition=false`. The client
   target is 540×960, often with a 1280×720 or 1920×1080 source crop and
   `ROT_90`.

So each presented frame does **at least three CPU locks** of GPU-backed
gralloc buffers (decoder write, decoder-output read, window-buffer write),
each of which becomes a virtio-gpu transfer + wait.

### Methodology and tools

Tools in `docs/video-perf/` (no app-specific names):

| Tool | What it measures |
| --- | --- |
| `GbBench` / `gb.sh` | ImageWriter → ImageReader YV12 lock round trip (dequeue, CPU write-lock + touch, queue/unlock, acquire, CPU read-lock, close), 15 frames after 3 warm-ups, at 160×120, 1280×720, 1920×1080. Usage `0x3` or `0x33`. |
| `Bench` / `bench.sh` | `MediaCodec` decode to `ByteBuffer` (no `Surface`), reports `steady_fps` after the first frame. Clips from `make-clips.sh`. |
| `fps.sh` | `dumpsys SurfaceFlinger --timestats` over 10 s. Trust `displayOnTime`, `totalFrames`, `averageFPS`. |
| `top` / `/proc/.../stat` sampling | Per-thread CPU. `top -H` sorts badly by nice; a before/after tick sample is more reliable. |
| `debuggerd -b <pid>` | Stack of `oid.avc.decoder` / `id.hevc.decoder` and `MediaCodec_loop`. |
| `/proc/PID/task/*/syscall` | Where the decoder thread is blocked (virtio-gpu ioctls vs running). |
| `logcat` `CCodec` / `CCodecConfig` | mime, width, height, `using-sw-renderer`, stride. Interlace is visible as 1080i vs 1080p in the synthetic `i1080` clip, not as a C2 "interlaced" flag in every stream. |

**Idle** = launcher only, no video surface. **Loaded** = the same benches
while a third-party video app is presenting. Loaded vs idle is the important
contrast on the Mac.

Build and push instructions: `docs/video-perf/README.md`. A first `Bench` run
just after `media.swcodec` restarts sometimes prints `frames=0`; rerun.

### Numbers

#### Presented frame rate (SurfaceFlinger, tab visible, Mac, 4 vCPUs)

| Content | Layer `averageFPS` (10 s, `displayOnTime` ≈ 10.1 s) | Notes |
| --- | --- | --- |
| H.264 1280×720 progressive, `c2.android.avc.decoder` | **~4.0 fps** (43 frames) in one session; **~2.6 fps** (27 frames) after a later reboot | 0 SF dropped / missed frames |
| HEVC 1920×1080, `c2.android.hevc.decoder` | **~2.5–2.6 fps** (26–27 frames) | same |

SurfaceFlinger itself is fine: average frame duration ~12.6 ms, 0 missed
frames, all client composition. The app simply does not enqueue frames faster
than that.

#### Decode-only (`Bench`, ByteBuffer, no Surface)

Mac, **loaded** (a video surface was presenting at the same time) — this is
the set that shows the ~85 ms/frame floor:

| Clip | Codec | Steady fps | Implied ms/frame |
| --- | --- | --- | --- |
| 160×120 H.264 | `c2.android.avc.decoder` | 11.5 | 87 |
| 854×480 H.264 | same | 10.4 | 96 |
| 1280×720 H.264 | same | 8.5 | 118 |
| 1920×1080 H.264 | same | 6.3 | 159 |
| 1920×1080 **i** H.264 | same | **6.3** | 159 |
| 1280×720 HEVC | `c2.android.hevc.decoder` | 9.3 | 108 |
| 1920×1080 HEVC | same | 6.5 | 154 |

Almost independent of resolution at the low end (160×120 still only 11.5 fps)
⇒ a **fixed per-frame overhead**, not raw decode throughput.

Mac, **idle** (after a fresh boot, no video app): 720p H.264 ≈ **19 fps**
(experiment 18.8 / 20.6, original 19.3). So idle decode is about twice the
loaded rate, and still short of 25 fps.

Box, idle, 160×120 H.264: **39 fps**. Box 720p H.264 was about 10 fps in one
run (not a fair Mac comparison; different GPU backend and no present pacing).

#### Gralloc lock round trip (`GbBench`, usage `0x3`)

| Condition | 160×120 total ms | 720p | 1080p | Notes |
| --- | --- | --- | --- | --- |
| Mac, original SDK, **loaded** | 39.9 | 53.6 | 57.4 | write-lock 18–25 ms, read-lock 21–33 ms |
| Mac, no-fence experiment, **loaded** | 42.2 | 55.0 | 58.4 | no improvement |
| Mac, original, **idle** (fresh boot) | 2.6 | 10.4 | 14.4 | |
| Mac, no-fence experiment, **idle** | 10.7 | 9.2 | 12.7 | within noise of original idle except 160×120 |
| Box, SwiftShader, idle | 5.5 | 16.3 | — | write 2.8 / 8.7 ms, read 1.7 / 6.4 ms at 160 / 720 |

Usage `0x33` (CPU_READ_OFTEN \| CPU_WRITE_OFTEN) was the same on the Mac
(160×120 39.5 ms, 720p 51.9, 1080p 57.1 in an earlier loaded-style session).

The earlier Mac session that first showed “~15–25 ms per lock, 35 / 51 / 57
ms per frame” was also a loaded session (a video surface was up). Those
numbers match the loaded table, not the idle one.

#### CPU and where the time goes (Mac, loaded, 4 vCPUs = 400%)

| | H.264 720p | HEVC 1080p |
| --- | --- | --- |
| Guest busy | **157% of 400%** | **~212% of 400%** |
| App process (`MediaCodec_loop` + ExoPlayer, etc.) | ~58% (loop itself ~30–41%, niceness −10) | ~67% (loop ~41%) |
| `media.swcodec` | ~29% (AVC decoder thread ~28%) | **143%** (libhevc worker threads) |
| surfaceflinger | ~3–5% | ~3% |
| audioserver | ~4–7% | ~7% |
| allocator | ~1–2% | ~1% |

vCPUs **do** run in parallel: a tight shell loop was 2.9 s for one copy and
5.3 s for four copies while playback was already using ~2 cores. Idle capacity
remains. The AVC software decoder is effectively **single-threaded**; HEVC
already uses more than one core and is still present-bound at ~2.6 fps.

Stack samples of the AVC decoder thread (**8/8**) were inside:

```
CrosGralloc4Mapper::lock
  → cros_gralloc_buffer::lock / drv_bo_map / gbm_mesa_bo_map
  → gbm_map → dri2_map_image → drmIoctl
```

Syscall sampling: the decoder thread spends most of its time in virtio-gpu
DRM ioctls (`0xc0306201` wait/transfer-class, `0xc0086448` buffer-release-class)
and futex, not in the SIMD decode loop. `MediaCodec_loop` is often blocked in
futex, waiting on the codec.

#### Ruled out as the limiter

| Candidate | Evidence |
| --- | --- |
| Deinterlacing / 1080i | Synthetic `i1080` and `a1080` both 6.3 fps decode-only. |
| Network | ~5 Mbps receive during one session; not in the profiles. |
| Audio thread | `AudioOut_D` 3–7% CPU; Web Audio worklet at 48 kHz, 5 ms base latency. |
| JIT warm-up | After boot, ~4.5–5.5k blocks compiled, ~1–3 s compile time total, then settled. Per-instruction translation is real (box 160×120 still only 39 fps, not 30 fps “free”) but is not what caps the Mac at 2–4 fps. |
| SurfaceFlinger / GLES composition | 12.6 ms average, 0 missed, 0 dropped. |
| More vCPUs / decoder threads | 157–212% of 400% used; AVC C2 decoder is one thread. The page only offers 2 or 4 CPUs; 8 was not tested and is unlikely to move presented fps. |
| Chrome tab hidden | Invalidates numbers (throttle). The figures above were taken with the tab visible, except where noted historically. |

## What was tried and did not help

### A. Early-return for `TRANSFER_TO_HOST_3D` fences (no-fence experiment)

**Hypothesis.** In non-strict mode, `GpuRenderer.#fence()` (`js/core/gl-gpu.ts`)
parks a fenced command until the **last present's** GL fence (`#hold`, set in
`#present()`) is done, so the guest stays at most about one frame ahead of the
GPU. Every gralloc lock does a transfer + wait, so on a visible 60 Hz tab each
lock might cost ~16 ms. `TRANSFER_FROM_HOST_3D` already returns immediately in
non-strict mode (and raises `#floor`). The experiment did the same for
`TRANSFER_TO_HOST_3D`.

Exact change: `docs/video-perf/web-mjs-nofence.diff`. In source form, after
the `TRANSFER_FROM_HOST_3D` early return in `#fence`:

```ts
if (type === GPU_CMD.TRANSFER_TO_HOST_3D && !this.#strict) {
    return reply;
}
```

**Result (Mac, tab visible, same guest tools):**

| Test | Experiment | Original SDK |
| --- | --- | --- |
| GbBench idle 160 / 720 / 1080 (ms) | 10.7 / 9.2 / 12.7 | 2.6 / 10.4 / 14.4 |
| `Bench` a720 idle (fps) | 18.8 and 20.6 | 19.3 |
| GbBench **loaded** 160 / 720 / 1080 (ms) | 42.2 / 55.0 / 58.4 | 39.9 / 53.6 / 57.4 |
| `Bench` a720 **loaded** (fps) | one run flaked (`frames=0`) | 8.9 |
| Presented fps (10 s) | 2.62 then 2.48 (HEVC 1080p) | 2.61 (H.264 720p that boot) |

No corruption, crash, or tearing. **Presented fps and loaded lock cost did not
improve.** Skipping only `TRANSFER_TO_HOST_3D` parks is not sufficient. The
SDK was restored to the original bundle (the experiment copy is the diff
above, not left active).

The box, as expected, showed no difference (not present-bound): GbBench
160×120 5.5 vs 5.7 ms, tiny-clip decode still 39 fps.

### B. Renice of `media.swcodec`

An earlier local experiment niced `media.swcodec` (nice 15) to reduce audio
gaps on the box. It is **not** in `feat/media-playback`. The niceness does
not stick across the allocator-triggered `restart media.swcodec`, and it had
**no measurable effect on video fps** (the decoder is blocked on gralloc
locks, not fighting for CPU). Do not spend time here for frame rate.

### C. Other things that are not the next lever

- Capping output resolution helps only a little (decode-only 480p 10.4 vs
  720p 8.5 fps loaded) while the fixed lock cost dominates.
- Disabling animations / SurfaceFlinger extras will not move 2–4 fps to 25.
- `using-sw-renderer` is forced by the Waydroid frameworks patch for all
  `c2.android.*` codecs; flipping that without a working graphic buffer path
  to the surface is a research item, not a one-line prop.

## Open hypotheses

Why are locks ~40–57 ms/frame under load on the Mac and only a few
milliseconds on the box?

1. **Host serialization behind the display path (still the leading idea,
   but the first experiment failed).** `GpuRenderer.#fence()` in
   `js/core/gl-gpu.ts` uses `#hold` from `#present()`. Non-strict
   `TRANSFER_FROM_HOST_3D` already skips the park (and moves `#floor`). The
   no-fence experiment also skipped `TRANSFER_TO_HOST_3D` and **loaded costs
   stayed at 40–58 ms**. So either:
   - the expensive wait is a **guest** `VIRTGPU_WAIT` / `drmIoctl` that is
     not going through that early-return path (for example a WAIT command,
     a fenced `SUBMIT_3D`, or a readback that takes the `#strict` path);
   - or the cost is **inside** the WebGL transfer itself (tex upload,
     `glReadPixels` / `getBufferSubData`, implicit flush) once presents are
     in flight, and returning the fence early does not shorten `gbm_map`;
   - or parks are queued on a **worker** `web.mjs` (the page passes
     `worker: true`) and the present fence still gates map/readback there.
2. **Buffer pressure / implicit synchronize.** Under load, many YV12 and
   window buffers are mapped while SurfaceFlinger is presenting the same
   resources. Mesa / virgl may stall maps until the GPU (ANGLE Metal) is
   finished with that BO. Idle GbBench uses a quiet context and stays at
   ~10 ms.
3. **YV12 as GR88 / 4096-wide BLOB** means each lock may transfer far more
   than the visible 540×960 frame (aligned 512×(h×1.5) or a 4096-wide texture
   row). Measure host `gpu` stats (`transfers`, `transferBytes`, `parks`,
   `parkedMs`, `reads`, `presents`) during `gb.sh` idle vs loaded.
4. The remaining **window-buffer** lock and YV12→RGB `SoftwareRenderer` copy
   would still exist even if decoder output were shmem; they should be
   cheaper if that buffer is not a 1080p GPU BO, but this has not been
   measured in isolation.

Host-side starting points (unkernel, not in this repo's built SDK):

- `js/core/gl-gpu.ts`: `GpuRenderer.#fence`, `#present`, `#hold`, `#floor`,
  `#done`, `#poll`, `#later`; `VirglGpuBackend.#transferNow` / `#fitBox`.
- Bundled `sdk/web.mjs`: same logic, minified (`#P` = `#fence`, `#T` =
  `#hold`, `#E` = `#floor`, `#v` = `#strict`).
- `GpuRendererOptions.strictWaits` (default off). Do not flip `strictWaits`
  to true as a “fix”; that waits for every fence and would likely make locks
  worse.
- Guest ioctls on the decoder thread: `drmIoctl` from `dri2_map_image`.

## Ranked next steps

### 1. CPU-only output buffers for software codecs (best guest-side win)

**Goal.** Decoder output that is locked with a pointer, no virtio-gpu wait.

Options:

- **minigbm / gralloc:** in the gbm_mesa driver
  (`libminigbm_gralloc_gbm_mesa.so`, `CrosGralloc4Allocator::allocate`,
  `gbm_mesa_bo_create`, `cros_gralloc_buffer::lock`), if usage is
  `CPU_READ_OFTEN` / `CPU_WRITE_OFTEN` and has no GPU or composer bits,
  allocate plain shared or dumb memory instead of a virgl BO. Lock becomes
  `mmap`. The allocator is a **vendor binary**; this needs a rebuild of that
  HAL or an `LD_PRELOAD` / wrapper. Sources upstream: minigbm
  (`cros_gralloc`) + Mesa `gbm_mesa`.
- **C2 output pool:** stop using BASIC_GRAPHIC / gralloc for
  `c2.android.*` decoder output. Give the component a BLOB/heap/shmem pool
  that is not a GPU texture. Related knobs are already in
  `docker/android-media.sh` (`debug.stagefright.c2-poolmask`). There is still
  no ION or dma-buf heap in this kernel, so a new heap or a ashmem/shm pool
  would have to be added or faked.

Expected effect: drop two of the three locks per frame. Loaded decode-only
might move from ~8–11 fps toward 25 fps at 720p; the window-buffer lock and
color convert remain. The box's 39 fps at 160×120 when locks are cheap is
the existence proof that the software decoder is not the 2–4 fps ceiling.

### 2. WebCodecs-backed decoder via kwva (best long-term, hardware on M5)

unkernel already has a VA-API driver (**kwva**) that talks to the page over
**vsock port 1024** and feeds a WebCodecs `VideoDecoder` (H.264, HEVC Main,
VP9 profile 0, AV1 Main; hardware where the browser has it). With `gl: true`,
output can be a dmabuf filled on the GPU (zero-copy). Docs:
[GL, Vulkan and Video](https://docs.unkernel.dev/raw/sdk/graphics.md). Host
code lives in the unkernel SDK (`Sc` / `Cc` / `Pc` in the bundle; vsock
listen on 1024). `vm.va.status` lists offered profiles.

Android does **not** use this today:

- `web/android.js` does not pass `va: true` to `createKernel`.
- kwva is built for **glibc** (Debian libva). The Android guest is **bionic**.
- There is no Codec2 component that speaks the kwva vsock protocol.

Work:

1. Pass `va: true` (and keep `gl: true`, `gpu: true`, vsock on) from
   `web/android.js`.
2. Build a **bionic** kwva (or a small vsock client) and a `c2.*` component
   that sends annex-B / codec-config pictures and receives NV12 or a dmabuf
   usable as a graphic buffer.
3. Teach the component to export buffers the app's `Surface` can show
   without `SoftwareRenderer` (or keep SoftwareRenderer only as fallback).

This should make 1080p60 realistic on the M5 and removes most guest copies.
It is the largest amount of new code.

### 3. Finish the host wait analysis

Before writing a second fence patch, instrument `GpuRenderer.stats`
(`parks`, `parkedMs`, `reads`, `presents`, `transfers` if available) during
`gb.sh` idle vs loaded, and sample the decoder thread's ioctl while GbBench
runs. If parks stay zero under load but `gbm_map` is still 20 ms, the stall
is in the GL transfer / BO sync, not `#fence`. In that case look at mapping
CPU-usage buffers without attaching them to a virgl resource (step 1) rather
than more early returns.

Related: whether the Android surface's buffers are the same resources as the
page canvas present (`#hold`). A Wayland / wland path (`gpuCommits` /
`gpuImages` in `vm.stats()`) may have a different wait story than KMS
scanout.

### 4. Optional, lower priority

- Allow `cpus=8` only as a sanity check; do not expect a presented-fps win.
- Try not forcing `using-sw-renderer` **after** decoder output is a real
  graphic buffer the composer can show (might already work if step 1 or 2
  produces one). The Waydroid patch is in
  `frameworks/av` (`CCodec.cpp`, `MediaCodec.cpp`).
- Find and fix the Metal `dri_flush` SIGSEGV in the allocator so the
  swcodec-restart workaround is only a belt. Until then, keep the
  workaround.

## Reproduction

1. Check out `feat/media-playback` at `148957e`.
2. Apply `docs/video-perf/android-media-swcodec-follow.patch` to
   `docker/android-media.sh`.
3. Serve a page whose `sdk/web.mjs` includes `patches/unkernel/0003` (build
   unkernel at `3ef745b` with that patch, or overlay a patched bundle). The
   npm package alone is not enough.
4. Boot, tab visible:

   `http://127.0.0.1:<port>/?codec2=1&cpus=4&mem=2048`

   Keep `<port>` stable if you care about the existing `/data` disk.
5. Confirm Codec2: `getprop debug.stagefright.ccodec` is `4`,
   `media.swcodec` is running, and it was restarted after
   `vendor.graphics.allocator-4-0` (see init logs).
6. `./docs/video-perf/make-clips.sh` and `./docs/video-perf/build-dex.sh`,
   push clips + `out/bench.dex` + `out/gbbench.dex` + `gb.sh` / `bench.sh` /
   `fps.sh` into `/data/local/tmp`.
7. **Idle:** `sh gb.sh 0x3` and `sh bench.sh a120 a720 a1080 i1080 h720 h1080`.
8. **Loaded:** start any video player, then repeat `gb.sh` and `bench.sh`,
   and run `sh fps.sh 10` on the playing layer.
9. Optional: `debuggerd -b $(pidof media.swcodec)` and confirm the decoder
   thread is in `gbm_map` / `drmIoctl` under load.

### Success criteria

On the Mac (Chrome, ANGLE Metal), tab visible, `cpus=4` (or more):

- **720p H.264 at 25 fps or better** presented (SurfaceFlinger layer
  `averageFPS` over a 10 s window, 0 persistent black frames).
- Audio stays in sync enough to watch; no new allocator dead-binder
  (`fetchGraphicBlock` status 14) across a boot and a simulated allocator
  kill.
- `gb.sh` loaded totals should drop well below the current 40–58 ms/frame
  if step 1 or 2 worked; idle vs loaded should no longer differ by 4–5×.

A stretch goal is 1080p24 or 1080p30, likely requiring step 2.

## Helper files in this branch

All under `docs/video-perf/`:

| Path | Role |
| --- | --- |
| `README.md` | Build and run the benches |
| `Bench.java`, `bench.sh` | Decode-only fps |
| `GbBench.java`, `gb.sh`, `stubs/` | Lock round trip |
| `fps.sh` | SurfaceFlinger timestats |
| `make-clips.sh`, `build-dex.sh` | Generate clips and dex |
| `android-media-swcodec-follow.patch` | swcodec-follows-allocator workaround |
| `web-mjs-nofence.diff` | The fence experiment that did not help |

## Current state (as of 2026-12-03)

- `feat/media-playback` at `148957e` plays software-decoded video once Codec2,
  the stub RM, patch 0003, and the allocator-restart workaround are all in
  place, but presented frame rate on Mac Metal is about **2.5–4 fps**.
- The committed tree does not yet include the allocator-restart workaround.
- The no-fence `web.mjs` experiment was reverted; use the stock SDK (plus
  patch 0003).
- Nothing in this handoff has been pushed.
