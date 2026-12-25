# AI Background Remover for DaVinci Resolve

An experimental cross-platform OpenFX plugin for making an AI-assisted selection inside
DaVinci Resolve. Draw a rough box around an object in the viewer and use more
boxes to add or remove areas. The selector uses the EfficientSAM-Ti ONNX models
on the CPU; it does **not** require GIMP, a guidance PNG, or a dedicated GPU.
The package targets are Windows x64, Linux x86-64, and macOS universal (Intel and Apple Silicon).

This project removes backgrounds using a matte. It does **not** currently fill
in the background behind a removed object (inpainting), and it does not track
objects through a video.

> **Project status:** Experimental. A Windows build has been used in Resolve, but
> behavior and stability have not been verified across machines, hosts, footage or
> Resolve versions. The latest Linux build and automated tests pass; Windows/MSVC and
> macOS package builds still need platform validation. No verified public package release
> is available from this branch yet. Previously reported playback crashes have not been
> proven fixed. Back up projects and test in a disposable project before relying on it.

## What it can do

- **AI box selection:** draw up to 32 ordered add/remove box prompts in the
  Resolve viewer. EfficientSAM guesses a mask for each prompt. Boxes are prompts,
  not precise clipping boundaries.
- **Detail recovery:** an optional alternate-mask mode can recover some missed
  foliage or branches, but can also include unwanted sky or objects.
- **Viewer controls:** add, remove, undo, clear, stop drawing, and toggle detail
  recovery. The image is unchanged until an add box is drawn.
- **Matte cleanup:** edge-aware upsampling, small-island removal, largest-subject
  selection, matte expansion, feathering, and edge-aware smoothing. These are
  spatial filters, not a substitute for a dedicated hair-matting model.
- **Other experimental modes:** manual brush corrections, guided selection,
  optional PNG guidance, a legacy automatic U2NetP matte, and a simple
  border-colour key. These are separate from the AI box workflow.
- **Performance:** a one-frame raw-matte cache reuses inference while adjusting
  refinement controls on the same source image. The cache is per effect instance.

**Limitations:** Fine branches, hair, fences and similar details may be missed;
background can remain; a box may select the wrong subject. Results vary with the
image. There is no motion tracking, GPU inference, or temporal matte stabilization.
CPU processing can be slow, especially on video or with several effect instances.
EfficientSAM input is limited to at most 1024 pixels on the long edge before the
result is upscaled; legacy U2NetP is fixed at 320×320. **Automatic Matte Resolution,
Automatic Matte Processing Resolution and Automatic Matte Upsampling Detail apply to the legacy
automatic/key path; they do not change the EfficientSAM box model's input cap.** Check the final
render, project reload and proxy/full-resolution alignment yourself.

## Install the plugin (no development tools required)

The intended downloads are the **Windows `.exe` installer**, **Linux x86-64 archive**, and
**macOS universal archive** on the [GitHub Releases page](https://github.com/Barry1169/ObjectRemoverPlugin/releases).
This repository branch does not yet have a verified public package release. Once one is published,
end users should not need Git, VS Code, Visual Studio, CMake, or C++ tools. These packages install
an OpenFX effect for DaVinci Resolve; they are not standalone apps.

### Windows 10/11, x64

1. Close Resolve and run `AiBgRemover-Setup-Windows-x64.exe`. Approve the Administrator prompt.
2. From the Start Menu, open **AI Background Remover → Download AI assets**. Review the model notice
   and confirm if you want CPU box selection enabled. The runtime and model files are downloaded
   separately to your per-user application data folder.
3. Restart Resolve and add **AI Background Remover** from **Effects → OpenFX → AI Matting**.
4. Enable **Open FX Overlay** and draw an **ADD BOX** around a subject. The effect leaves the image
   unchanged until you draw an add box.

### Linux, x86-64

1. Extract `AiBgRemover-Linux-x86_64.tar.gz`.
2. Open a Terminal in the extracted folder and run `./install-plugin.sh`. It installs the plugin for
   your current user without an administrator password and offers to download the AI assets.
3. Review the model notice and confirm if you want box selection enabled. To download assets later,
   run `./setup-assets.sh` from the extracted folder.
4. Restart Resolve and add the effect from **Effects → OpenFX → AI Matting**.

### macOS, Intel or Apple Silicon

1. Extract `AiBgRemover-macOS-universal.zip`.
2. Open Terminal in the extracted folder and run `./install-plugin.sh`. It installs the plugin for
   your current user without an administrator password and offers to download the AI assets.
3. Review the model notice and confirm if you want box selection enabled. To download assets later,
   run `./setup-assets.sh` from the extracted folder.
4. Restart Resolve and add the effect from **Effects → OpenFX → AI Matting**.

The macOS build is not signed or notarized by this project yet. Gatekeeper or Resolve may block an
unsigned plugin; a signed/notarized public installer requires the publisher's Apple Developer ID and
notarization credentials. The packages do not include ONNX Runtime or model weights. Model terms are
separate from the plugin's source license; review the displayed notice before commercial use or
redistribution. The optional U2NetP weights are not installed by these helpers.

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

- **Plugin missing:** close Resolve, install the package for your platform, then restart Resolve.
  On Linux/macOS, check that `AiBgRemover.ofx.bundle` is in the user OFX Plugins folder. For
  developer build details, see the [build and test guide](docs/05-build-install-test-windows.md).
- **Image remains unchanged after a box:** confirm the effect is enabled, then check that the
  runtime and both EfficientSAM model files exist in your per-user `AiBgRemover` data folder. The
  usual locations are `%LOCALAPPDATA%\AiBgRemover` on Windows,
  `${XDG_DATA_HOME:-$HOME/.local/share}/AiBgRemover` on Linux, and
  `~/Library/Application Support/AiBgRemover` on macOS. Box mode passes the source through if
  loading or inference fails rather than silently applying the legacy colour key. Check `log.txt`
  in that data folder and use **Retry AI Load** or restart Resolve after installing missing files.
- **Output is inaccurate:** try a different loose box, add/remove prompts, or
  toggle detail recovery. None of these guarantees a correct matte.
- **Update an installation:** back up projects, close Resolve, install the newer package, then
  restart Resolve. Test old projects: the `AIBGR4` box format is not readable by older plugin
  builds, and defaults in old projects may differ.
- **Remove the plugin:** on Windows, use **Settings → Apps → Installed apps** to uninstall **AI
  Background Remover OFX Plugin**. On Linux/macOS, close Resolve and remove
  `AiBgRemover.ofx.bundle` from your user OFX Plugins folder. These steps leave separately
  downloaded runtime/model files in your per-user data folder; delete that folder separately if
  you also want to remove those files.

## Licenses and commercial use

The project source is licensed under the MIT License; see the root [`LICENSE`](LICENSE) file.
Its current copyright line names **Barry**. The copyright holder must own or have permission to
license all project contributions before distribution. Third-party components and model weights have
separate terms, and the project's code license does not grant rights to those assets. The repository
being public does not by itself clear every bundled or downloaded component for redistribution or
commercial use.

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
