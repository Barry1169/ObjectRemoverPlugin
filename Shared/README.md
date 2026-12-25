# Shared

Code and CMake helpers shared by all plugins in this workspace.

```
Shared/
    include/   headers shared between plugins (currently empty)
    src/       sources shared between plugins (currently empty)
    cmake/     BarryOpenFXSDK.cmake — shared OpenFX SDK lookup
               BarryPlugin.cmake    — barry_add_plugin(): the one shared
               plugin-target + .ofx.bundle staging definition every
               plugin's CMakeLists.txt calls (no per-plugin copies)
```

The `include/` and `src/` folders are intentionally empty for now: no working
plugin code was moved here just to fill the structure. When a second plugin
needs shared code (e.g. host plumbing, logging, parameter helpers), expose it
via the `BarryShared` INTERFACE target defined in `Shared/cmake/BarryPlugin.cmake`
so both workspace and standalone builds stay consistent.
