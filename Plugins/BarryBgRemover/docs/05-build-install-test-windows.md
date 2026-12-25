# 05 — Windows Build, Install, and Test Guide

**Current status:** BarryBgRemover (formerly `ObjectRemoverPlugin`) is an
experimental Windows x64 OFX plugin. A previous Windows build produced renders
in Resolve, but the current workspace layout and the newer painted-guidance
features still need validation on your machine. Previously reported playback
crashes are not proven fixed. Back up your projects, logs, and installed bundle
before testing in a disposable project.

For the experimental viewer brush, see [07-viewer-brush.md](07-viewer-brush.md).
The optional external PNG workflow is described in
[06-guidance-mask.md](06-guidance-mask.md).

## Quick start: workspace build

Close Resolve completely. From the workspace root, open an
**x64 Native Tools Command Prompt for Visual Studio 2022**:

```bat
cd /d C:\path\to\workspace
powershell -NoProfile -ExecutionPolicy Bypass -File Plugins\BarryBgRemover\tools\setup-ai.ps1
cmake -S . -B build -G "Visual Studio 17 2022" -A x64 ^
  -DOFX_SDK_DIR="C:\path\to\openfx"
cmake --build build --config Release --parallel
ctest --test-dir build -C Release --output-on-failure
```

Replace the two example paths with your actual locations. If the SDK is already
in `OpenFX/SDK`, omit `-DOFX_SDK_DIR`. The legacy `-DOPENFX_SDK_DIR` spelling
and the `OFX_SDK_DIR` / `OPENFX_SDK_DIR` environment variables are also
accepted. To explicitly select `BarryBgRemover`, pass
`-DBARRY_ENABLED_PLUGINS="BarryBgRemover"` (the legacy names
`ObjectRemoverPlugin`, `BarryRemoveBg`, and `AiBgRemover` are accepted as
aliases).

The setup script downloads the optional legacy U2NetP model (about 5 MB) and
Microsoft CPU ONNX Runtime ZIP (about 78 MB), verifies their SHA-256 hashes, and
installs them under `Plugins/BarryBgRemover/models` and `runtime`. It does not
overwrite an existing model; an existing runtime DLL is left untouched and is
not verified by the script. Internet access is needed only for these initial
downloads. The box-selection models are installed separately with
`tools\setup-selection.ps1`.

Run the following **in an Administrator command prompt**, still with Resolve
closed:

```bat
cd /d C:\path\to\workspace
build-install.bat
```

The root script configures, builds Release, runs CTest, and copies every staged
`.ofx.bundle` to `%CommonProgramFiles%\OFX\Plugins`. Set `OFX_PLUGIN_DIR` to use
a different destination. Restart Resolve completely after installation.

## Standalone BarryBgRemover build

From the plugin folder in an x64 Native Tools Command Prompt for VS 2022:

```bat
cd /d C:\path\to\workspace\Plugins\BarryBgRemover
cmake -S . -B build -G "Visual Studio 17 2022" -A x64 ^
  -DOFX_SDK_DIR="C:\path\to\openfx"
cmake --build build --config Release --parallel
ctest --test-dir build -C Release --output-on-failure
```

`build-install.bat` in this folder is the one-command standalone build/test/
install entry point. The original advanced entry point remains available:

```bat
rem Build, test, and verify without installing:
tools\build-install.bat build
rem Build, test, verify, and install:
tools\build-install.bat
rem Remove the installed bundle:
tools\build-install.bat uninstall
```

The advanced script also checks the OFX exports and retains Resolve cache
handling. All of these commands require x64; use the VS 2022 generator rather
than an older Visual Studio generator.

## Prerequisites

| Component | Requirement | Needed for |
|---|---|---|
| Visual Studio 2022 | Desktop development with C++, MSVC, and a Windows SDK | compiling |
| CMake | 3.20 or newer, with `ctest` on `PATH` | configuring and testing |
| OpenFX SDK | `include/ofxImageEffect.h` and `include/ofxCore.h`; full SDK also has `Support/` | plugin headers |
| ONNX Runtime | compatible x64 CPU runtime, installed separately | optional AI inference at run time |
| Model files | the models for the workflow you use | optional AI inference at run time |

No Conan, vcpkg, Python, or separately linked `onnxruntime.lib` is required to
build. The plugin resolves the ONNX Runtime C API at run time using the vendored
header. Model and runtime binaries are deliberately not committed to Git.

## CMake options

| Option | Default | Meaning |
|---|---|---|
| `OFX_SDK_DIR` | workspace `OpenFX/SDK` fallback | OpenFX SDK root |
| `OPENFX_SDK_DIR` | alias | legacy spelling accepted by the shared lookup |
| `OFX_PLUGIN_ID_PREFIX` | `com.hirdesh1729` | permanent OFX vendor prefix |
| `OFX_PLUGIN_NAME` | `AiBgRemover` | binary and bundle base name |
| `BARRYBGREMOVER_BUILD_TESTS` | `ON` | build the unit and fake-host tests |
| `BUILD_TESTS` | `ON` | legacy alias to disable tests |
| `OFX_CXX_STANDARD` | `17` | C++ language level; the workspace default is C++17 |
| `OFX_STATIC_CRT` | `ON` | use the static MSVC runtime |
| `OFX_SANITIZERS` | `OFF` | GCC/Clang ASan/UBSan for tests |
| `AIBGR_WORK_DIR` | this plugin folder | AI assets and preferred `log.txt` location |

The historical `BUILD_HOST_HARNESS` and `BUILD_BENCH` options are not part of
this workspace build. The CMake plugin target is `BarryBgRemover`, and the test
targets are `BarryBgRemoverCoreTest` and `BarryBgRemoverOfxTest`.

## Bundle and install layout

The shared `barry_add_plugin()` helper stages this tree during the build:

```text
build/bundle/AiBgRemover.ofx.bundle/
  Contents/Info.plist
  Contents/Win64/AiBgRemover.ofx
  Contents/Win64/THIRD_PARTY_LICENSES.txt
```

The binary and bundle default to `AiBgRemover`, the permanent OFX unique ID
remains `com.hirdesh1729.aibgremover`, the label is `AI Background Remover`, and
the grouping is `AI Matting`. This keeps existing saved Resolve projects and
installed bundles compatible.

If you need a CMake install rule in addition to the staged build tree, use the
shared helper's default install root:

```bat
cmake --install build --config Release --prefix build
```

That produces `build/bundle/AiBgRemover.ofx.bundle`. The older
`cmake/BundleLayout.cmake` compatibility module instead preserves the original
`cmake --install ... --prefix <dir>` behavior, installing
`<dir>/AiBgRemover.ofx.bundle`; current builds should use the shared helper.

## Verify the binary before installing

From an x64 Native Tools Command Prompt:

```bat
set OFX=build\bundle\AiBgRemover.ofx.bundle\Contents\Win64\AiBgRemover.ofx
dumpbin /exports %OFX% | findstr /i "Ofx"
dumpbin /dependents %OFX%
```

The export table must contain the plain, undecorated names
`OfxGetNumberOfPlugins` and `OfxGetPlugin`, without a leading underscore or an
`@n` suffix. `OfxSetHost` is intentionally not required. With the static MSVC
runtime, the dependent DLL list should contain `KERNEL32.dll` and no
`VCRUNTIME140.dll`, `MSVCP140.dll`, or `api-ms-win-crt-*.dll` dependency.
ONNX Runtime is loaded dynamically and is not a link dependency.

`tools\build-install.bat` performs the export check automatically and stops
before installation if either required name is missing or decorated.

## Install into DaVinci Resolve

1. Quit Resolve completely; it scans OFX plugins at launch and a loaded `.ofx`
   is file-locked.
2. Run an Administrator install script, or copy the **whole**
   `AiBgRemover.ofx.bundle` folder to
   `C:\Program Files\Common Files\OFX\Plugins`.
3. Install the runtime and model files needed by your chosen workflow in the
   plugin folder, or set `AIBGR_WORK_DIR` to their location when configuring.
4. Start Resolve and test in a new disposable project. Use **Effects → OpenFX →
   AI Matting → AI Background Remover**.
5. For a missing plugin, check the bundle path, exports, dependencies, and log;
   restart Resolve after changing files.

The preferred log is `Plugins/BarryBgRemover/log.txt` under the workspace by
default. If it cannot be written, the plugin tries
`%ProgramData%\AiBgRemover\log.txt`, then `%LOCALAPPDATA%\AiBgRemover\log.txt`.
The installer preserves an existing bundle log before replacement.

## Tests

Run all current tests with:

```bat
ctest --test-dir build -C Release --output-on-failure
```

The core test (`BarryBgRemoverCoreTest`) does not need the AI runtime, models,
GPU, or Resolve. The fake-OFX host test (`BarryBgRemoverOfxTest`) exercises
descriptor and render paths but does not replace a real Resolve test. With a
Visual Studio multi-configuration generator, test executables are under
`build\Release` (or another selected configuration directory), not at the
legacy unprefixed executable paths.

Linux validation of this workspace does not establish MSVC, Windows, or Resolve
compatibility. In particular, CPU inference speed, visual quality, playback
stability, and Windows-specific behavior must be checked on your machine.

## Manual Resolve test matrix

Use a disposable project and stop if Resolve crashes; share the plugin log and
Resolve crash report.

1. With the required AI files installed, select the AI workflow, draw a loose
   add box, and inspect **Matte Only** and the final render.
2. Adjust matte bias/output mode and compare the AI result with the colour-key
   fallback. Background Colour Tolerance and Softness apply to the colour key,
   not to AI inference.
3. Test scrubbing, playback, two effect instances, and a short export, watching
   for crashes or stalls.
4. Test a missing or corrupt model/runtime separately with Resolve closed before
   changing files; confirm the documented fallback and explanatory log.
5. Reopen the project and check that selections and settings persist.

CPU speed, visual quality, hair detail, playback stability, and every
Windows-specific behavior remain Windows/Resolve verification items.

## Troubleshooting

- **Plugin missing:** confirm the complete bundle is in the OFX Plugins folder,
  Resolve was closed during installation, and the binary exports both required
  entry points.
- **Resolve hangs while loading plugins:** temporarily rename the OFX `Plugins`
  folder, restart to confirm Resolve is healthy, then add plugins one at a time.
- **Resolve auto-disabled the plugin:** inspect
  `%APPDATA%\Blackmagic Design\DaVinci Resolve\Support\OFXPluginCacheV2.xml` and
  the plugin log.
- **Runtime/model not found:** check `AIBGR_WORK_DIR`, the paths printed by the
  setup scripts, and the selected log location; restart Resolve after installing
  missing files.
- **`LNK2038` runtime mismatch:** use a clean build directory and ensure all
  targets use the same `CMAKE_MSVC_RUNTIME_LIBRARY` policy.

See the [documentation index](README.md) for the current feature status and the
historical design records.
