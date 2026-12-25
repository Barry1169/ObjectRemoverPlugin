# DaVinciPlugins — BarryBgRemover

This repository follows the shared **DaVinciPlugins** workspace layout used by
**BarryShape** and **BarryStroke**, with **BarryBgRemover** (formerly
`ObjectRemoverPlugin`) as the enabled plugin.

## Plugin

| Folder | CMake target | Installed bundle / OFX ID | Notes |
| --- | --- | --- | --- |
| `Plugins/BarryBgRemover` | `BarryBgRemover` | `AiBgRemover.ofx.bundle` / `com.hirdesh1729.aibgremover` | Background remover; original OFX binary name and permanent unique ID retained for Resolve project compatibility. |

For compatibility with older command lines, `ObjectRemoverPlugin`,
`BarryRemoveBg`, and `AiBgRemover` are accepted as aliases for `BarryBgRemover`
in `BARRY_ENABLED_PLUGINS`. No duplicate source trees are created.

## Layout

```
.
├── OpenFX/SDK/                 shared, user-supplied SDK (git-ignored)
├── Plugins/
│   └── BarryBgRemover/
│       ├── CMakeLists.txt      builds standalone and in the workspace
│       ├── build-install.bat   standalone build/install wrapper
│       ├── README.md           plugin documentation & AI asset setup
│       ├── resources/
│       │   └── Info.plist.in
│       ├── src/README.md       placeholder (original multi-folder layout preserved)
│       ├── core/, plugin/, matte/, inference/, guidance/, composite/, util/
│       ├── tests/
│       ├── third_party/
│       ├── packaging/
│       ├── tools/
│       ├── cmake/              compatibility shims + PluginIdentity.h.in
│       └── docs/
├── Shared/
│   ├── include/                shared headers (placeholder)
│   ├── src/                    shared sources (placeholder)
│   └── cmake/
│       ├── BarryOpenFXSDK.cmake
│       └── BarryPlugin.cmake
├── build/                      generated; .gitkeep is tracked
├── Distribution/               release staging, git-ignored except README
├── CMakeLists.txt              workspace build; enables BarryBgRemover
├── build-install.bat           build all enabled plugins + install bundles
└── .gitignore
```

## Prerequisites

- **Windows x64**, **Visual Studio 2022** with *Desktop development with C++*
  and a Windows SDK.
- **CMake 3.20 or newer** and `ctest` on `PATH`.
- One **OpenFX SDK** checkout containing `include/ofxImageEffect.h`,
  `include/ofxCore.h`, and (for a full SDK) `Support/`.
- Optional AI assets (ONNX Runtime and models) — user-supplied, not committed;
  see `Plugins/BarryBgRemover/README.md` and `Plugins/BarryBgRemover/tools/`.

## OpenFX SDK lookup order

1. `-DOFX_SDK_DIR=<path>` (the legacy `-DOPENFX_SDK_DIR=<path>` also works);
2. the `OFX_SDK_DIR` / `OPENFX_SDK_DIR` environment variables;
3. `OpenFX/SDK/` in this workspace;
4. a legacy `openfx` folder next to this workspace.

## Build and test (workspace)

From the repository root in an **x64 Native Tools Command Prompt for VS 2022**:

```bat
cmake -S . -B build -G "Visual Studio 17 2022" -A x64 ^
  -DOFX_SDK_DIR="D:\path\to\openfx"
cmake --build build --config Release --parallel
ctest --test-dir build -C Release --output-on-failure
```

To explicitly enable only `BarryBgRemover`:

```bat
cmake -S . -B build -G "Visual Studio 17 2022" -A x64 ^
  -DBARRY_ENABLED_PLUGINS="BarryBgRemover" -DOFX_SDK_DIR="D:\path\to\openfx"
```

Use `-DBARRY_BUILD_PLUGINS=OFF` to configure and run the host-agnostic core
tests without an OpenFX SDK.

## Build and test (standalone)

```bat
cmake -S Plugins\BarryBgRemover -B build-bgremover -G "Visual Studio 17 2022" -A x64 ^
  -DOFX_SDK_DIR="D:\path\to\openfx"
cmake --build build-bgremover --config Release --parallel
ctest --test-dir build-bgremover -C Release --output-on-failure
```

Or use `Plugins\BarryBgRemover\build-install.bat` (or
`Plugins\BarryBgRemover\tools\build-install.bat build` to verify without
installing). See `Plugins/BarryBgRemover/README.md` for full details.

## Install

Close DaVinci Resolve completely, then run from an **Administrator** x64 Native
Tools prompt:

```bat
build-install.bat
```

It configures, builds Release, runs CTest, and copies every staged bundle in
`build\bundle\` to `%CommonProgramFiles%\OFX\Plugins` (override with
`OFX_PLUGIN_DIR`). Restart Resolve completely after installation.
