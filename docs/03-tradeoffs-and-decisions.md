# 03 — Trade-offs and Decision Records

> **Historical design notes:** several recommendations below describe an earlier BiRefNet/GPU/temporal
> plan and are not implemented. The current workflow is CPU EfficientSAM-Ti box selection with optional
> legacy U2NetP/key modes. Use the root README and `docs/02-architecture.md` §1.1 for current status.

Each record states the decision, the alternatives, and the reason. Where a decision was **provisional
pending a measurement on your hardware**, it says so — this document is not a report of current runtime
selection or performance.

---

## D1 — Inference runtime: ONNX Runtime, loaded dynamically

**Current implementation.** The plugin resolves the ONNX Runtime **C API** at run time and does not
link against `onnxruntime.lib`. Only CPU inference is implemented; DirectML, CUDA and provider
fallback are not active.

**Original plan.** Resolve the C API with `LoadLibraryW` + `OrtGetApiBase` + `GetApi`, then bring up
execution providers in the order **CPU → DirectML → CUDA**, with automatic probing and a fallback
chain, so the same `.ofx` would work with any ORT flavour.

**Alternatives considered.**

| Option | Why rejected |
|---|---|
| LibTorch | ~2 GB of DLLs, no meaningful advantage for inference, painful MSVC/CMake integration |
| DirectML directly (`DirectML.h`) | Locks us to DX12 only, no CPU fallback, we'd hand-write every conv/matmul graph. ORT already does this |
| OpenVINO | NVIDIA support is poor; Intel-oriented |
| TensorRT EP | Best raw speed on NVIDIA, but requires TensorRT + CUDA + cuDNN, builds engine caches per GPU, and is far too heavy for a 4 GB laptop card that is also driving Resolve |
| WinML EP | Genuinely promising on Win11 (no redistributable DLLs), but prebuilt availability is unverified (V8). Kept as a possible later EP, not a foundation |
| Static link against `onnxruntime.lib` | One binary per ORT flavour; a missing/mismatched DLL makes Resolve fail to load the plugin at all, with a confusing error. Unacceptable |

**Why dynamic loading is the right call, concretely** (verified in the ORT headers — see doc 01 §5.3):

- CUDA must be added through `OrtApi::SessionOptionsAppendExecutionProvider_CUDA[_V2]` — function
  pointers *inside the API table*. They are always resolvable and return an error status when that
  build has no CUDA. **That error status is our fallback trigger** — no `#ifdef`, no separate build.
- DML must be added through a *separate exported symbol* (`OrtSessionOptionsAppendExecutionProvider_DML`,
  or `OrtDmlApi::SessionOptionsAppendExecutionProvider_DML1` via `GetExecutionProviderApi("DML", …)`).
  Neither is reachable through the generic `SessionOptionsAppendExecutionProvider(provider_name, …)`,
  whose documented name list excludes both CUDA and DML. Only `GetProcAddress` finds it.
- Net effect: **the user chooses GPU vs CPU by which `onnxruntime.dll` they install, not by which
  plugin build they download.**

**Cost of this decision.** We hand-write ~300 lines of loader/RAII glue and mirror a handful of ORT
structs. That is cheap against the deployment flexibility, and it is fully unit-testable with a stub
DLL (which is how I will verify it here, without a GPU).

---

## D2 — Which ORT flavour to standardise on first (historical, superseded)

The current setup script downloads CPU ONNX Runtime **1.23.2**; no DirectML or CUDA provider is
implemented. The proposal below was not carried out and is retained only as design history.

**Original proposal (provisional, pending V2 + the Phase 4 benchmark).** Ship against **CPU ORT
1.31.1** first to prove the whole pipeline end-to-end with the fewest moving parts; then enable
**DirectML**; then evaluate **CUDA** only if DML is too slow for your workflow.

**Honest comparison — what I can state as fact vs. what must be measured:**

| | CPU (`win-x64`, 82.9 MB) | DirectML (`win-x64`, ORT **1.24.4**) | CUDA (`gpu_cuda13`, 309.1 MB) |
|---|---|---|---|
| **Fact** | Zero extra dependencies. Always works. | No CUDA/cuDNN install. Works on any DX12 GPU. | Fastest on NVIDIA. |
| **Fact** | Latest ORT (1.31.1). | **Frozen at 1.24.4** (Mar 2026); Microsoft labels it "sustained engineering" and points new projects at WinML. No prebuilt DML past 1.24.4 on GitHub or PyPI. | ORT ≥ 1.27 GPU builds default to **CUDA 13.0**; CUDA 12.8 builds also exist. Both require **cuDNN 9.x**. cuDNN 8 ↔ 9 are not ABI compatible. |
| **Fact** | — | DML has **no `DeformConv` kernel** in ORT. | CUDA **does** have `DeformConv` (`core/providers/cuda/nn/deform_conv.cu`). |
| **Fact** | — | — | `OrtCUDAProviderOptionsV2` exposes **`gpu_mem_limit`** and **`arena_extend_strategy`**. DML has no comparable hard cap. On 4 GB this is the difference between "runs" and "takes the display driver down". |
| **Fact** | — | — | CUDA route needs `cudart64_*`, `cublas64_*`, `cublasLt64_*`, `cudnn64_*`, `cufft64_*`, `curand64_*`, `nvrtc64_*`, `libnvJitLink-*` → realistically **1.5–3 GB** unless the user installs the toolkit system-wide. |
| **Fact** | Your driver (610.88) reports **CUDA 13.3 UMD**, so a CUDA-13.0-built ORT will load. RTX 2050 is Ampere sm_86 — fully supported. | | |
| **Must be measured (V13)** | Latency at 384/512/768 on your i5-11400H | Latency + first-run shader-compile stall + VRAM on your 2050 | Latency + VRAM with `gpu_mem_limit` at 1.5/2/2.5 GB |

**Trade-off summary.** DirectML = smallest install, newest-free ORT is 1.24.4, no memory cap, needs
the std-op model export. CUDA = biggest install, newest ORT, hard memory cap, native `DeformConv`,
likely fastest. CPU = guaranteed to work, and with a small model it may be good enough for stills.

Because the loader is dynamic (D1), **this is not a one-way door** — we can support all three in the
same binary and let the benchmark decide the *default*, not the *capability*.

---

## D3 — Segmentation model (historical proposal; superseded)

The shortlist below belongs to the earlier automatic-model plan, not the current workflow. The primary
path is CPU EfficientSAM-Ti box selection; legacy U2NetP segmentation and the colour key remain
optional alternatives. See the root README and doc 02 §1.1 for what is present in this checkout.

**Original proposal.** **BiRefNet_lite** as the quality default. A small (~5–26 MB) portrait/general
matting net as the fast/low-VRAM option. Full BiRefNet offered only as an opt-in "high-end GPU"
preset. ViTMatte as an optional stage-2 detail refiner in a late phase.

| Candidate | Quality | Speed on 4 GB | VRAM | Auto subject? | License | Verdict |
|---|---|---|---|---|---|---|
| **BiRefNet_lite** | Excellent (SOTA-class dichotomous seg) | Moderate | ~1.5–2.5 GB at 512² FP16 *(to be measured)* | ✅ | Code MIT; specific weight terms need confirmation | Primary in the earlier plan |
| BiRefNet (full) | Best | Slow | ~973 MB FP32 / 490 MB FP16 weights + large activations at 1024² | ✅ | Code MIT; specific weight terms need confirmation | Opt-in only in the earlier plan |
| **RVM** | Very good, and *temporally recurrent* — exactly what we want | Fast | Low | ✅ | **GPL-3.0** | ❌ **Rejected on license.** Copyleft would force the whole plugin open. Also unmaintained since 2024. |
| **MODNet** | Good on portraits, weak on arbitrary objects | Very fast | ~100 MB | ✅ | Code Apache-2.0; **weights disputed** (Apache-2.0 per README vs CC BY-NC-SA per a downstream project) — V10 | Candidate for the fast slot *if* the weight license resolves to Apache-2.0. Fine for your personal use either way. |
| **PP-MattingV2 / PP-HumanMatting** | Good on humans, limited on objects | Very fast | Very low | ✅ | **Apache-2.0** | Strong candidate for the fast slot; needs a Paddle→ONNX export |
| **SAM 2** | Excellent masks | Slow | Hiera backbone + video memory bank; tight on 4 GB | ❌ **needs prompt points/boxes** | Apache-2.0 | ❌ Not a primary engine: it answers "segment *this*", not "what is *the* subject". Would need a detector in front of it (e.g. RT-DETR), doubling the model budget. Keep for a later click-to-pick mode. |
| **ViTMatte** | Best-in-class *edge* quality | Moderate | Moderate | ❌ **needs a trimap** | MIT | ⚠️ Not a primary engine. Excellent as **stage 2**: derive a trimap from the stage-1 alpha and let ViTMatte resolve hair. Optional, Phase 7. |
| U²-Net / IS-Net (DIS) | Good | Fast | Low | ✅ | Code Apache-2.0; weights to verify (V11) | Fallback candidate |
| RMBG-1.4 / 2.0 (BRIA) | Excellent | Fast | Low | ✅ | **Non-commercial** | ❌ Rejected |

**The trap this decision must handle (doc 01 §6.2).** BiRefNet's decoder uses deformable convolution.
ORT has `DeformConv` kernels for **CPU and CUDA but not DML**. Widely-shared "standard-op" exports
decompose it into `Gather`/`MatMul`, which runs everywhere — but a publicly measured stock
decomposition at 1024² cost **6.5 s and 10.5 GB peak memory on CPU**, versus 2.4 s for a better
re-export at 0.999 mask IoU. On your 16 GB machine a 10.5 GB peak is a crash, not a slowdown.

**So:** we ship/select the export variant to match the chosen EP —
`*_deformconv.onnx` for CUDA/CPU, `*_stdops.onnx` for DML — and we **verify the actual peak memory
of any candidate export before adopting it** (Phase 2 task, `tools/probe_model.py`). We do not adopt
a model file on the strength of a Hugging Face page.

---

## D4 — Inference resolution: run small, refine big (historical proposal)

This earlier plan specified a 512-pixel working resolution and full guided filter. The guided filter
was not implemented; the current legacy automatic/key path uses lightweight edge-aware upsampling,
while EfficientSAM box selection has its own 1024-pixel long-edge cap and U2NetP uses fixed 320×320
input. Current controls are scoped in doc 02 §8 and the root README.

**Original proposal.** Default matte resolution **512** on the long edge (presets 256/384/512/768/1024),
then recover fine detail at full resolution with a **guided filter** using the original frame as guide
(arch §5). `Detail Refinement` was proposed to expose the strength.

**Alternatives.**

| Option | Cost | Verdict |
|---|---|---|
| Always 1024² | ~4× the compute and activation memory of 512². Public CPU measurement: 10.5 GB peak. On 4 GB VRAM alongside Resolve this will OOM. | ❌ as a default; keep as the `Maximum` preset for stills |
| 512² + bicubic upscale only | Soft, plastic edges; hair becomes a fuzzy blob | ❌ |
| 512² + **guided filter** from full-res guide | O(N), separable box filters, ~ms on 6 cores, **zero VRAM**. Recovers hair/fur that exists in the guide | ✅ |
| Tiled full-res inference | Seam artifacts, 4–9× cost, still 4 GB-bound | ❌ |
| Two-model cascade (small net → ViTMatte with derived trimap) | Best edges, 2× models, 2× VRAM | ⚠️ Optional late phase |

This is the decision that makes the project viable on your specific GPU. It trades a modest amount of
absolute segmentation accuracy for a large amount of *usable* accuracy at 1/4 the memory.

---

## D5 — Temporal consistency (historical proposal; not implemented)

The current descriptor declares `sequentialRender=0` and `frameVarying=0`; temporal controls are
disabled and no temporal matte state exists. The following is the earlier proposal only.

**Original proposal.** OFX `SequentialRender = 2` + read `SequentialRenderStatus` + motion-adaptive EMA
on the matte, with a hard validity rule set (arch §6).

| Option | Verdict |
|---|---|
| RVM recurrent inference | Best answer technically, **GPL-3.0**. ❌ |
| Optical-flow warp of the previous matte | Costs more than the segmentation itself; flow models are another 100 MB+ and another failure mode. ❌ |
| SAM 2 video memory bank | Solves it properly, but inherits SAM 2's prompt requirement and VRAM cost. ❌ for v1 |
| **Motion-adaptive EMA gated on `SequentialRenderStatus`** | ~150 lines, no extra model, no extra VRAM, provably correct when the host is *not* sequential (state resets → plain per-frame result). Does not smear under fast motion because the weight collapses with measured frame difference. | ✅ |
| Fetch frame *t−1* from the source clip and re-run inference | Doubles decode + inference cost, and breaks `isIdentity`/caching assumptions. ❌ |

**Limitation stated up front:** an EMA is a stabiliser, not a tracker. It reduces flicker; it will not
make a fast-moving subject perfectly stable, and at high `temporalStrength` it can ghost on hard cuts.
`motionSensitivity` exists precisely to let you trade that off. I will not claim broadcast-grade
temporal coherence from this.

---

## D6 — Build system: own CMake, SDK by path, no package manager

**Decision.** Standalone CMake project. `-DOPENFX_SDK_DIR=D:/DavinciCoding/OpenFX/openfx`.
**No Conan, no vcpkg, no `add_subdirectory()` of the SDK.** ONNX Runtime is *not* a CMake dependency
at all (D1).

> **Amended by D10.** This decision originally also said "compile `Support/Library/*.cpp` into our own
> `OfxSupport` static target". That clause is withdrawn: the plugin uses the raw OFX C API and its own
> thin helper layer in `plugin/`, so **no SDK source file is compiled at all**. `OPENFX_SDK_DIR` is
> now used for its `include/` directory and nothing else. Everything else in D6 stands, and the
> amendment strictly reduces what the build depends on.

**Evidence this is safe** (doc 01 §4.2): `Support/Library/CMakeLists.txt` has no Conan reference and
no expat dependency; the top-level SDK CMake only requires `opengl_system`/`cimg`/`spdlog` when
`BUILD_EXAMPLE_PLUGINS=ON`; `HostSupport` links `expat::expat` publicly, so `add_subdirectory()`
would drag in a dependency we do not want.

**Benefits.** Your existing SDK checkout is never modified (you asked for that). No network or
package manager needed to build. Works with plain `cmake -G "Visual Studio 18 2026" -A x64` or
`Ninja` + `cl.exe`.

**Cost.** We re-implement ~30 lines of what `add_ofx_plugin()` does (the `.ofx` suffix, hidden
visibility, bundle install layout). Trivial, and it removes a Conan coupling.

**Language standard: C++20.** The current CMake target requires C++20. MSVC 19.51 is expected to
support it, but this checkout has not been built with MSVC; Windows compatibility remains unverified.
The SDK's `cxx_std_17` is a minimum, not a requirement to use C++17. The original fallback proposal
was C++17 if a Windows incompatibility appears.

---

## D7 — Deviations from your inspector spec, and why

Your brief lists the inspector contents twice (§2 "Background Removal Options" and §4 "OFX Inspector
UI") and the two lists overlap and conflict. I resolved them towards §4, with four deviations:

| # | Your brief | Implemented as | Reason |
|---|---|---|---|
| 1 | §2: "Foreground Only / Background Only / Matte Preview" as separate options; §4: an **Output** group with "Composite / Foreground Only / Background Only / Matte Only" | A **single Choice** `outputMode` with those four values | Four independent booleans can be simultaneously true, which has no meaning. One choice covers exactly the same states and cannot be put in an invalid combination. |
| 2 | §2: "Refine Edges" + §4: "Detail Refinement" | `detailRefinement` remains a 0–100 control for legacy automatic/key upsampling; box selection uses its own edge-aware upsampler | The control is explicitly scoped in the Inspector help; it does not claim to alter EfficientSAM box output. |
| 3 | §4 Performance: "Processing Resolution" and §4 Background Removal: "Segmentation Quality" | Both are retained for the legacy automatic/key path: quality sets its long-edge cap and processing resolution applies a further cap. EfficientSAM box selection has its own 1024-pixel cap; U2NetP uses a fixed 320×320 network input. | Distinct controls for the legacy path; the box path's model limits are documented separately. |
| 4 | No temporal or diagnostics group | **Diagnostics** is active. Temporal controls/IDs are preserved but disabled; no stabilizer is implemented. | Missing-model/error reporting is active. Temporal stabilization remains deferred and is not represented as a working feature. |

Also: §2's "Auto Remove Background" is `enable`, and "Foreground Smoothing" is `edgeSmoothing`.
The original mapping table is historical; current controls and unsupported features are listed in
`docs/02-architecture.md` §8 and described in the root README.

---

## D8 — Where the AI would run relative to OFX's GPU render suite (historical proposal)

**Current status:** GPU providers are not implemented; this section is design reasoning for possible
future work, not a statement that the plugin uses a GPU.

**Original decision.** Ignore `ofxGPURender.h` / the CUDA-Metal-OpenCL render suites entirely. If GPU
inference is added, the proposal is to run it *inside* ONNX Runtime.

**Reason.** The OFX GPU render suite hands the plugin a CUDA stream / Metal queue / OpenCL context
from the host and expects the plugin to produce pixels on it. Whether Resolve 21.1 Free exposes the
CUDA render suite to third-party plugins is **unverified** (V7), and even if it does, our heavy work
is a neural net that ONNX Runtime already schedules on the GPU. Interfacing ORT's allocator with a
host-supplied CUDA stream is a substantial project (ORT `OrtMemoryInfo` with a device pointer +
`CreateTensorWithDataAsOrtValue`) with a real chance of destabilising Resolve.

**Deferred, not dismissed.** Once the plugin is stable and if V7 shows the CUDA render suite is
available, a zero-copy path (Resolve's GPU frame → ORT CUDA tensor → back) is a genuine Phase 9
optimisation that would remove two full-frame PCIe copies per frame. It is explicitly out of scope
for v1.

---

## D9 — Failure behaviour: degrade safely (current implementation)

The earlier proposal described every missing dependency as pass-through with a live status message.
The current implementation is mode-specific and the Inspector status is a static hint, not a live
model report:

| Failure or mode | Current behavior |
|---|---|
| Ready mode or no valid AI add box | Pass-through; neither AI nor the colour key runs. |
| U2NetP/runtime fails to load in legacy automatic mode | Log the failure and use the built-in colour-key matte. |
| U2NetP inference fails for a frame | Log the failure and pass that source frame through. |
| EfficientSAM/runtime/model fails to load or infer in box mode | Log the failure and pass the source frame through; no key fallback. |
| Non-content pipeline error | Returned to the host only when `Return Pipeline Errors to Host` is enabled. |

Exceptions are caught at the L1 boundary; no C++ exception is intentionally allowed to cross into the
host. The log, not the read-only Inspector status label, is the source for current diagnostics.

**Reason.** A plugin that throws or segfaults inside Resolve can take down the host. The intended
policy is to recover visibly and preserve the source where possible; the concrete fallback/pass-through
branches above reflect the current code rather than the older generic plan.

---

## D10 — Raw OFX C API, not the SDK's C++ support library

**Decision.** Implement the plugin against the **raw OFX C API**: export `OfxGetNumberOfPlugins` and
`OfxGetPlugin`, hand-write `pluginMain`'s action dispatch, and put our own thin helpers in `plugin/`
(`HostBridge`, `Props`, `ParamDefs`, `ParamValues`, `OfxImageAdapter`). **Compile no file from
`Support/Library`.** This supersedes the `OfxSupport` static target clause of D6.

**Evidence.**

1. `docs/reference/OpenFX_Resolve_From_Scratch.pdf` is a tested record of the raw route working on the
   *exact* target machine — Windows 11, Resolve 21, MSVC, static CRT. It loads, it exposes a
   parameter, and it renders. The support library has no equivalent record for Resolve Free 21.
2. `Support/Library` is roughly 10k lines of C++ we would link but not control, and it throws
   `OFX::Exception` types across the host boundary — the opposite of D9.
3. `Support/HostSupport` links `expat::expat` publicly. Building any part of the SDK's CMake tree
   therefore drags in a public XML dependency for a test host we do not need.
4. The support library's own `setSequentialRender(bool)` writes `int(v)`, so it can only ever express
   0 or 1. D5 needs the value **2** ("best rendered sequentially, still correct if not",
   `ofxImageEffect.h:887`), which requires writing the property directly.

**Cost.** We re-implement what `mDeclarePluginActions` and `OFX::ImageEffect` give for free: property
getters/setters, the action switch, clip and image handles. That is `plugin/HostBridge.cpp` and
`plugin/BgRemoverPlugin.cpp` — about 1200 lines, all of it code we would otherwise have to read anyway
to debug host interactions.

**Consequences we honour by hand** (each one is a place the support library would have protected us,
so each is called out in the code that implements it):

| Rule | Where it is honoured |
|---|---|
| `CreateInstance` / `DestroyInstance` return `kOfxStatOK`, **never** `kOfxStatReplyDefault` | `pluginMain` in `BgRemoverPlugin.cpp` |
| `setHost` only stores the pointer; no OFX call happens there | `OfxEntry.cpp` → `HostBridge::storeHost` |
| Suites are fetched on `kOfxActionLoad`, not before | `HostBridge::acquireSuites` |
| No C++ exception reaches the host | `try`/`catch(...)` around the whole of `pluginMain` |
| Render actions use `paramGetValueAtTime`, never `paramGetValue` (`ofxParam.h:1128`) | `ParamReader` only exposes the `AtTime` form |
| `rowBytes` may be negative | `OfxImageInfo::pixelAddress` uses `ptrdiff_t` |
| `paramDefine`'s third out-param is a **property set**, not a param handle (`ofxParam.h:1055`) | `Definer::define` in `ParamDefs.cpp` |

The first of these is not a style preference. The field guide records that answering `CreateInstance`
with `kOfxStatReplyDefault` makes Resolve Free report *"No parameter is exposed to user or OFX Plugin
[id] is not available"*, cycle create/destroy about 120 times, and never call `Render` at all.

**Rejected alternative.** Using the support library and accepting the expat dependency plus the
exception-boundary mismatch. It would have saved the ~1200 lines above, but it would have put an
untested-in-Resolve-21 code path between us and the one behaviour the guide proves works.

---

## D11 — `backgroundTransparency` means "how transparent the background becomes"

**Decision.** `backgroundTransparency` ∈ [0,1] is the transparency the removed background is given,
so the alpha handed to background pixels in Composite mode is `bgRetain = 1 - backgroundTransparency`.
**The default is 1.0** (background fully removed). 0.0 leaves the frame untouched.

Consequences, all pinned by tests in `tests/test_compositor.cpp`:

- `isPassThrough()` is true for Composite when `backgroundTransparency <= 0`, not when it is `>= 1`.
- **Background Only ignores the control entirely** and writes `A = 1 - matte`. It is a preview of what
  was removed; scaling it by `bgRetain` would make it an empty frame at the default setting, which
  would look like a broken control.
- Foreground Only and Matte Only ignore it too.

**Why this is recorded as a decision.** The first implementation had the polarity the other way round,
with a default of 0.0. Under `bgRetain = 1 - t` that default made Composite write `A = a + 1·(1-a) = 1`
with the source RGB — an exact pass-through. **A freshly installed plugin would have done nothing at
all**, and every unit test that constructed a `PipelineSettings` would have exercised the fast path
instead of the pipeline. It was caught by `tests/test_compositor.cpp` asserting the default rather than
assuming it, which is the reason that assertion exists.

The direction also matches the convention artists already know from chroma keyers: raising the
tolerance-style control removes *more*, and the inspector hint for `fallbackKeyTolerance` is written to
match ("raise it if too much background survives").

A non-finite value from a broken keyframe falls back to **1.0**, not 0.0 — a NaN should still do the
plugin's job rather than silently disable it. `PipelineSettings::sanitise()` replaces non-finite values
*before* clamping, because `std::min`/`std::max` fold a NaN into whichever bound they compare against
and the fallback would otherwise never run.

---

## D12 — Tolerate any OpenFX SDK vintage; never depend on `OfxExport`

**Decision.** The plugin builds against whatever `include/` directory `OPENFX_SDK_DIR` points at,
with no minimum version. Four optional symbols are guarded with `#ifdef`, and the two exported entry
points are declared through a project-local macro rather than the SDK's `OfxExport`.

**Why this is a decision and not just a bug fix.** `main` is not a release. The newest tag is
`OFX_Release_1_4_TAG` and there is also an `OFX_Release_2_0_BRANCH`, so any given checkout sits at an
unpredictable point in a moving range — and the project's own reference guide was written against
whatever the author happened to have. Pinning a minimum version would have meant asking the user to
re-clone an SDK that already works for them, to fix a problem that is entirely on our side of the
interface.

**Evidence.** Building the tree unmodified against `OFX_Release_1_4_TAG` failed with
`kOfxStatUnlicensed: undeclared identifier`. A symbol-set diff between what the code uses and what
1.4 declares found exactly eight names absent, of which four are referenced as identifiers rather
than as strings or comments:

| Symbol | Since | Degradation when absent |
|---|---|---|
| `kOfxParamTypeStrChoice` | 1.5 | Model Selection uses an index Choice; adding or removing a model file can re-point a saved project |
| `kOfxParamHostPropSupportsStrChoice` | 1.5 | as above — the capability is reported as unsupported |
| `kOfxParamHostPropSupportsStrChoiceAnimation` | 1.5 | as above |
| `kOfxImageEffectPropThumbnailRender` | 1.5 | a render is never recognised as a thumbnail render, so thumbnails cost a full inference |
| `kOfxStatUnlicensed` | after 1.4 | one entry missing from a diagnostic name table; no behavioural effect |

The other four (`OfxSetHost`, `OfxImageEffectPropCudaRenderSupported`,
`OfxImageEffectPropCudaStreamSupported`) appear only inside comments and string literals, so they
cost nothing. The CUDA capability strings were already spelled out locally under D8 for an unrelated
reason, which turned out to be what kept them portable.

**The part that was not a compile error.** `ofxCore.h` gates `__declspec(dllexport)` on a platform
macro, and the spelling changed on 2025-11-14 from `defined(WIN32) || defined(WIN64)` to
`defined(_WIN32)`. MSVC defines `_WIN32` itself but not `WIN32`; CMake injects `/DWIN32` for MSVC.
So an older SDK builds and exports correctly **under CMake only**, and fails silently under any other
build system — an empty export table, which Resolve reports as a plugin containing no plugins, with
no error and nothing in the log. Under `-fvisibility=hidden` on Linux the same gap drops the symbols
from the dynamic table, which is how the 1.4 build here exposed it. Depending on a build system's
implicit `/D` for the plugin's entire ABI is not acceptable, so `plugin/OfxEntry.cpp` owns the export
declaration and uses compiler-defined macros only.

**Rejected alternative.** `#ifdef`-guarding on the SDK's own `OfxExport` and adding `/DWIN32` to the
MSVC flags in `CMakeLists.txt`. It would have worked, but it keeps the ABI dependent on a flag we
control in exactly one of the build systems that might build this project, and it leaves the failure
mode silent for anyone who builds differently.

**Consequences, hand-honoured.**
- `cmake/OpenFXSDK.cmake` reports the detected feature set *and* which `OfxExport` guard the SDK
  uses, so an empty export table in some other project can be diagnosed from the configure banner.
- `tools/build-install.bat` treats a missing or decorated export as a **hard build failure**, not an
  eyeball check. The dependents list stays advisory, because Phase 3 legitimately adds
  `onnxruntime.dll` to it.
- **Current Linux check:** GCC 12.2 built this checkout against OpenFX headers downloaded from
  `main`; CTest passed 2/2 (143 core and 22 fake-host tests), including an AddressSanitizer + UBSan
  run, and the module exported both required entry points. `OFX_Release_1_4_TAG`, MSVC, Windows
  loading and Resolve were not tested in this run.
- `CMakeLists.txt` previously carried a comment asserting that hidden visibility was safe *because*
  `OfxExport` supplies `visibility("default")`. That claim was only true for post-2025 SDKs and has
  been replaced.
- When a future SDK adds a symbol we want, guard it the same way and add it to the table above.
  A hard `#error` on an old SDK is the wrong default: degrading a slider is better than refusing to
  build.
