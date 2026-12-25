# OpenFX SDK (shared, not committed)

All plugins in this workspace share one OpenFX SDK checkout. The SDK is
third-party and is **not committed to this repo** (see `.gitignore`); only
this README and the `.gitkeep` placeholders are tracked.

Place the SDK in **one** of these ways (CMake tries them in this order):

1. Point CMake at your existing download with `-DOFX_SDK_DIR=<path>` (the
   legacy `-DOPENFX_SDK_DIR=<path>` spelling is also accepted), or set the
   `OFX_SDK_DIR` / `OPENFX_SDK_DIR` environment variable.

2. Place/clone/symlink the SDK into `OpenFX/SDK/` so that
   `OpenFX/SDK/include/ofxImageEffect.h` and `OpenFX/SDK/include/ofxCore.h`
   exist:

   ```
   git clone https://github.com/AcademySoftwareFoundation/openfx.git OpenFX/SDK
   ```

   Final layout:

   ```
   OpenFX/
   └── SDK/
       ├── include/     ofxImageEffect.h, ofxCore.h, ofxParam.h, ...
       └── Support/     (from the SDK checkout, if you unpacked the full tree)
   ```

3. Legacy layout: an `openfx` folder next to this workspace folder
   (`<workspace>/../openfx`) — still recognized automatically.
