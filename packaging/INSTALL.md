# Install the DaVinci Resolve OFX plugin

Choose the package matching your operating system. These are **plugins for DaVinci Resolve**, not
standalone photo/video apps. They do not remove an object by reconstructing the pixels behind it.
Published releases also include `SHA256SUMS.txt` so you can verify a downloaded package if desired.

The release packages contain the plugin and license notices, but do not bundle ONNX Runtime or model
weights. The optional **Download AI assets** helper obtains the CPU runtime and EfficientSAM-Ti weights
from their upstream projects after asking for confirmation. Review the model terms before commercial
use or redistribution. U2NetP weights are not included by this helper.

## Windows 10/11, x64

The installer is not Authenticode-signed by this project; Windows SmartScreen may report an
unknown publisher. Only run it if you downloaded it from a release you trust.

1. Close DaVinci Resolve.
2. Double-click `AiBgRemover-Setup-Windows-x64.exe` and approve the Administrator prompt. The
   installer copies the plugin into the common OFX Plugins folder.
3. From the Start Menu, open **AI Background Remover → Download AI assets**. Review the model
   notice and confirm if you want box selection enabled. New downloads are checksum-verified and
   stored in your per-user application data. An existing runtime is left unchanged and is not
   checksum-verified; if it causes load errors, remove that runtime file and run setup again.
4. Wait for the PowerShell window to report completion, then close it.
5. Restart Resolve, add **AI Background Remover** from **Effects → OpenFX → AI Matting**, enable
   **Open FX Overlay**, and draw an **ADD BOX** around a subject.

## Linux, x86-64

1. Extract `AiBgRemover-Linux-x86_64.tar.gz`.
2. Open a Terminal in the extracted folder and run `./install-plugin.sh`. It installs the plugin
   for your current user (no administrator password) and offers to download the AI assets.
3. Review the model notice and confirm if you want box selection enabled. To download assets later,
   run `./setup-assets.sh` from the extracted folder.
4. Restart Resolve and add the effect from **Effects → OpenFX → AI Matting**.

## macOS, Intel or Apple Silicon

1. Extract `AiBgRemover-macOS-universal.zip`.
2. Open Terminal in the extracted folder and run `./install-plugin.sh`. It installs the plugin
   for your current user (no administrator password) and offers to download the AI assets.
3. Review the model notice and confirm if you want box selection enabled. To download assets later,
   run `./setup-assets.sh` from the extracted folder.
4. Restart Resolve and add the effect from **Effects → OpenFX → AI Matting**.

The macOS binary is not signed or notarized by this project yet. Gatekeeper or Resolve may block an
unsigned plugin; do not bypass security prompts unless you trust the build. A signed/notarized public
installer requires the publisher's Apple Developer ID and notarization credentials.

## Troubleshooting

The effect starts in Ready mode and will leave the source unchanged until you draw an AI add box.
If the result remains unchanged, check the log in the per-user `AiBgRemover` data folder. Runtime or
model load errors and inference failures are logged; box mode passes the source through on failure.
A successful build/test job does not replace validation in the target Resolve version.
