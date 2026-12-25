# AI Background Remover for DaVinci Resolve

An experimental Windows OpenFX plugin for making an AI-assisted selection inside
DaVinci Resolve. Draw a rough box around an object in the viewer and use more
boxes to add or remove areas. The selector uses the EfficientSAM-Ti ONNX models
on the CPU; it does **not** require GIMP, a guidance PNG, or a dedicated GPU.

This project removes backgrounds using a matte. It does **not** currently fill
in the background behind a removed object (inpainting), and it does not track
objects through a video.

> **Project status:** Experimental, not a polished installer. A Windows build has
> been used in Resolve, but behavior and stability have not been verified across
> all machines, hosts, footage or Resolve versions. Previously reported playback
> crashes have not been proven fixed. Back up your project and any installed
> plugin bundle, and try a disposable project before relying on it for work.

## What it can do

- **AI box selection:** draw up to 32 ordered add/remove box prompts in the
  Resolve viewer. EfficientSAM guesses a mask for each prompt. Boxes are prompts,
  not precise clipping boundaries.
- **Detail recovery:** an optional alternate-mask mode can recover some missed
  foliage or branches, but can also include unwanted sky or objects.
- **Viewer controls:** add, remove, undo, clear, stop drawing, and toggle detail
  recovery. The image is unchanged until an add box is drawn.
- **Other experimental modes:** manual brush corrections, guided selection,
  optional PNG guidance, a legacy automatic U2NetP matte, and a simple
  border-colour key. These are separate from the AI box workflow.

**Limitations:** Fine branches, hair, fences and similar details may be missed;
background can remain; a box may select the wrong subject. Results vary with the
image. There is no motion tracking or GPU inference. CPU processing can be slow,
especially on video or with several effect instances. Model input is limited to
at most 1024 pixels on the long edge before the result is upscaled. Check the
final render, project reload and proxy/full-resolution alignment yourself.

## Installation in the DaVinciPlugins workspace

This plugin (formerly `ObjectRemoverPlugin`) lives at `Plugins/BarryBgRemover/`.
Its original multi-folder source layout is preserved; `src/README.md` is a
placeholder for future sources, not a moved or rewritten source tree.
The CMake plugin target is `BarryBgRemover` (with `BarryBgRemoverCore`,
`BarryBgRemoverCoreTest`, and `BarryBgRemoverOfxTest`). The installed OFX
identity is intentionally unchanged by default: the binary/bundle base name is
`AiBgRemover`, and the permanent unique ID is `com.hirdesh1729.aibgremover`.
Existing Resolve projects therefore do not need to be migrated because of the
reorganization.

### 1. Prerequisites

- Windows x64 and DaVinci Resolve with OFX support.
- Visual Studio **2022** with *Desktop development with C++* and a Windows SDK.
- CMake **3.20 or newer**, `ctest`, and one OpenFX SDK checkout.
- Internet access only for the optional initial AI runtime/model downloads.

Close Resolve fully before installation. The SDK can be placed in `OpenFX/SDK`
at the workspace root, or supplied with `OFX_SDK_DIR` (the legacy
`OPENFX_SDK_DIR` spelling is also accepted).

From the workspace root in an **x64 Native Tools Command Prompt for VS 2022**:

```bat
cmake -S . -B build -G "Visual Studio 17 2022" -A x64 ^
  -DOFX_SDK_DIR="D:\path\to\openfx"
cmake --build build --config Release --parallel
ctest --test-dir build -C Release --output-on-failure
```

To build only this plugin standalone, use `cmake -S Plugins\BarryBgRemover`
with the same generator and SDK argument. The shared helper stages
`build/bundle/AiBgRemover.ofx.bundle` with `Contents/Info.plist`,
`Contents/Win64/AiBgRemover.ofx`, and `Contents/Win64/THIRD_PARTY_LICENSES.txt`.

### 2. Download the runtime and model files

From this plugin folder (`Plugins\BarryBgRemover`), run:

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup-ai.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup-selection.ps1
```

The first script installs a CPU ONNX Runtime (1.23.2) **and also downloads the
legacy U2NetP model**, even though U2NetP is not needed for AI box selection.
The second downloads the official EfficientSAM-Ti encoder and decoder (about
41 MB total). The scripts verify downloaded hashes and do not overwrite existing
files; an existing runtime is left unchanged and is not verified. Check the
scripts' output and stop if a download or hash check fails.

The U2NetP export's terms are **not yet confirmed for commercial use or
redistribution**. If you do not want it, instead install a compatible x64 CPU
ONNX Runtime 1.16+ yourself from the
[official ONNX Runtime releases](https://github.com/microsoft/onnxruntime/releases)
in `runtime\onnxruntime.dll`, retaining any required provider DLLs and license
notices, then run only `setup-selection.ps1`. The documented setup script uses
`onnxruntime-win-x64-1.23.2.zip`, SHA-256
`0b38df9af21834e41e73d602d90db5cb06dbd1ca618948b8f1d66d607ac9f3cd`.
Consult the release's own instructions and terms for the exact files required.

After setup, the box selector expects these files under this **plugin folder**,
not inside the plugin bundle:

```text
Plugins\BarryBgRemover\runtime\onnxruntime.dll
Plugins\BarryBgRemover\models\efficientsam_ti_encoder.onnx
Plugins\BarryBgRemover\models\efficientsam_ti_decoder.onnx
Plugins\BarryBgRemover\models\u2netp.onnx                 (optional legacy model)
```

`AIBGR_WORK_DIR` can override that asset folder at configure time. The compiled
plugin remembers the configured path. Keep that folder and the files there; if
you move it, rebuild and reinstall. Model and runtime binaries are not committed
to this repository.

### 3. Build, test and install

The workspace root `build-install.bat` builds all enabled plugins, runs CTest,
and installs every staged bundle. To build only BarryBgRemover, run from
`Plugins\BarryBgRemover` with Resolve closed:

```bat
build-install.bat
rem or build, test, and verify exports without installing:
tools\build-install.bat build
```

The ordinary `build` mode configures and builds the plugin, runs the automated
tests (`BarryBgRemoverCoreTest` and `BarryBgRemoverOfxTest`), verifies the
staged bundle and exports, and does **not** install. The automated tests do not
by themselves prove that your runtime/models or Resolve integration work. Stop
if any step fails.

Installing requires an **Administrator x64 Native Tools Command Prompt** and
Resolve completely closed. `tools\build-install.bat` installs
`AiBgRemover.ofx.bundle` under `C:\Program Files\Common Files\OFX\Plugins`,
replacing any existing bundle of the same name (back it up first), and attempts
to refresh Resolve's OFX plugin cache. Start Resolve only after the script
succeeds.

To override the binary/bundle base name from `AiBgRemover` to `BarryBgRemover`,
pass `-DOFX_PLUGIN_NAME=BarryBgRemover` at configure time (remove any previous
`AiBgRemover.ofx.bundle` first so Resolve does not see two bundles sharing
`com.hirdesh1729.aibgremover`).

## Use the AI box selector

1. In a new test project, place a clip or image on the Edit page. Add **AI
   Background Remover** from **Effects → OpenFX → AI Matting** to the clip.
2. Select the clip/effect and enable **Open FX Overlay** in the viewer. A new
   effect starts in **Ready**, with the source unchanged.
3. Click **ADD BOX** and drag a loose rectangle around the subject. Releasing
   the first add box activates AI box selection. Allow time for CPU inference.
4. Draw more **ADD BOX** prompts to union selections, or **REMOVE BOX** prompts
   to subtract them. The order matters. **UNDO** removes the last action;
   **CLEAR** removes all saved actions; **OFF** stops drawing but doesn't turn
   off the effect. Boxes disappear on release.
5. Try **DETAIL ON** if details are missing, and turn it off if it makes the
   mask worse. Inspect **Matte Only** or **Foreground Only** in the Inspector
   and check the final output.

If the toolbar is not visible, ensure the effect is selected and Open FX Overlay
is enabled, then try zooming out or fitting the image. Inspector controls are
also available. Clearing all boxes returns box mode to the unchanged image.
See [the AI box guide](docs/08-ai-box-selection.md) for further detail.

## Troubleshooting and updates

- **Plugin missing:** make sure the build/install succeeded, Resolve was closed,
  and the bundle is in the OFX Plugins folder. Restart Resolve. See the
  [Windows guide](docs/05-build-install-test-windows.md).
- **Image remains unchanged after a box:** confirm the effect is enabled and the
  runtime and both model files exist at the workspace paths above. Box mode
  passes the source through if loading or inference fails rather than silently
  applying the legacy colour key. Read `log.txt` in the checkout; after
  installing missing files use **Retry AI Load** or restart Resolve. Fallback
  log locations include `%ProgramData%\AiBgRemover\log.txt` and
  `%LOCALAPPDATA%\AiBgRemover\log.txt`.
- **Output is inaccurate:** try a different loose box, add/remove prompts, or
  toggle detail recovery. None of these guarantees a correct matte.
- **Update an existing checkout:** back up projects and the installed bundle,
  close Resolve, pull the intended branch using `git pull --ff-only`, then
  rebuild and reinstall. Test old projects: the `AIBGR4` box format is not
  readable by older plugin builds, and defaults in old projects may differ.
- **Remove the plugin:** close Resolve and use `tools\build-install.bat uninstall`
  from an Administrator command prompt. This removes the installed bundle; it
  does not delete your checkout, model files, or runtime.

## Licenses and commercial use

The repository currently has **no top-level project LICENSE file**. Individual
source files contain MIT SPDX headers, but that is not a substitute for a clear
project-wide license and copyright review. The repository being public does not
by itself grant everyone permission to use or redistribute the whole project.
The owner should select a project license before presenting it as open source.

Third-party components have their own terms. The official
[EfficientSAM repository](https://github.com/yformer/EfficientSAM) is Apache-2.0,
a permissive license that allows commercial use subject to its conditions.
Review the precise ONNX weights, provenance, notices and any applicable training
or data terms for your distribution. ONNX Runtime and the OpenFX SDK have their
own license obligations, and the compiled plugin includes `stb_image`. The
optional legacy U2NetP export has unresolved weights licensing; do not assume
its code license automatically clears those weights. No BRIA model is used by
the current box selector.

See [third-party notices](packaging/THIRD_PARTY_LICENSES.txt) and the upstream
licenses. Before selling or distributing a binary, review rights for **every**
component and model, include required notices, and consider professional legal
advice. This README is not legal advice or a grant of rights.

## More documentation

- [AI box selection and limitations](docs/08-ai-box-selection.md)
- [Experimental viewer brush](docs/07-viewer-brush.md)
- [Windows build, installation and diagnostics](docs/05-build-install-test-windows.md)
- [Documentation index](docs/README.md)
