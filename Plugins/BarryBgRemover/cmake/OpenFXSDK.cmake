# SPDX-License-Identifier: MIT
# Compatibility entry point for older BarryBgRemover (formerly ObjectRemoverPlugin) build scripts.
# New workspace builds include Shared/cmake/BarryOpenFXSDK.cmake directly.
get_filename_component(_aibgr_workspace "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
if(NOT COMMAND barry_find_openfx_sdk)
  include("${_aibgr_workspace}/Shared/cmake/BarryOpenFXSDK.cmake")
endif()
barry_find_openfx_sdk(
  "${_aibgr_workspace}/OpenFX/SDK"
  "${_aibgr_workspace}/../openfx"
  "${_aibgr_workspace}/../../openfx")
set(OPENFX_SDK_DIR "${OFX_SDK_DIR}")
set(OPENFX_INCLUDE_DIR "${OFX_SDK_DIR}/include")
set(OPENFX_SUPPORT_INCLUDE_DIR "${OFX_SDK_DIR}/Support/include")

# Preserve the optional feature probes exposed by the original OpenFXSDK.cmake.
# They are informational; plugin code still guards each optional API itself.
file(STRINGS "${OPENFX_INCLUDE_DIR}/ofxCore.h" _aibgr_api_lines
  REGEX "^#define[ \t]+kOfxImageEffectPluginApiVersion[ \t]+")
if(_aibgr_api_lines)
  string(REGEX REPLACE ".*kOfxImageEffectPluginApiVersion[ \t]+([0-9]+).*" "\\1"
    OPENFX_PLUGIN_API_VERSION "${_aibgr_api_lines}")
  message(STATUS "OpenFX SDK: ${OPENFX_SDK_DIR} (image effect plugin API version ${OPENFX_PLUGIN_API_VERSION})")
else()
  message(STATUS "OpenFX SDK: ${OPENFX_SDK_DIR}")
endif()

set(_aibgr_have_thumbnail_render 0)
file(STRINGS "${OPENFX_INCLUDE_DIR}/ofxImageEffect.h" _aibgr_probe
  REGEX "kOfxImageEffectPropThumbnailRender")
if(_aibgr_probe)
  set(_aibgr_have_thumbnail_render 1)
endif()
set(_aibgr_have_sequential_render 0)
file(STRINGS "${OPENFX_INCLUDE_DIR}/ofxImageEffect.h" _aibgr_probe
  REGEX "kOfxImageEffectInstancePropSequentialRender")
if(_aibgr_probe)
  set(_aibgr_have_sequential_render 1)
endif()
set(_aibgr_have_strchoice 0)
file(STRINGS "${OPENFX_INCLUDE_DIR}/ofxParam.h" _aibgr_probe
  REGEX "kOfxParamTypeStrChoice")
if(_aibgr_probe)
  set(_aibgr_have_strchoice 1)
endif()
set(_aibgr_have_stat_unlicensed 0)
file(STRINGS "${OPENFX_INCLUDE_DIR}/ofxCore.h" _aibgr_probe
  REGEX "kOfxStatUnlicensed")
if(_aibgr_probe)
  set(_aibgr_have_stat_unlicensed 1)
endif()

# Report the SDK's export guard as well; older SDKs use different platform
# macros, which explains empty export tables in other OFX projects.
set(_aibgr_ofxexport_guard "unknown")
file(STRINGS "${OPENFX_INCLUDE_DIR}/ofxCore.h" _aibgr_probe
  REGEX "#if[ \\t]+defined\\((_|)WIN32\\)")
foreach(_line IN LISTS _aibgr_probe)
  if(_line MATCHES "defined\\(_WIN32\\)")
    set(_aibgr_ofxexport_guard "_WIN32 (current)")
  elseif(_line MATCHES "defined\\(WIN32\\)")
    set(_aibgr_ofxexport_guard "WIN32 (pre-2025 SDK; needs /DWIN32 from the build system)")
  endif()
endforeach()

set(OPENFX_FEATURE_THUMBNAIL_RENDER ${_aibgr_have_thumbnail_render} CACHE INTERNAL "" FORCE)
set(OPENFX_FEATURE_SEQUENTIAL_RENDER ${_aibgr_have_sequential_render} CACHE INTERNAL "" FORCE)
set(OPENFX_FEATURE_STRCHOICE ${_aibgr_have_strchoice} CACHE INTERNAL "" FORCE)
message(STATUS "OpenFX SDK features: ThumbnailRender=${_aibgr_have_thumbnail_render} "
  "SequentialRender=${_aibgr_have_sequential_render} StrChoice=${_aibgr_have_strchoice} "
  "StatUnlicensed=${_aibgr_have_stat_unlicensed}")
message(STATUS "OpenFX SDK OfxExport guard: ${_aibgr_ofxexport_guard}")
