# 05 — Windows Build, Install, Model Acquisition, and Test Recipe

**Current implementation:** the primary workflow is experimental EfficientSAM-Ti box selection on
CPU (rough add/remove prompts), with optional alternate-mask detail recovery. Legacy automatic U2NetP
CPU segmentation and a border-colour key remain available. Manual viewer brush and PNG guidance are
also present. Edge-aware matte upsampling, speck removal/largest-component selection, matte expansion,
feathering, and edge-aware smoothing are implemented; they are spatial refinements, not a dedicated
hair-matting model. GPU execution and temporal stabilization remain unavailable.

This is a matte/compositing effect, **not inpainting**: it does not reconstruct pixels behind a
removed object, and it does not track selections across frames. Box toolbar/detail behavior and recent
stability changes still need validation in Windows DaVinci Resolve. Previously reported playback
crashes are not proven fixed. Use a disposable project and back up projects, logs and the installed
bundle before testing.

> **For end users:** use the platform package instructions in [`packaging/INSTALL.md`](../packaging/INSTALL.md).
> This document is maintainer/developer build and validation guidance; installing a published package
> should not require Git, Visual Studio, CMake, or C++ tools. The packaging workflow is configured,
> but Windows/macOS package builds and target Resolve behavior have not yet been verified, and no
> verified public release package is available from this branch.

## Quick start

Close Resolve completely. From an x64 Native Tools Command Prompt, in the plugin checkout:

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup-runtime.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup-selection.ps1
tools\build-install.bat build
```

The runtime script downloads the Microsoft CPU ONNX Runtime 1.23.2 archive (~78 MB) and verifies its
SHA-256. The selection script downloads the official EfficientSAM-Ti encoder and decoder (~41 MB)
and verifies both model hashes. Existing files are not overwritten; an existing runtime is left
unchanged and is not checksum-verified. Downloading requires internet; rendering is offline.

To install the **optional legacy U2NetP model**, run `tools\setup-ai.ps1`. That script also ensures
the runtime is installed. U2NetP runs at a fixed 320×320 input and is not required for the box
workflow. Its exported weights' licensing terms remain unresolved; do not redistribute or use them
commercially unless you have independently cleared the rights.

The scripts place assets in the checkout:

```text
<checkout>\runtime\onnxruntime.dll
<checkout>\models\efficientsam_ti_encoder.onnx
<checkout>\models\efficientsam_ti_decoder.onnx
<checkout>\models\u2netp.onnx              (optional legacy model)
```

The supplied `build-install.bat` sets the workspace to its checkout directory. Manual CMake builds
should also set `-DAIBGR_WORK_DIR="<checkout path>"` if you need to override that default. Moving the
checkout after building requires a rebuild/reinstall. Model/runtime binaries are not committed.

With Resolve still closed, install from an **Administrator** command prompt:

```bat
tools\build-install.bat
```

The script builds, tests, stages and checks the bundle exports before installing. It replaces a
same-named bundle, so back it up first. Then open a disposable Resolve project, add the effect, enable
Open FX Overlay, and draw an **ADD BOX** around a subject. Use add/remove prompts, Matte Only, and the
refinement controls to inspect the result. Missing box models or inference errors pass the source
through and are recorded in the log. Check `log.txt` in the checkout, `%ProgramData%\AiBgRemover`, or
`%LOCALAPPDATA%\AiBgRemover`.

A successful unit/fake-host test run does not validate Resolve playback, proxy/full-resolution
alignment, saving/reopening projects, multiple effect instances, or final exports. Test those manually
before relying on the plugin.

## Packaged releases (maintainer status)

The GitHub Actions workflow at `.github/workflows/build-ofx-packages.yml` is configured to build:

- `AiBgRemover-Setup-Windows-x64.exe` with Inno Setup;
- `AiBgRemover-Linux-x86_64.tar.gz` with the user-level install helper; and
- `AiBgRemover-macOS-universal.zip` with the universal Intel/Apple Silicon bundle.

Each package includes installation guidance and the plugin license notices. Runtime and model files
are downloaded separately, after the user reviews and accepts the model notice. A successful tagged
workflow creates a **draft** GitHub Release with the packages attached; a maintainer must validate and
publish it. The current branch has not yet produced those platform artifacts, and Windows/macOS
package builds, model downloads, and in-Resolve behavior remain unverified. End-user steps are in
[`packaging/INSTALL.md`](../packaging/INSTALL.md) and the root [README](../README.md).

## Provenance and licensing

The project source is licensed under the MIT License in the root [`LICENSE`](../LICENSE). The ONNX
Runtime C API header and license are included under `third_party/onnxruntime` (MIT), and the runtime
setup script retains notices from Microsoft's release. EfficientSAM's repository is Apache-2.0, but
verify the precise ONNX weights and applicable notices before distribution. The optional U2NetP model
is published by [rembg](https://github.com/danielgatis/rembg); the
[U-2-Net source repository](https://github.com/xuebinqin/U-2-Net) being Apache-2.0 does not establish
licensing of those particular exported weights or training data. A checksum is not a license grant.

## Older detailed build notes

The sections below are historical planning notes. Where they conflict with the quick start above,
the quick start and current implementation take precedence.

## 1. Prerequisites

| Component | Expected on your machine | Needed for |
|---|---|---|
| Visual Studio Build Tools 2026 (18.10.3), MSVC 19.51.36260 | ✅ per your report | compiling |
| Windows SDK 10.0.26100.0 | ✅ | compiling |
| CMake 4.4.3 | ✅ | configuring |
| OpenFX SDK at `D:\DavinciCoding\OpenFX\openfx` | ✅ | `include/`, `Support/include/`, `Support/Library/*.cpp` |
| **ONNX Runtime** (see §4) | ❓ to install | run time only — *not* a build dependency |
| **CUDA Toolkit 13.x + cuDNN 9.x** | ❓ unknown | only if you choose the CUDA EP |
| **Model files** (see §5) | ❓ to download | run time |

No Conan. No vcpkg. No Python required to build (Python is only for `tools/*.py`).

The plugin does **not** link against `onnxruntime.lib`. It resolves the ORT C API at run time using the vendored header; the build needs no separately installed ONNX Runtime libraries. This is deliberate — see doc 03 §D1.

---

## 2. Configure and build

From a **x64 Native Tools Command Prompt for VS 2026** (or any shell where `cl.exe` is on `PATH`):

```bat
cd /d D:\AI-Effects\ObjectRemoverPlugin

cmake -S . -B build -G "Visual Studio 18 2026" -A x64 ^
      -DOPENFX_SDK_DIR="D:/DavinciCoding/OpenFX/openfx" ^
      -DCMAKE_BUILD_TYPE=RelWithDebInfo

cmake --build build --config RelWithDebInfo --parallel 12
```

Ninja equivalent (faster iteration):

```bat
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo ^
      -DOPENFX_SDK_DIR="D:/DavinciCoding/OpenFX/openfx"
cmake --build build --parallel 12
```

CMake options:

| Option | Default | Meaning |
|---|---|---|
| `OPENFX_SDK_DIR` | *(required)* | Root of your OpenFX checkout — the folder containing `include/` and `Support/` |
| `OFX_PLUGIN_ID_PREFIX` | `net.local` | Vendor prefix for the OFX unique ID (V3). **Set this once, before the first Resolve test — changing it later orphans saved projects.** |
| `OFX_PLUGIN_NAME` | `AiBgRemover` | Bundle/binary name |
| `BUILD_TESTS` | `ON` | Build the unit-test executable |
| `BUILD_HOST_HARNESS` | `OFF` | Build the headless OFX host (needs expat) |
| `BUILD_BENCH` | `OFF` | Build `bench.exe` (needs ONNX Runtime at *run* time only) |
| `OFX_CXX_STANDARD` | `20` | `20` or `17`; falls back cleanly (doc 03 §D6) |
| `OFX_SANITIZERS` | `OFF` | Enable ASan/UBSan for the test build |

Build outputs land in `build/`. The install step assembles the bundle:

```bat
cmake --install build --config RelWithDebInfo --prefix build\bundle
```

producing

```
build\bundle\AiBgRemover.ofx.bundle\Contents\Win64\AiBgRemover.ofx
```

### Verify the binary before installing

Do this every time, from an **x64 Native Tools Command Prompt**. A wrong export table is the single
most common reason an OFX plugin silently does not appear, and it is invisible from inside Resolve.

```bat
set OFX=build\bundle\AiBgRemover.ofx.bundle\Contents\Win64\AiBgRemover.ofx

dumpbin /exports %OFX% | findstr /i "Ofx"
dumpbin /dependents %OFX%
```

**`/exports` must show exactly these two names, spelled plainly:**

```
OfxGetNumberOfPlugins
OfxGetPlugin
```

Three things to check, all of which have bitten real plugins:

- **No leading underscore and no `@n` suffix.** `_OfxGetPlugin@4` means the definition did not match
  the `extern "C"` declaration in `ofxCore.h`, so the host cannot find it by name. Resolve will load
  the binary and then report that it contains no plugins.
- **`OfxGetNumberOfPlugins`, not `OfxGetPluginIDs`.** The former is the current OFX 1.x entry point
  (`ofxCore.h:650`); the latter is from a much older API revision and Resolve does not look for it.
- **`OfxSetHost` is deliberately absent.** It is an optional export added in 2020 (`ofxCore.h:661`).
  A host that finds it calls it first and treats a `kOfxStatFailed` return as *"skip this plugin
  silently"*. The configuration known to work in Resolve Free 21.1 exports only the two functions
  above and receives the host pointer through `OfxPlugin::setHost` instead. See doc 03 §D10. If you
  ever add it, return `kOfxStatOK` unconditionally.

**`/dependents` should list `KERNEL32.dll` and nothing else**, because the build links the MSVC
runtime statically (`OFX_STATIC_CRT=ON`). If you see `VCRUNTIME140.dll`, `MSVCP140.dll` or
`api-ms-win-crt-*.dll`, the static-CRT property did not apply — the plugin will then fail to load on
any machine without the matching redistributable, which presents as "works on my machine, missing in
Resolve". Fix it before chasing anything else:

```bat
cmake -S . -B build -DOFX_STATIC_CRT=ON
```

Both checks are also worth re-running after any change to `plugin/OfxEntry.cpp`, since that is the
only translation unit defining an exported symbol.

`tools/build-install.bat` performs the export check for you and **fails the build** if either name
is missing or decorated, rather than leaving it to be eyeballed.

### Which version of the OpenFX SDK you have

`main` is not a release. The newest tagged release is `OFX_Release_1_4_TAG`, and the repository also
carries an `OFX_Release_2_0_BRANCH`, so a checkout can be anything in between. The configure banner
reports what it found:

```
-- OpenFX SDK features: ThumbnailRender=1 SequentialRender=1 StrChoice=1 StatUnlicensed=1
-- OpenFX SDK OfxExport guard: _WIN32 (current)
```

Nothing here needs a specific vintage. Four symbols are optional and guarded with `#ifdef`, so an
older checkout compiles and simply loses the corresponding convenience:

| Symbol | OFX version | What is lost without it |
|---|---|---|
| `kOfxParamTypeStrChoice`, `kOfxParamHostPropSupportsStrChoice[Animation]` | 1.5 | Model Selection falls back to an index Choice, so adding or removing a model file can re-point a saved project |
| `kOfxImageEffectPropThumbnailRender` | 1.5 | A render is never recognised as a thumbnail render, so thumbnails cost a full inference instead of taking the fast path |
| `kOfxStatUnlicensed` | after 1.4 | One entry missing from a diagnostic name table |

The current Linux build used headers downloaded from the OpenFX repository's `main` branch. This run
did not test `OFX_Release_1_4_TAG`; see §6 for the exact build and test results.

**One thing that is not version-tolerant by accident.** `ofxCore.h` only marks the entry points
`__declspec(dllexport)` when a platform macro it recognises is set, and which macro that is changed
on 2025-11-14:

```c
/* SDKs up to 2025-11-14 */   #if defined(WIN32) || defined(WIN64)
/* SDKs after that */          #if defined(_WIN32)
```

MSVC defines `_WIN32` itself but **not** `WIN32` — that one is injected by the build system. CMake
happens to pass `/DWIN32` for MSVC, so a CMake build against an older SDK usually gets away with it.
Any other build does not, and the result is a `.ofx` with an empty export table: Resolve loads the
binary and reports that it contains no plugins, with no error anywhere. On Linux the same omission
drops the symbols out of the dynamic table under `-fvisibility=hidden`.

So `plugin/OfxEntry.cpp` does not use `OfxExport` at all. It declares the two entry points through
its own macro, built from compiler-defined macros only:

```cpp
#if defined(_WIN32) || defined(_WIN64)
#define AIBGR_OFX_ENTRY extern "C" __declspec(dllexport)
#else
#define AIBGR_OFX_ENTRY extern "C" __attribute__((visibility("default")))
#endif
```

This was found by building against the 1.4 headers: the exports vanished from the resulting binary
until the macro was introduced. Keep it.

---

## 3. Install into DaVinci Resolve

1. **Quit Resolve completely** (it scans the OFX folder only at launch).
2. Copy the whole `AiBgRemover.ofx.bundle` folder — not just the `.ofx` file — into:
   ```
   C:\Program Files\Common Files\OFX\Plugins\
   ```
   Administrator permission is required. Create the `Plugins` folder if it does not exist.
3. For the current box workflow, use `tools\setup-runtime.ps1` and
   `tools\setup-selection.ps1` (§4–5). Use `tools\setup-ai.ps1` only if you also want the optional
   legacy U2NetP model.
4. Start Resolve → **Effects → OpenFX → AI Matting → AI Background Remover**.
5. Confirm it is listed and enabled in **Preferences → System → Video Plugins**.

**If it does not appear:**

```powershell
# Force Resolve to rebuild its plugin list
$sup = "$env:APPDATA\Blackmagic Design\DaVinci Resolve\Support"
Rename-Item "$sup\OFXPluginCacheV2.xml" "OFXPluginCacheV2.xml.old" -ErrorAction SilentlyContinue
```

Then check, in order: (a) is it the `.ofx.bundle` *folder* in the right place, (b) does `dumpbin`
show the two undecorated exports and only `KERNEL32.dll` as a dependent (§2), (c) is the plugin
enabled in Video Plugins, (d) does
the selected `log.txt` show a load attempt (see the log-location note below). Also note that `OFX_PLUGIN_PATH`,
if set on your system, is searched *before* the default folder — check it is not shadowing anything.

**If Resolve hangs at "Loading Video Plugins":** rename the `Plugins` folder to `Plugins.orig`,
restart to confirm Resolve is healthy, then re-add plugins one at a time. Our plugin is designed to
pass through rather than fail (doc 03 §D9), but this is the recovery path if anything goes wrong.

---

## 4–5. Runtime and model acquisition

For the current box workflow, use `tools\setup-runtime.ps1` and `tools\setup-selection.ps1`. The
optional `tools\setup-ai.ps1` additionally installs legacy U2NetP. GPU execution providers and other
models discussed in older planning documents are **not implemented** in this build.

## 6. Running the tests

### 6.1 Unit tests — working now

No GPU, no ONNX Runtime, no Resolve, no network needed:

```bat
ctest --test-dir build -C RelWithDebInfo --output-on-failure

:: or run the binary directly; an argument filters by substring
build\aibgr_tests.exe
build\aibgr_tests.exe premultiply
```

**Verified for this checkout in this sandbox:** GCC 12.2/Linux built the plugin and both test targets
against OpenFX SDK headers; `aibgr_tests` passed **143 tests**, `aibgr_ofx_tests` passed **22 tests**,
and CTest passed **2/2**. The same two targets passed with AddressSanitizer + UBSan enabled. The Linux
`.ofx` export table contained both required OFX entry points. This does not establish MSVC
compatibility, Windows model loading, real-model inference, or behavior inside Resolve.

A separate `-O2` microbenchmark of `MatteRefinement::smooth` on 1920×1080 synthetic mattes compared
a full 3×3 alpha-boundary scan with the current cardinal-first check and diagonal fallback; both use
the same 3×3 RGB-guided bilateral kernel at detected boundaries. Across five timed runs after two
warm-ups, the sparse silhouette case improved from **37.7 ms to 26.3 ms (1.43×)**; a dense-boundary
case improved from **191.9 ms to 158.7 ms (1.21×)**. This isolates one refinement operation and
excludes inference, compositing, Resolve and host I/O; it is not an end-to-end playback claim.

```bat
cmake -S . -B build-asan -DCMAKE_BUILD_TYPE=Debug -DOFX_SANITIZERS=ON ^
      -DOPENFX_SDK_DIR="D:/DavinciCoding/OpenFX/openfx"
cmake --build build-asan --target aibgr_tests
ctest --test-dir build-asan --output-on-failure
```

`OFX_SANITIZERS` is GCC/Clang only. On MSVC use `/fsanitize=address` by hand, or
`_CrtSetDbgFlag(_CRTDBG_ALLOC_MEM_DF | _CRTDBG_LEAK_CHECK_DF)` in a Debug build.

`aibgr_ofx_tests` adds a minimal fake OFX host covering descriptor thread-safety, synchronous
parameter notifications, render/purge paths, and concurrent scratch access. This does not simulate
all Resolve behavior and does not replace the Windows/Resolve retest.

What the suites cover, mapped to the acceptance criteria in §9 of the brief:

| Suite | Criterion it protects |
|---|---|
| `test_pixel_convert` | RGBA and all four bit depths; Byte/Short are integers, not floats |
| `test_premultiply` | "No unintended black backgrounds"; zero-alpha recovers as black, not as a bright halo |
| `test_colorspace` | **"No colour shifts"** — display-referred is an exact no-op, and the transform never reaches the output |
| `test_float_image`, `test_matte` | "Avoid per-frame allocations"; grow-only capacity is asserted across a 50-frame loop |
| `test_matte_refinement` | Components/despeckle, largest-subject filtering, expansion/contraction, feathering, guide-edge protection and diagonal-boundary smoothing |
| `test_resize` | "Preserve fine detail"; bicubic stays inside [0,1] on a step edge, area downscale conserves the mean |
| `test_compositor` | Correct alpha in all four output modes; pass-through output is bit-identical |
| `test_placeholder_matte` | "Correct behaviour when models are unavailable" |
| `test_pipeline` | End-to-end: disabled = exact copy, thumbnails never run the model, abort cancels, a failing model degrades to pass-through and still succeeds, odd and non-square resolutions |
| `test_pipeline_settings` | Defaults actually do the job; NaN and infinity survive `sanitise()` |

### 6.2 Standalone tools not built

The separate standalone host that dynamically loads the `.ofx` and an inference benchmark are not
present, so the commands below are aspirational and do not run. The repository does have
`aibgr_ofx_tests`, a fake-host test target with 22 checks; it links the plugin sources into the test
executable and does not load or exercise the built `.ofx` module inside Resolve.

```bat
:: headless OFX host harness (Phase 2 follow-up): loads the real .ofx, feeds synthetic frames
build\hostharness\ofx_harness.exe --plugin build\AiBgRemover.ofx --case passthrough_float

:: inference benchmark (Phase 3): needs onnxruntime.dll plus a model
build\bench\bench.exe --model "%ProgramData%\AiBgRemover\models\birefnet_lite_512.onnx" ^
                      --eps cpu,dml,cuda --res 384,512,768,1024 --frames 20 --report bench.md
```

The SDK's `HostSupport` test host is not part of this build; a standalone dynamic host would need a
separate implementation and dependency review. The current fake-host tests are useful for targeted
stability behavior, but they do not prove that Resolve can load the binary or execute a full frame.

---

## 7. Manual Resolve test matrix

These are **tests to perform**, not claims about results. Use a disposable project and stop if
Resolve crashes; share the plugin log and Resolve crash report.

1. With runtime and EfficientSAM files installed, select **AI box selection**, draw an add box, inspect
   Matte Only, and verify add/remove, undo, clear, detail recovery, and saved project state.
2. If the optional U2NetP model is installed, select it under the legacy automatic model control and
   confirm the log reports `AI loaded`; otherwise verify the built-in colour-key path separately.
3. In box mode, adjust despeckle, largest-subject mode, matte bias, expansion, feather, smoothing,
   invert, and output mode. The legacy automatic matte resolution and upsampling-detail controls are
   scoped to the automatic/key path; test those separately with the optional U2NetP model or colour
   key. Check that Clear Cache and same-frame refinement do not change the selected subject.
4. Test scrubbing, playback, two effect instances and a short export, watching for crashes or stalls.
5. Test missing/corrupt box model and runtime files with Resolve closed; confirm safe pass-through and
   explanatory logs. Reopen the project and confirm saved prompts and existing colour-key instances.

CPU speed, visual quality, hair detail, playback stability and every Windows-specific behavior are
not established by Linux tests. The one-frame raw-matte cache is implemented; GPU and temporal
controls remain unavailable and are disabled in the Inspector.

---

## 8. Things that will bite, pre-emptively noted

1. **Missing `__declspec(dllexport)` on the two `Ofx*` entry points** → plugin does not appear, no
   error, no crash, nothing in the log. Always `dumpbin /exports` and `dumpbin /dependents` first
   (§2). Do not export `OfxSetHost`: a host that finds it treats a `kOfxStatFailed` return as "skip
   this plugin silently" (docs/03, D10). The project guards against this class of failure with its
   own export macro instead of the SDK's `OfxExport` — see "Which version of the OpenFX SDK you
   have" in §2 for why.
2. **`LNK2038: mismatch detected for RuntimeLibrary`** → one target was compiled `/MT` and another
   `/MD`. MSVC stamps the runtime choice into every object file and refuses to link a mix.
   `MSVC_RUNTIME_LIBRARY` is a **per-target** property whose default is `/MD`, so setting it on the
   plugin and the core library still leaves every other target — the test executable, and anything
   added later — silently on `/MD`. This project sets `CMAKE_MSVC_RUNTIME_LIBRARY` **once, before any
   target is created** (it is read at target-creation time and is not retroactive), and asserts at
   configure time that every target resolved to the same value. Do not reintroduce a per-target
   `set_property`. If the error appears after pulling this fix, the build directory still holds
   objects compiled under the old flags — delete it and re-run.
3. **`.ofx` is a renamed DLL** — the CMake target must set `SUFFIX ".ofx"` and `PREFIX ""`, or Resolve
   will not find it.
4. **Bundle layout** must be `<Name>.ofx.bundle/Contents/Win64/<Name>.ofx`. A loose `.ofx` is ignored.
5. **AI runtime path** — the plugin loads the DLL from the configured checkout's `runtime` folder.
6. **GPU providers** — not implemented yet; this version uses CPU only.
7. **Per-instance resources** — each effect instance creates its own CPU inference session.
8. **Antivirus / SmartScreen** on an unsigned DLL in `Program Files` can silently block the load.
   Code-signing is out of scope here but worth knowing.
9. **Resolve auto-disables a plugin that crashed at startup** and records it in
   `OFXPluginCacheV2.xml`. After any crash, check that file.
10. **`Half` bit depth** — do not assume `kOfxBitDepthHalf` never arrives. Resolve does use it.
11. **Premultiplication differs by page/context** (V14). The `premultiplyOutput` escape hatch exists
    for exactly this; use it to diagnose rather than rebuild.
