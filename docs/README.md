# AI Background Remover — OFX Plugin for DaVinci Resolve

**Current status:** the main workflow is experimental EfficientSAM-Ti CPU box selection; optional
legacy U2NetP CPU segmentation and the built-in colour key remain available. Manual brush/PNG
corrections and spatial matte refinement are implemented. GPU execution and temporal stabilization
are not available. The latest Linux build and tests pass, but Windows/MSVC and macOS package builds
and the recent Resolve behavior still need platform validation; previously reported playback crashes
are not proven fixed. No verified public package release is available from this branch. End-user
instructions are in the root [README](../README.md) and [package guide](../packaging/INSTALL.md);
[doc 05](05-build-install-test-windows.md) is developer/build guidance.

## Experimental in-Resolve AI box selection

New instances start with the source image unchanged. Drag a loose AI add box to select;
optional **DETAIL ON** tries to recover more foliage, but can retain unwanted background.
See [08-ai-box-selection.md](08-ai-box-selection.md) for setup, controls and limitations.
The new detail recovery and labelled toolbar still require Windows/Resolve validation.

## Experimental in-Resolve viewer brush

Experimental viewer tools support direct keep/remove painting and a simple guided colour/edge
classifier, without GIMP or a PNG. The classifier is not GIMP/GEGL foreground selection, and neither
tool performs motion tracking. The current overlay and guided workflow have not yet been validated in
Windows Resolve. See [07-viewer-brush.md](07-viewer-brush.md).

## Painted guidance PNG (optional alternative)

Optional full-frame transparent PNG corrections can force specific pixels to be kept (green) or
removed (red) on top of the AI or colour key. This is manual painting, **not GIMP's matting
algorithm**, and it does not track moving objects. See the [step-by-step guide](06-guidance-mask.md).

## Current controls and log location

For legacy automatic segmentation, select **U2NetP (AI, CPU)** under **Automatic Model (legacy)**
after installing the optional U2NetP model and restarting Resolve. It is fixed at 320×320. The main
AI box workflow uses EfficientSAM-Ti instead, at up to 1024 pixels on the long edge. Existing effects
may retain the colour-key model choice and need to be changed manually. Matte Bias, invert and output
controls apply to the matte; Background Colour Tolerance/Softness affect only the colour key. Current
spatial refinements include edge-aware upsampling, despeckle/largest-component filtering, expansion,
feathering and edge-aware smoothing. The one-frame raw matte cache helps when refining the same
source image. GPU and temporal controls are disabled because those backends are not implemented.

A source build configured with a checkout workspace writes `log.txt` there. Packaged builds use the
per-user `AiBgRemover` data folder: `%LOCALAPPDATA%\AiBgRemover` on Windows,
`${XDG_DATA_HOME:-$HOME/.local/share}/AiBgRemover` on Linux, and
`~/Library/Application Support/AiBgRemover` on macOS. The Windows plugin has `%ProgramData%` as a
fallback when its preferred log folder is unavailable. The Inspector status is a static hint, not a
live load status; read the log for model/inference errors. See the [package guide](../packaging/INSTALL.md).

## Stability update

The current build no longer writes diagnostic parameters from render or on every setting change;
read-only status and log-path labels are descriptor defaults, not live status displays. It declares
instance-safe rendering, disables host frame threading, and guards reusable scratch against cache
purges and overlapping renders. A fake OFX host tests these paths; it is not a substitute for
Resolve. See the Windows guide's stability retest before using this build on a real project.

## Documents

The planning documents below include historical proposals; the Windows guide and the current
status above take precedence over proposed features and acquisition paths.

| Doc | What it answers |
|---|---|
| [01-research-and-findings.md](01-research-and-findings.md) | Historical research and open questions. Its old model/GPU proposals are not the current workflow; check the root README and the current-status sections first. |
| [02-architecture.md](02-architecture.md) | Historical target architecture plus §1.1's description of what is actually implemented; proposed modules are not necessarily present in this checkout. |
| [03-tradeoffs-and-decisions.md](03-tradeoffs-and-decisions.md) | Historical decision records **D1–D11**. In particular, old BiRefNet/GPU/temporal proposals do not describe the current EfficientSAM-Ti CPU workflow. |
| [04-implementation-plan.md](04-implementation-plan.md) | Historical phased plan, with the current Linux build/test result and explicit notes for features and host checks that remain unimplemented or unvalidated. |
| [05-build-install-test-windows.md](05-build-install-test-windows.md) | Maintainer/developer Windows build and install guidance, Linux verification evidence, package-workflow status, and Resolve tests still to perform. |
| [../packaging/INSTALL.md](../packaging/INSTALL.md) | End-user installation steps for the Windows installer and Linux/macOS archives; no development tools required. |
| [reference/OpenFX_Resolve_From_Scratch.pdf](reference/OpenFX_Resolve_From_Scratch.pdf) | Your own tested field guide: a third-party raw-C-API OFX plugin loading, exposing a parameter and rendering in Resolve Free 21 on Windows 11. **D10 rests on this document**, and its two Resolve-specific gotchas are honoured in code. |

Also in the repository, outside `docs/`: `packaging/THIRD_PARTY_LICENSES.txt`, which states precisely
which third-party components are redistributed at each phase — including the fact that the NVIDIA
CUDA/cuDNN DLLs the CUDA build needs are **not** open source and are not cleared for redistribution.

## Historical design proposals (not current feature status)

1. **Runtime:** ONNX Runtime, loaded *dynamically at run time* (`LoadLibraryW` + `OrtGetApiBase`), with CPU support implemented. GPU execution providers remain future work.
2. **Model (historical proposal):** BiRefNet_lite's code is MIT-licensed, but the terms for the
   particular published weights still require verification; the model was not adopted in this build.
   RVM was rejected in the earlier plan; SAM 2 requires interactive prompts; MODNet's *weights* may
   be CC BY-NC-SA despite Apache-2.0 code. Details in doc 03 §D3 and doc 01 §6.
3. **Quality approach (historical proposal):** run inference at a modest matte resolution, then
   transfer edge placement back to the full-resolution source. This build uses a lightweight
   edge-aware joint upsampler; a full guided filter is not implemented.
4. **Temporal stability (not implemented):** the plugin does not request sequential rendering and
   reads `kOfxImageEffectPropSequentialRenderStatus` only for diagnostics. It does not apply a
   motion-aware EMA; the temporal controls are disabled. See the deferred status in doc 04 Phase 6.
5. **Raw OFX C API, not the SDK's C++ support library** (doc 03 §D10). Your field guide proves that
   route works on the exact target machine; the support library is untested there, throws across the
   host boundary, and drags in a public expat dependency through `HostSupport`.
6. **Honesty about testing:** the algorithmic layers are genuinely built and unit-tested here. The OFX
   layer compiles and its export table is verified with `nm -D`. **MSVC compilation and DirectML/CUDA
   execution cannot be tested in this sandbox.** The user observed a prior build in Resolve; the
   current stability fix remains unverified there. Doc 04 tags every task 🟢 sandbox-verifiable /
   🟡 Windows-only / 🔴 Resolve-only.

## Verification register

The full V1–V14 list in [doc 01 §7](01-research-and-findings.md) records the original project
questions. Several entries about BiRefNet, GPU providers and earlier phases are superseded by the
current CPU EfficientSAM-Ti workflow; treat that register as historical, not a release checklist.

**Previously observed, not revalidated by this Linux build:**

- **V1 — Does Resolve Free 21.1 load third-party OFX plugins?** The project owner reported an earlier
  successful load, and the field guide records it. This does not verify the current plugin revision.

**Still requires Windows/Resolve validation:**

- Current plugin load, host capabilities, model loading, viewer overlay and box prompts.
- Playback, scrubbing, proxy/full-resolution alignment, multiple instances, project save/reopen and
  export stability. Previously reported crashes are not proven fixed.

**Release questions that remain:**

- **CPU runtime/model assets:** setup paths and checksums are documented; real inference was not
  exercised in the Linux build. Confirm the exact EfficientSAM ONNX weights' provenance and terms
  before distributing them. U2NetP export weight terms are unresolved and it is optional.
- **Plugin identity:** defaults are `com.hirdesh1729.aibgremover`, `AI Background Remover`, and
  `AI Matting`; inspect before release. The unique ID should not be changed after projects use it.
- **Repository naming:** `ObjectRemoverPlugin` may imply inpainting, which this project does not do.
  This is a naming decision, not a scope expansion.

GPU execution, temporal stabilization and true inpainting are outside the current implementation.

## Building it yourself

Windows, from an **x64 Native Tools Command Prompt for VS 2026**, with Resolve completely closed:

```bat
cmake -S . -B build -G "Visual Studio 18 2026" -A x64 ^
      -DOPENFX_SDK_DIR="D:/DavinciCoding/OpenFX/openfx"
cmake --build build --config Release --parallel
ctest --test-dir build -C Release --output-on-failure
cmake --install build --config Release --prefix build\bundle
```

Then verify the binary before installing it, and follow
[doc 05](05-build-install-test-windows.md) for the install steps and the `dumpbin` checks. Two rules
from your field guide that are easy to forget: run as **administrator** (Program Files), and **close
Resolve completely** first (a loaded `.ofx` is file-locked).
