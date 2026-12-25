# 02 — Architecture

> **Design-history note:** the large architecture and source-tree proposal in this document is not a
> literal description of this checkout. Section 1.1 lists what is actually implemented; absent modules
> and proposed flows are not shipped. Current setup, controls and validation limits are in the root
> README and `docs/05-build-install-test-windows.md`.

Five layers, as the brief requires, with a strict dependency rule: **arrows only point downwards.**

```
┌─────────────────────────────────────────────────────────────────────────┐
│ L1  OFX PLUGIN LAYER        plugin/                                     │
│     Resolve integration, inspector params, render actions, host quirks  │
│     The ONLY layer that may #include <ofxs*.h>                          │
└───────────────────────────────────┬─────────────────────────────────────┘
                                    │ FrameContext, ImageView, RenderRequest
┌───────────────────────────────────▼─────────────────────────────────────┐
│ L0  PIPELINE (host-agnostic core)   core/                               │
│     Orchestrates the frame. No OFX, no ONNX. Fully unit-testable.       │
└──┬───────────────────┬──────────────────────┬──────────────────────┬────┘
   │                   │                      │                      │
┌──▼────────────┐ ┌────▼─────────────┐ ┌──────▼──────────┐ ┌─────────▼────┐
│ L2 INFERENCE  │ │ L3 MATTE PROCESS │ │ L4 COMPOSITING  │ │ L5 MODEL MGMT│
│ inference/    │ │ matte/           │ │ composite/      │ │ models/      │
│ ORT loader,   │ │ guided filter,   │ │ fg-only,        │ │ discovery,   │
│ EP policy,    │ │ morphology,      │ │ bg-only, matte, │ │ registry,    │
│ segmenters    │ │ feather, smooth, │ │ composite,      │ │ refcounted   │
│               │ │ components,      │ │ bg transparency │ │ sessions,    │
│               │ │ temporal EMA     │ │                 │ │ LRU cache    │
└───────────────┘ └──────────────────┘ └─────────────────┘ └──────────────┘
```

`L2` depends on `L5` (it asks the registry for a session). Nothing depends on `L1`. `core/`,
`matte/`, `composite/`, `models/` and `util/` compile and unit-test on Linux with no OFX and no
ONNX Runtime present — which is what makes honest verification possible in this sandbox.

---

## 1. Source tree

```
ObjectRemoverPlugin/
├── CMakeLists.txt                     # top level: options, targets, install
├── cmake/
│   ├── OpenFXSDK.cmake                # locate the SDK's include/ dir; probe optional host features
│   ├── PluginIdentity.h.in            # generated: unique ID, label, grouping, version
│   ├── OnnxRuntime.cmake              # optional link-time headers ONLY (we load at runtime)
│   └── BundleLayout.cmake             # assemble <Name>.ofx.bundle/Contents/Win64 + deps
├── plugin/                            # ── L1 ────────────────────────────────
│   ├── OfxEntry.cpp                   #   OfxGetNumberOfPlugins / OfxGetPlugin (dllexport).
│   │                                  #   OfxSetHost is deliberately NOT exported — see D10
│   ├── BgRemoverPlugin.h/.cpp         #   describe(), describeInContext(), render(), isIdentity(),
│   │                                  #   getRegionOfDefinition(), getClipPreferences(),
│   │                                  #   beginContextRender/endContextRender, changedParam
│   ├── ParamDefs.h/.cpp               #   param script names, ranges, defaults, group/page layout
│   ├── ParamValues.h/.cpp             #   param → PipelineSettings mapping, button + log handling
│   ├── PluginPaths.h/.cpp             #   %ProgramData% data dir, models dir, log path
│   ├── OfxImageAdapter.h/.cpp         #   OFX::Image ⇄ core::ImageView (all 4 bit depths,
│   │                                  #   rowBytes stride, bounds vs RoD, render window)
│   ├── HostBridge.h/.cpp              #   suite acquisition, Props wrapper, full host capability
│   │                                  #   probe mirrored from the SDK's own fetchHostDescription
│   └── OverlayInteract.cpp            #   (Phase 8, optional) click-to-pick-subject
├── core/                              # ── L0 ────────────────────────────────
│   ├── Types.h/.cpp                   #   BitDepth, ComponentSet, RectI, RectD, Size
│   ├── FloatImage.h/.cpp              #   RGBA float32 working buffer, grow-only reuse
│   ├── PixelConvert.h/.cpp            #   Byte/UShort/Half/Float ⇄ float32 (own half impl)
│   ├── Premultiply.h/.cpp             #   premult ⇄ straight, epsilon-safe unpremultiply
│   ├── ColorSpace.h/.cpp              #   sRGB/Rec709/Linear/LogC-ish transfer for INFERENCE
│   │                                  #   INPUT ONLY — never touches composited output
│   ├── FrameContext.h                 #   time, renderScale, RoD, bounds, PAR, field, draft,
│   │                                  #   thumbnail, interactive, sequentialRenderStatus
│   ├── PipelineSettings.h/.cpp        #   plain struct mirroring every inspector control, plus
│   │                                  #   OutputMode / ProcessingMode / QualityPreset / ModelId
│   └── Pipeline.h/.cpp                #   the per-frame orchestrator (see §3), and the MatteSource
│                                      #   + AbortChecker seams that L2 and L1 plug into
├── inference/                         # ── L2 ────────────────────────────────
│   ├── ort/
│   │   ├── OrtLoader.h/.cpp           #   LoadLibraryW + OrtGetApiBase + GetApi, DML symbol probe
│   │   ├── OrtTypes.h                 #   minimal mirror of the C API structs we touch
│   │   ├── OrtHandles.h               #   RAII: Env, SessionOptions, Session, Value, Status
│   │   ├── OrtEpPolicy.h/.cpp         #   Auto/CUDA/DML/CPU decision + ordered fallback
│   │   └── OrtRunner.h/.cpp           #   Run() with preallocated I/O tensors, error → status
│   ├── ModelSpec.h/.cpp               #   input HW, norm mean/std, output index, sigmoid?,
│   │                                  #   op-variant tag (std vs native DeformConv), dtype
│   ├── Segmenter.h                    #   implements core::MatteSource (declared in core/Pipeline.h,
│   │                                  #   NOT here — L0 must not depend on L2)
│   ├── BiRefNetSegmenter.h/.cpp
│   ├── SmallMatteSegmenter.h/.cpp     #   MODNet / PP-Matting class
│   ├── ViTMatteRefiner.h/.cpp         #   optional stage 2 (Phase 7)
│   └── Preprocess.h/.cpp              #   letterbox resize + normalize + NCHW pack
├── matte/                             # ── L3 ────────────────────────────────
│   ├── Matte.h/.cpp                   #   single-channel float32 + dims, grow-only reuse
│   ├── Resize.h/.cpp                  #   area-decimate down, bicubic/bilinear up
│   ├── PlaceholderMatte.h/.cpp        #   border-colour fallback key: a working basic mode when
│   │                                  #   no AI model is installed (requirement §9)
│   ├── GuidedFilter.h/.cpp            #   detail transfer using full-res frame as guide  ★
│   ├── Morphology.h/.cpp              #   erode/dilate = Edge Expansion; open/close
│   ├── Feather.h/.cpp                 #   separable Gaussian + distance-based soft edge
│   ├── Smooth.h/.cpp                  #   edge-aware smoothing = Foreground Smoothing
│   ├── Components.h/.cpp              #   connected components, keep-largest, despeckle
│   ├── Temporal.h/.cpp                #   motion-aware EMA + state validity rules  ★
│   └── MatteRefiner.h/.cpp            #   facade applying the inspector controls in order
├── composite/                         # ── L4 ────────────────────────────────
│   └── Compositor.h/.cpp              #   4 modes + background transparency + matte preview.
│                                      #   OutputMode itself lives in core/PipelineSettings.h so
│                                      #   that L0 can reason about it without depending on L4
├── models/                            # ── L5 ────────────────────────────────
│   ├── ModelId.h                      #   enum + string mapping
│   ├── ModelDiscovery.h/.cpp          #   search paths, manifest.json, SHA-256 verify
│   ├── ModelRegistry.h/.cpp           #   process-wide, refcounted, thread-safe session cache,
│   │                                  #   idle VRAM release
│   └── MatteCache.h/.cpp              #   LRU raw-matte cache with a hard memory budget
├── util/
│   ├── Log.h/.cpp                     #   OFX log when available, rotating file log otherwise
│   ├── Status.h                       #   Result<T>/error codes — no exceptions across L1
│   ├── Hash.h, ScopeTimer.h, FixedPool.h, Semaphore.h
│   └── Paths.h/.cpp                   #   bundle dir, %ProgramData%, DLL directory handling,
│                                      #   UTF-8 → wide conversion for the Win32 W APIs
├── tools/
│   ├── probe-env.ps1                  #   V4: dumps your real toolchain versions
│   ├── probe_model.py                 #   V12: prints a model's true tensor signature
│   ├── fetch_models.py                #   one-time online download + SHA-256 verify
│   ├── export_onnx/                   #   reproducible BiRefNet/MODNet export scripts
│   ├── bench/                         #   standalone exe: EP × model × resolution latency/VRAM
│   └── hostharness/                   #   headless OFX host (SDK HostSupport) for CI-style tests
├── tests/                             #   runs on Linux AND Windows, no Resolve, no GPU required
├── packaging/                         #   Inno Setup script, THIRD_PARTY_LICENSES.md, NOTICE
└── docs/
```

Nothing here is a "one large C++ source file". The largest translation unit after Phases 1–2 is
`plugin/BgRemoverPlugin.cpp` at about 790 lines, of which roughly 300 are the action dispatcher that
the support library would otherwise have generated for us (D10).

### 1.1 Current implementation status

The tree and pipeline above describe the target architecture. The shipped source currently contains:

| Area | Implemented | Not implemented in this build |
|---|---|---|
| `util/`, `core/`, `composite/` | Host-agnostic frame pipeline, pixel conversion, premultiplication, color handling, compositing, logging, paths and hashing | — |
| `matte/` | Matte/resampling, fallback key, connected-component cleanup, edge-aware upsampling, expansion/contraction, feathering and edge-aware smoothing | Full guided filter, distance-transform morphology, temporal stabilizer |
| `inference/` | Dynamically loaded CPU ONNX Runtime; legacy U2NetP automatic matte; EfficientSAM-Ti encoder/decoder box selection | CUDA/DirectML providers, shared process-wide session registry |
| `plugin/` | Raw-C-API OFX integration, Inspector mapping, viewer overlay/brush, guidance PNG, one-frame raw-matte cache per effect instance | Live model status in Inspector; real Resolve validation of the latest box/refinement changes |
| `models/` | Model files are downloaded separately by setup scripts; the plugin uses explicit workspace paths | Model catalogue/manifest, LRU across frames/instances |
| `tests/` | Core tests and a fake OFX-host stability suite | Windows Resolve integration, playback/export acceptance tests |

The one-frame cache reuses raw inference when the same source pixels and inference settings recur; it
is not the planned multi-frame LRU cache. GPU and temporal Inspector parameters are preserved for
project compatibility but disabled. See the root README and Windows guide for current setup and
feature status.

Two deviations from the tree above are worth stating plainly, because both were found by writing code
rather than by reading the plan:

- **There is no `core/ImageView.h`.** The plan assumed a non-owning strided view over any bit depth.
  In practice the OFX-side view is `plugin/OfxImageAdapter`'s `OfxImageInfo` (which owns no pixels and
  knows the stride, depth and component layout), and the core side only ever needs `FloatImage`.
  Adding a third abstraction between them bought nothing.
- **`MatteSource` is declared in `core/Pipeline.h`, not in `inference/Segmenter.h`.** L0 must not
  depend on L2. `inference/` implements the interface; it does not define it. That is what makes
  Phase 4 a drop-in and what lets `tests/test_pipeline.cpp` substitute a stub segmenter.

---

## 2. Identity (current CMake defaults)

| Field | Current value |
|---|---|
| Plugin unique ID | `com.hirdesh1729.aibgremover` |
| Displayed name | `AI Background Remover` |
| Grouping (Resolve **Effects → OpenFX → …**) | `AI Matting` |
| Bundle folder | `AiBgRemover.ofx.bundle` |
| Output file | `AiBgRemover.ofx` |
| Version | 1.0.0 |

CMake permits overriding the identity at configure time. OFX IDs are effectively permanent for saved
projects: changing the unique ID can make existing projects unable to find this effect. Review the
current defaults before a public release, and do not change an installed ID without a migration plan.

---

## 3. Per-frame data flow

```
L1 render(args)
 │
 ├─ 1. dst = dstClip->fetchImage(t);  src = srcClip->fetchImage(t)
 │     • dst null                → return kOfxStatErrMemory (host may retry after purge)
 │     • src null                → fill dst with (0,0,0,0), return kOfxStatOK   ← never black-opaque
 │     • depth/component mismatch with our declared support → pass-through src→dst, log, kOfxStatOK
 │
 ├─ 2. Build core::FrameContext
 │     time, renderScale, renderWindow, RoD, bounds, rowBytes, PAR, fieldToRender,
 │     sequentialRenderStatus, interactiveRenderStatus, renderQualityDraft, thumbnailRender
 │
 ├─ 3. Fast outs
 │     • !enable                  → isIdentity() already redirected; belt-and-braces copy here
 │     • thumbnailRender          → plain copy, MODEL IS NEVER TOUCHED
 │     • draft && quality>Low     → downgrade quality for this call only
 │
 ├─ 4. core::Pipeline::process(ctx, srcView, dstView, settings)
 │     │
 │     ├─ 4a. Convert src → FloatImage (RGBA float32), honouring rowBytes stride and bounds.
 │     │      Grow-only buffer, reused across frames — zero steady-state allocation.
 │     │
 │     ├─ 4b. Premultiplication normalisation.
 │     │      If input declares premultiplied → un-premultiply into a straight-RGBA copy for
 │     │      inference and for compositing; remember to re-apply on output.
 │     │
 │     ├─ 4c. Inference-input colour transform (ColorSpace).
 │     │      Applied to a SCRATCH copy that only the network sees. The composited output is
 │     │      derived from the untouched original, so RGB is bit-exact. ← "no colour shift"
 │     │
 │     ├─ 4d. MatteCache lookup
 │     │      key = hash(clipIdentity, time, renderScale, modelId, matteRes, colorSpaceAssumption)
 │     │      hit → skip 4e/4f entirely
 │     │
 │     ├─ 4e. Downscale to matte resolution (area-decimate; aspect-preserved; padded to the
 │     │      model's required multiple) → Preprocess (normalise + NCHW pack)
 │     │
 │     ├─ 4f. ModelRegistry::acquire(modelId) → Segmenter::segment()
 │     │      • inference guarded by a global counting semaphore (default permits = 1)
 │     │      • on OOM/EP failure → release session, step down the EP chain, retry once,
 │     │        then auto-degrade matte resolution, then pass-through
 │     │      → RAW alpha at matte resolution  (this is what gets cached)
 │     │
 │     ├─ 4g. MatteRefiner (order matters):
 │     │      1. Components      → keep-largest / despeckle (Processing Mode)
 │     │      2. GuidedFilter    → transfer hair/fur detail from the FULL-RES guide  ★
 │     │      3. Morphology      → Edge Expansion (erode/dilate, sub-pixel via distance field)
 │     │      4. Feather         → Edge Feather (separable Gaussian, radius in source pixels)
 │     │      5. Smooth          → Foreground Smoothing (edge-aware)
 │     │      6. (opt) ViTMatte  → Detail Refinement = high, if model present
 │     │      7. Upscale refined matte to full resolution
 │     │
 │     ├─ 4h. Temporal stabiliser  ★
 │     │      Valid only if: temporal enabled AND ctx.sequentialRenderStatus == 1
 │     │                     AND |t − tPrev| == 1 frame AND matteRes/model unchanged
 │     │                     AND no refinement param changed since tPrev
 │     │      Then: motion = mean|I_t − I_{t−1}| within the transition band
 │     │            w     = clamp(strength · (1 − motion/motionRef), 0, maxWeight)
 │     │            α_t   = (1−w)·α_t + w·α_{t−1}          (motion-adaptive EMA)
 │     │      Otherwise: reset state (correct single-frame result, no ghosting).
 │     │
 │     ├─ 4i. MatteCache store (raw matte only; refinement is cheap and re-runs live)
 │     │
 │     └─ 4j. Compositor(outputMode, backgroundTransparency, α, originalRGB) → FloatImage out
 │
 ├─ 5. Re-apply premultiplication as declared on the output clip.
 │
 └─ 6. Write to dst for exactly renderWindow ∩ dst.bounds, converting float32 → dst bit depth.
       Pixels outside src bounds get (0,0,0,0).
```

★ = the two pieces of engineering that most determine perceived quality. §5 and §6 cover them.

---

## 4. Threading, lifetime and memory

### 4.1 What the host may do to us

Resolve may (a) render several frames concurrently on different threads, (b) create several
instances of the same plugin (one per node), (c) call `render` for a thumbnail or a draft pass,
(d) scrub backwards, and (e) tear down instances at any time. The OFX multi-thread suite is
available but we must not assume the host cooperates beyond the documented properties.

### 4.2 Concurrency design

| Resource | Scope | Guard | Notes |
|---|---|---|---|
| `OrtEnv` | process | created once, `std::call_once` | ORT requires one env per process; destroying it while sessions live is fatal |
| `OrtSession` per `ModelId` | process | `ModelRegistry`, `std::shared_mutex` + per-key init mutex | Refcounted. **Idle-evicted after N s** (default 30) to return VRAM to Resolve. |
| Inference execution | process | global counting semaphore, default **1** permit | ORT `Run()` is thread-safe, but N concurrent runs on a 4 GB card = OOM. Exposed as "Max Concurrent Inferences". |
| `MatteCache` | process | `std::mutex`, LRU, byte budget (default 512 MB) | Holds **only our own buffers** — never an `OFX::Image*`, which is invalid after `render` returns |
| Temporal state | per instance | instance `std::mutex` | Reset on `beginContextRender`, on any param change, on model/resolution change, on non-sequential render |
| Scratch buffers | per instance (and per thread where useful) | none needed if per-instance; `thread_local` pool if shared | Grow-only; never shrink during a session |

Rule: **no allocation in the steady-state render path.** All buffers are grow-only and reused; the
only per-frame allocation permitted is inside ONNX Runtime itself.

### 4.3 Current error and missing-asset behavior

This table supersedes the earlier proposed execution-provider fallback policy. The current build uses
CPU ONNX Runtime only; it does not retry on CUDA/DirectML or lower the inference resolution after an
OOM. Setup scripts verify model downloads (and verify an existing model before leaving it in place),
but the plugin does not independently checksum model files at render time. The runtime setup script
leaves an existing DLL untouched and does not checksum-verify it.

| Condition | Current behavior |
|---|---|
| Ready mode or AI-box mode with no valid add box | Copy the source through; neither model nor colour key runs. |
| U2NetP/runtime unavailable in the legacy automatic mode | Log the load failure and use the built-in colour-key matte. |
| U2NetP per-frame inference fails | Log the error and pass the source through for that render. |
| EfficientSAM/runtime/model load or per-frame inference fails in box mode | Log the error and pass the source through; no colour-key fallback is run. |
| CUDA/DirectML provider unavailable or GPU OOM | These providers are not implemented in the current build. |
| Source image unavailable | Log the condition and write transparent black to the destination window. |
| `Return Pipeline Errors to Host` is enabled | Return non-content pipeline errors to the host. Missing model and inference errors still use the safe fallback/pass-through behavior above. |

The Inspector status text is a static hint, not a live model-state display; use the log for current
load and render diagnostics.

---

## 5. Detail upsampling — current implementation and earlier proposal

The earlier design proposed a full guided filter, but that algorithm is **not implemented** in this
checkout. The legacy automatic/key matte path instead blends bicubic resize with a lightweight
RGB-guided edge-aware upsampler when increasing resolution. **Automatic Matte Upsampling Detail**
(0–100, default 60) controls that blend only on the legacy automatic/key path: 0 is bicubic-only and
higher values strengthen image-guided edge placement. AI box selection uses its own edge-aware
upsampling and ignores this control.

These are spatial resampling/refinement operations, not a dedicated hair-matting model. They cannot
guarantee recovery of strands or details absent from the model output, and they do not provide motion
tracking or temporal stabilization.

---

## 6. Temporal consistency (historical proposal; not implemented)

The design below is not active in this checkout. The plugin does not request sequential rendering; it
reads `kOfxImageEffectPropSequentialRenderStatus` only for diagnostics. It has no EMA or temporal
matte state, and the temporal Inspector controls are disabled. The old design notes about sequential
scheduling are retained for reference only; they do not describe a current stabilizer.

The host's sequential-render capability/status can be logged, but it does not activate any temporal
state in the current build.

Proposed state (not instantiated): `{ lastTime, lastMatte, lastFrameThumb, paramsHash, valid }` per
instance.

```
useTemporal = settings.temporalStrength > 0
              && ctx.sequentialRenderStatus == 1
              && state.valid
              && frameDelta(ctx.time, state.lastTime) == +1 frame
              && ctx.renderScale == state.renderScale
              && settings.hash()   == state.paramsHash
```

- If `useTemporal` → motion-adaptive EMA (§3, step 4h). The weight collapses towards 0 where the
  image changed a lot, so fast motion does not smear, and stays high in static regions, so flicker
  dies. This is deliberately *not* optical flow: flow would cost more than the segmentation itself.
- If not → **reset** `state.valid = false` and produce the plain per-frame result. Scrubbing, random
  access, and out-of-order multithreaded renders all stay pixel-correct; they just don't get the
  stabilisation. This is the honest interpretation of OFX value `2`.
- `Reset Temporal State` push-button for when you scrub and want the EMA re-primed.
- The frame period is derived from the clip's frame rate (`Clip::getFrameRate()`), with a fallback to
  1.0 and a tolerance-based comparison rather than exact float equality.

**Deliberately not done:** RVM-style recurrent inference. It would be the highest-quality temporal
answer, but RVM is GPL-3.0 and no permissively-licensed recurrent matting model of comparable
quality was found. Revisit only if you accept GPL or we train/derive something ourselves.

---

## 7. Pixel-format and colour handling

| Concern | Approach |
|---|---|
| Bit depths declared | `Byte`, `Short`, `Half`, `Float` for RGBA. All four implemented via a single templated conversion; `Half` uses our own IEEE-754 half ⇄ float (no dependency on `ofxPixels.h` internals beyond the enum). |
| Components | Input `RGBA` (and `RGB` treated as alpha=1). Output `RGBA`. Matte-only mode still writes RGBA (grey in RGB, alpha=1) so downstream Resolve nodes behave normally. |
| Working format | float32 RGBA, always. One conversion in, one out. |
| Premultiplication | Read from the input clip; declare on the output clip; un-premultiply for inference and compositing; re-premultiply on write. Epsilon-guarded so a zero-alpha pixel never divides by zero. |
| Colour space | The AI sees a normalised sRGB-ish image. `Input Color Space` = Auto / Rec.709-sRGB / DaVinci YRGB / Linear / Log. The transform is applied **only to the inference scratch buffer**. Composited RGB comes from the original untouched pixels → **no colour shift is possible by construction.** |
| Region of definition | Identity: output RoD = input RoD. `getRegionOfDefinition` just forwards. |
| Render window | Always honoured on write. Tiles disabled (`setSupportsTiles(false)`) because segmentation needs whole-frame context; Resolve does not tile this class of effect. |
| Render scale | The raw-matte cache key includes actual source pixels and dimensions, so a proxy/full-resolution change misses the cache. No temporal validity state exists in this build. |
| Out-of-bounds | `(0,0,0,0)` — transparent black, never opaque black. This is the "no unintended black backgrounds" requirement. |

---

## 8. Inspector specification

A **Page param** gives tabbed groups in the Resolve inspector. Four tabs matching your brief's
**Background Removal / Matte Refinement / Output / Performance**, plus two additions — **Temporal
(Video)** and **Diagnostics** — which are flagged as deliberate deviations and justified in
[03-tradeoffs-and-decisions.md §D7](03-tradeoffs-and-decisions.md).

Host limits are respected rather than assumed: `OFX::ImageEffectHostDescription` reports
`maxPages`, `pageRowCount`, `pageColumnCount` and `maxParameters` (doc 01 §4.4). If Resolve's page
grid cannot hold six tabs, the layout falls back to nested **Group** params inside a single page. The
parameter *set* never changes — only its presentation.

### Tab 1 — Background Removal

| Param | OFX type | Range / choices | Default | Description |
|---|---|---|---|---|
| `enable` | Boolean | — | **true** | Enables the effect, but new instances still start in `Ready (no automatic removal)`, so the source remains unchanged until a box is drawn or another selection mode is chosen. When off, the node is an identity. |
| `processingMode` | Choice | `Automatic` / `Largest Subject Only` / `All Subjects` / `Invert (Remove Subject)` | `Automatic` | What to do with the detected foreground. `Largest Subject Only` keeps the biggest connected component — the fix for multi-subject shots. `Invert` removes the subject instead of the background. |
| `quality` | Choice | `Draft (256)` / `Fast (384)` / `Balanced (512)` / `High (768)` / `Maximum (1024)` | **`Balanced (512)`** | Working resolution for the legacy automatic/key matte path. The EfficientSAM box path has its own 1024-pixel cap; U2NetP's network input stays fixed at 320×320. |
| `model` | **StrChoice** if the host reports `supportsStrChoice`, else a fixed `Choice` | built at describe time from legacy models found on disk, plus `No AI model (built-in colour key)`; no `Custom…` option | the available legacy model if present; otherwise the built-in colour key | This parameter is only for legacy automatic segmentation and does not control EfficientSAM box selection. The optional U2NetP entry appears only when its model is found; with no model installed, the key is the default. **Why StrChoice:** a classic index `Choice` can silently change meaning when disk-derived options shift; StrChoice stores stable string values. |
| `inputColorSpace` | Choice | `Auto (detect)` / `Display Referred (sRGB / Rec.709)` / `Scene Linear` / `Log (ARRI LogC EI800)` | `Auto (detect)` | What the network should assume about incoming pixels; affects inference only. |
| `despeckle` | Integer | 0–1000 matte pixels | 8 | Removes connected matte islands smaller than this area threshold. |

### Tab 2 — Matte Refinement

| Param | OFX type | Range | Default | Description |
|---|---|---|---|---|
| `detailRefinement` | Double | 0–100 | **60** | Mixes bicubic with lightweight joint edge-aware upsampling for the legacy automatic/key matte path; the box selector uses its own edge-aware upsampler. Not a full guided filter. |
| `edgeFeather` | Double | 0–100 px | **1.0** | Current build uses a separable box blur to soften the matte boundary. |
| `edgeExpansion` | Double | −100 … +100 px | **0** | Current build uses integer-radius square morphology; negative contracts and positive expands. |
| `edgeSmoothing` | Double | 0–100 | **20** | One RGB-guided 3×3 bilateral smoothing pass with a boundary-aware early-out. |
| `shiftMatte` | Double | −0.5…+0.5 | **0** | Shifts matte alpha up or down; applied to both automatic and box-selection mattes. |
| `selectionMode` | Choice | Automatic + manual / Automatic + guided / AI box selection / Ready | **Ready (no automatic removal)** | The default leaves the image unchanged until an AI add box is drawn. Legacy automatic/key and guided modes remain selectable explicitly. |
| `boxDetailRecovery` | Boolean | — | **false** | Experimental alternate-mask recovery for add boxes; may include unwanted background. |
| `resetRefine` | PushButton | — | — | Restores the five numeric matte-refinement controls above to defaults. |

### Tab 3 — Output

Your brief lists four booleans here, but four independent booleans can be simultaneously true, which
is meaningless. Implemented as **one Choice** covering exactly the same four states, plus the
transparency control:

| Param | OFX type | Range / choices | Default | Description |
|---|---|---|---|---|
| `outputMode` | Choice | `Composite` / `Foreground Only` / `Background Only` / `Matte Only` | **`Composite`** | **Composite** — source RGB untouched, `A = a + (1 − t)·(1 − a)`. **Foreground Only** — source RGB untouched, `A = a`. **Background Only** — source RGB untouched, `A = 1 − a`: a preview of exactly what was removed. **Matte Only** — the alpha as an opaque greyscale image, `A = 1`. In all four, RGB is either the source or the matte; it is never zeroed, which is what keeps a removed background from turning black. All output is written **un-premultiplied**; re-premultiplication happens once, in `plugin/OfxImageAdapter`, if the host asked for it. |
| `backgroundTransparency` | Double | 0–1 | **1** | Background Transparency: how transparent the removed background becomes, so the alpha given to background pixels in `Composite` is `1 − t`. **1 (default) removes it completely; 0 leaves the frame untouched** and makes the effect an identity that `isIdentity()` reports to the host. Ignored by `Foreground Only`, `Background Only` and `Matte Only`. See doc 03 §D11 — the first implementation had this polarity inverted, which made a freshly installed plugin do nothing at all. |
| `matteInvert` | Boolean | — | false | Invert the final matte for every output mode; the compositor applies this once after the selection and correction stages. |
| `premultiplyOutput` | Choice | `Follow Host` / `Premultiplied` / `Straight` | `Follow Host` | Escape hatch for hosts/pages that disagree about premultiplication. Fixes dark halos without a rebuild. |

### Tab 4 — Performance

| Param | OFX type | Range / choices | Default | Description |
|---|---|---|---|---|
| `processingResolution` | Choice | `Follow Host Render Scale` / `Force Half` / `Force Quarter` / `Force Full` | `Follow Host Render Scale` | Caps the legacy automatic/key matte working resolution. EfficientSAM box selection uses its own 1024-pixel long-edge cap; U2NetP keeps a fixed 320×320 network input. |
| `gpuAcceleration` | Choice | `Auto` / `CUDA` / `DirectML` / `CPU` / `Disabled` | `Auto` | Preserved for project compatibility but disabled; this build uses CPU only. |
| `gpuDeviceId` | Integer | 0–7 | 0 | Preserved but disabled; GPU providers are unavailable. |
| `gpuMemoryLimitMB` | Integer | 0–65536 | 2048 | Preserved but disabled; GPU providers are unavailable. |
| `maxConcurrentInference` | Integer | 1–4 | 1 | Preserved but disabled; the current backend controls concurrency. |
| `enableMatteCache` | Boolean | — | true | Enables a one-frame raw-matte cache per effect instance. |
| `cacheSizeMB` | Integer | 0–8192 | 512 | Maximum eligible matte size for that one-frame cache. |
| `preloadModel` | PushButton | — | — | Retries loading the selected AI model on the next render after an earlier error. |
| `clearCache` | PushButton | — | — | Releases reusable buffers and the raw matte cache; loaded sessions remain. |
| `threads` | Integer | 0–64 | 0 | Preserved but disabled; CPU thread counts are currently fixed in each backend. |

### Tab 5 — Temporal (Video; preserved but unavailable)

| Param | OFX type | Range | Default | Description |
|---|---|---|---|---|
| `temporalStrength` | Double | 0–1 | 0.35 | Preserved but disabled; temporal stabilization is not implemented in this build. |
| `motionSensitivity` | Double | 0–1 | 0.5 | Preserved but disabled; temporal stabilization is not implemented in this build. |
| `resetTemporal` | PushButton | — | — | Disabled; no recurrent matte state exists in this build. |

### Tab 6 — Diagnostics

| Param | OFX type | Default | Description |
|---|---|---|---|
| `statusText` | String (read-only) | `See log for AI status (CPU only)` | Static hint only; current model/inference errors are in the log. |
| `logLevel` | Choice `Off`/`Errors`/`Info`/`Verbose` | **`Info`** | Writes the host capability dump and per-render summaries to the selected writable log. Verbose additionally traces host actions and property failures. |
| `failLoudly` | Boolean | false | Returns non-content pipeline errors to the host. Missing models/inference failures still follow safe fallback/pass-through behavior. |
| `dumpMatte` | — | — | Not implemented in this build. |

**Cache invalidation:** `model`, `quality`, `inputColorSpace`, and `processingResolution` are part of
the raw-matte cache key. Refinement and output controls (including processing mode, despeckle, bias,
expansion, feather, smoothing and matte inversion) do not invalidate raw inference, so the cached raw
matte can be reused when the same source pixels and matte source recur. There is no temporal state in
this build; `enable=false` is a pass-through fast path.

---

## 9. Bundle layout on Windows

```
C:\Program Files\Common Files\OFX\Plugins\
└── AiBgRemover.ofx.bundle\
    └── Contents\
        └── Win64\
            ├── AiBgRemover.ofx            # our DLL, renamed
            ├── onnxruntime.dll            # CPU, DML, or CUDA flavour — user's choice (V2)
            ├── DirectML.dll               # only with the DML flavour
            ├── (cudart64_*.dll, cublas*.dll, cudnn64_*.dll …)   # only with the CUDA flavour
            └── THIRD_PARTY_LICENSES.txt

%ProgramData%\AiBgRemover\
├── models\
│   ├── manifest.json
│   ├── birefnet_lite_512_fp16_stdops.onnx
│   ├── birefnet_lite_512_fp16_deformconv.onnx
│   └── small_matte_256_fp16.onnx
└── log.txt
```

Models live outside the bundle so that (a) `Program Files` write permission is never needed,
(b) several hosts/installs share one copy, and (c) updating a model does not mean reinstalling the
plugin. `OFX_PLUGIN_PATH` and an extra `AiBgRemover/models` folder next to the bundle are also
searched, in that order, before `%ProgramData%`.
