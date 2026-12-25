# SPDX-License-Identifier: MIT
# BarryBgRemover (formerly ObjectRemoverPlugin) OpenFX plugin.
# The source and runtime behavior are unchanged; this file adapts the project
# to the shared DaVinciPlugins workspace layout and build helpers.
cmake_minimum_required(VERSION 3.20)

# Calling project() in a subdirectory is intentional: the plugin keeps its own
# version scope while the parent workspace retains its own project scope.
project(BarryBgRemover VERSION 1.0.0 DESCRIPTION "AI-powered background removal OpenFX plugin" LANGUAGES CXX)

# Preserve the original standalone default; the workspace supplies Release.
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "" FORCE)
endif()

option(BARRY_BUILD_PLUGINS "Build the OpenFX plugin target" ON)
option(BARRYBGREMOVER_BUILD_TESTS "Build BarryBgRemover's unit tests" ON)
option(BUILD_TESTS "Legacy alias to disable BarryBgRemover's unit tests" ON)
option(OFX_SANITIZERS "Build tests with AddressSanitizer + UBSan (GCC/Clang only)" OFF)
option(OFX_TRACE_ACTIONS "Default the action-trace log ON" ON)

set(OFX_CXX_STANDARD 17 CACHE STRING "C++ standard to build with (17 or 20)")
set_property(CACHE OFX_CXX_STANDARD PROPERTY STRINGS 17 20)
if(NOT OFX_CXX_STANDARD MATCHES "^(17|20)$")
  message(FATAL_ERROR "OFX_CXX_STANDARD must be 17 or 20 (got '${OFX_CXX_STANDARD}')")
endif()
set(CMAKE_CXX_STANDARD ${OFX_CXX_STANDARD})
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# Plugin identity. The OFX unique ID and historical bundle/binary name are
# retained by default so existing DaVinci Resolve projects are not orphaned.
set(OFX_PLUGIN_ID_PREFIX "com.hirdesh1729" CACHE STRING "Permanent OFX vendor prefix")
set(OFX_PLUGIN_NAME "AiBgRemover" CACHE STRING "OFX binary / bundle base name")
set(OFX_PLUGIN_LABEL "AI Background Remover" CACHE STRING "Resolve inspector label")
set(OFX_PLUGIN_GROUPING "AI Matting" CACHE STRING "Resolve Effects grouping")
set(OFX_DEFAULT_LOG_LEVEL "Info" CACHE STRING "Startup log level")
set_property(CACHE OFX_DEFAULT_LOG_LEVEL PROPERTY STRINGS Off Error Info Verbose)
set(OFX_INSTALL_BUNDLE_ROOT "" CACHE PATH "Optional CMake install bundle root")

# AI assets remain user-supplied. Default to this plugin folder rather than a
# machine-specific absolute path.
set(AIBGR_WORK_DIR "${CMAKE_CURRENT_SOURCE_DIR}" CACHE PATH "Workspace directory for AI assets and log.txt")
file(TO_CMAKE_PATH "${AIBGR_WORK_DIR}" AIBGR_WORK_DIR_NORMALIZED)
if(AIBGR_WORK_DIR_NORMALIZED MATCHES "[\"\n\r]")
  message(FATAL_ERROR "AIBGR_WORK_DIR contains unsupported characters")
endif()

if(OFX_DEFAULT_LOG_LEVEL STREQUAL "Off")
  set(AIBGR_DEFAULT_LOG_LEVEL_VALUE 0)
elseif(OFX_DEFAULT_LOG_LEVEL STREQUAL "Error")
  set(AIBGR_DEFAULT_LOG_LEVEL_VALUE 1)
elseif(OFX_DEFAULT_LOG_LEVEL STREQUAL "Info")
  set(AIBGR_DEFAULT_LOG_LEVEL_VALUE 2)
elseif(OFX_DEFAULT_LOG_LEVEL STREQUAL "Verbose")
  set(AIBGR_DEFAULT_LOG_LEVEL_VALUE 3)
else()
  message(FATAL_ERROR "OFX_DEFAULT_LOG_LEVEL must be Off, Error, Info, or Verbose")
endif()

# Defines BarryShared and sets the common MSVC runtime before any target is
# created (required by CMP0091/MSVC).
include("${CMAKE_CURRENT_SOURCE_DIR}/../../Shared/cmake/BarryPlugin.cmake")

if(BARRY_BUILD_PLUGINS)
  if(NOT COMMAND barry_find_openfx_sdk)
    include("${CMAKE_CURRENT_SOURCE_DIR}/../../Shared/cmake/BarryOpenFXSDK.cmake")
  endif()
  barry_find_openfx_sdk(
    "${CMAKE_CURRENT_SOURCE_DIR}/../../OpenFX/SDK"
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../openfx"
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../../openfx")
endif()

set(AIBGR_PLUGIN_UNIQUE_ID "${OFX_PLUGIN_ID_PREFIX}.aibgremover")
configure_file("${CMAKE_CURRENT_SOURCE_DIR}/cmake/PluginIdentity.h.in"
               "${CMAKE_CURRENT_BINARY_DIR}/generated/aibgr/PluginIdentity.h" @ONLY)

# Host-agnostic core. The target name is prefixed to avoid workspace clashes;
# all original source files remain in their original directories.
add_library(BarryBgRemoverCore STATIC
  util/Log.cpp
  util/Paths.cpp
  core/Types.cpp
  core/FloatImage.cpp
  core/PixelConvert.cpp
  core/Premultiply.cpp
  core/ColorSpace.cpp
  core/PipelineSettings.cpp
  core/Pipeline.cpp
  matte/Matte.cpp
  matte/Resize.cpp
  matte/PlaceholderMatte.cpp
  inference/U2NetSegmenter.cpp
  inference/BoxSelector.cpp
  guidance/CorrectionMask.cpp
  guidance/BrushStrokes.cpp
  guidance/GuidedSelection.cpp
  composite/Compositor.cpp)
target_include_directories(BarryBgRemoverCore
  PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/generated")
target_compile_features(BarryBgRemoverCore PUBLIC cxx_std_${OFX_CXX_STANDARD})
target_include_directories(BarryBgRemoverCore PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/third_party/onnxruntime/include"
  "${CMAKE_CURRENT_SOURCE_DIR}/third_party/stb")
if(CMAKE_DL_LIBS)
  target_link_libraries(BarryBgRemoverCore PUBLIC ${CMAKE_DL_LIBS})
endif()
set_target_properties(BarryBgRemoverCore PROPERTIES
  CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON)

if(MSVC)
  target_compile_options(BarryBgRemoverCore PRIVATE /W4 /permissive- /Zc:__cplusplus /EHsc
    /wd4100 /wd4127 /wd4324)
  target_compile_definitions(BarryBgRemoverCore PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN
    _CRT_NONSTDC_NO_WARNINGS)
else()
  target_compile_options(BarryBgRemoverCore PRIVATE -Wall -Wextra -Wno-unused-parameter)
endif()
target_compile_definitions(BarryBgRemoverCore PUBLIC
  AIBGR_DEFAULT_LOG_LEVEL=${AIBGR_DEFAULT_LOG_LEVEL_VALUE})
if(OFX_SANITIZERS AND NOT MSVC)
  target_compile_options(BarryBgRemoverCore PUBLIC -fsanitize=address,undefined -fno-omit-frame-pointer)
  target_link_options(BarryBgRemoverCore PUBLIC -fsanitize=address,undefined)
endif()

set(AIBGR_OFX_SOURCES
  plugin/OfxEntry.cpp
  plugin/HostBridge.cpp
  plugin/ParamDefs.cpp
  plugin/ParamValues.cpp
  plugin/PluginPaths.cpp
  plugin/OfxImageAdapter.cpp
  plugin/BgRemoverPlugin.cpp
  plugin/BrushOverlay.cpp)

if(BARRY_BUILD_PLUGINS)
  set(_aibgr_plugin_definitions "")
  set(_aibgr_plugin_options "")
  set(_aibgr_plugin_link_options "")
  if(MSVC)
    list(APPEND _aibgr_plugin_definitions NOMINMAX WIN32_LEAN_AND_MEAN)
    list(APPEND _aibgr_plugin_options /W4 /permissive- /Zc:__cplusplus /EHsc /wd4100 /wd4127)
    list(APPEND _aibgr_plugin_link_options /DYNAMICBASE /NXCOMPAT /CETCOMPAT)
  else()
    list(APPEND _aibgr_plugin_options -Wall -Wextra -Wno-unused-parameter)
    list(APPEND _aibgr_plugin_link_options -Wl,--no-undefined)
  endif()
  if(OFX_TRACE_ACTIONS)
    list(APPEND _aibgr_plugin_definitions "AIBGR_TRACE_ACTIONS_DEFAULT=$<IF:$<CONFIG:Debug>,1,1>")
  else()
    list(APPEND _aibgr_plugin_definitions AIBGR_TRACE_ACTIONS_DEFAULT=0)
  endif()

  # CMake target is BarryBgRemover; OUTPUT_NAME, BUNDLE_NAME, and
  # BUNDLE_IDENTIFIER preserve the historical OFX identity by default so
  # saved Resolve projects and installed bundles remain compatible.
  barry_add_plugin(BarryBgRemover
    VERSION ${PROJECT_VERSION}
    OUTPUT_NAME "${OFX_PLUGIN_NAME}"
    BUNDLE_NAME "${OFX_PLUGIN_NAME}"
    BUNDLE_IDENTIFIER "${AIBGR_PLUGIN_UNIQUE_ID}"
    SOURCES ${AIBGR_OFX_SOURCES}
    LINK_LIBRARIES BarryBgRemoverCore
    INCLUDE_DIRS "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/generated"
    COMPILE_DEFINITIONS ${_aibgr_plugin_definitions}
    COMPILE_OPTIONS ${_aibgr_plugin_options}
    LINK_OPTIONS ${_aibgr_plugin_link_options}
    BUNDLE_FILES packaging/THIRD_PARTY_LICENSES.txt)
  set_target_properties(BarryBgRemover PROPERTIES
    C_VISIBILITY_PRESET hidden
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINES_HIDDEN ON)
endif()

set(_barry_bg_build_tests OFF)
if(BARRYBGREMOVER_BUILD_TESTS AND BUILD_TESTS)
  set(_barry_bg_build_tests ON)
endif()

if(_barry_bg_build_tests)
  enable_testing()
  add_executable(BarryBgRemoverCoreTest
    tests/TestMain.cpp
    tests/test_pixel_convert.cpp
    tests/test_premultiply.cpp
    tests/test_colorspace.cpp
    tests/test_float_image.cpp
    tests/test_matte.cpp
    tests/test_resize.cpp
    tests/test_compositor.cpp
    tests/test_placeholder_matte.cpp
    tests/test_pipeline.cpp
    tests/test_pipeline_settings.cpp
    tests/test_u2net.cpp
    tests/test_box_selector.cpp
    tests/test_guidance.cpp
    tests/test_brush.cpp)
  target_compile_definitions(BarryBgRemoverCoreTest PRIVATE
    AIBGR_TEST_DATA_DIR="${CMAKE_CURRENT_SOURCE_DIR}/tests/fixtures")
  target_link_libraries(BarryBgRemoverCoreTest PRIVATE BarryBgRemoverCore)
  target_include_directories(BarryBgRemoverCoreTest PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/tests")
  add_test(NAME BarryBgRemoverCoreTest COMMAND BarryBgRemoverCoreTest)

  # The fake-host OFX test needs SDK headers. In a tests-only workspace build
  # the host-agnostic core test still runs without them.
  if(BARRY_BUILD_PLUGINS)
    find_package(Threads REQUIRED)
    add_executable(BarryBgRemoverOfxTest
      tests/TestMain.cpp tests/test_ofx_stability.cpp ${AIBGR_OFX_SOURCES})
    target_compile_definitions(BarryBgRemoverOfxTest PRIVATE
      AIBGR_TEST_DATA_DIR="${CMAKE_CURRENT_SOURCE_DIR}/tests/fixtures")
    target_link_libraries(BarryBgRemoverOfxTest PRIVATE BarryBgRemoverCore Threads::Threads)
    target_include_directories(BarryBgRemoverOfxTest PRIVATE
      "${OPENFX_INCLUDE_DIR}" "${CMAKE_CURRENT_SOURCE_DIR}/tests")
    add_test(NAME BarryBgRemoverOfxTest COMMAND BarryBgRemoverOfxTest)
  endif()
endif()

set(AIBGR_BUNDLE_STAGING "${CMAKE_BINARY_DIR}/bundle/${OFX_PLUGIN_NAME}.ofx.bundle")
message(STATUS "------------------------------------------------------------------")
message(STATUS " BarryBgRemover (${OFX_PLUGIN_NAME}) ${PROJECT_VERSION}")
if(BARRY_BUILD_PLUGINS)
  message(STATUS "   OpenFX SDK headers : ${OPENFX_INCLUDE_DIR}")
endif()
message(STATUS "   C++ standard       : ${OFX_CXX_STANDARD}")
message(STATUS "   Unique ID          : ${AIBGR_PLUGIN_UNIQUE_ID}")
message(STATUS "   Label / Grouping   : ${OFX_PLUGIN_LABEL} / ${OFX_PLUGIN_GROUPING}")
message(STATUS "   Bundle output      : ${AIBGR_BUNDLE_STAGING}")
message(STATUS "   Startup log level  : ${OFX_DEFAULT_LOG_LEVEL}")
message(STATUS "   Tests              : ${_barry_bg_build_tests}")
message(STATUS "   AI asset folder    : ${AIBGR_WORK_DIR_NORMALIZED}")

if(MSVC)
  set(_aibgr_rt_targets BarryBgRemoverCore)
  if(BARRY_BUILD_PLUGINS)
    list(APPEND _aibgr_rt_targets BarryBgRemover)
  endif()
  if(_barry_bg_build_tests)
    list(APPEND _aibgr_rt_targets BarryBgRemoverCoreTest)
    if(BARRY_BUILD_PLUGINS)
      list(APPEND _aibgr_rt_targets BarryBgRemoverOfxTest)
    endif()
  endif()
  foreach(_aibgr_target IN LISTS _aibgr_rt_targets)
    get_target_property(_aibgr_runtime "${_aibgr_target}" MSVC_RUNTIME_LIBRARY)
    if(NOT _aibgr_runtime STREQUAL CMAKE_MSVC_RUNTIME_LIBRARY)
      message(FATAL_ERROR
        "Target '${_aibgr_target}' has MSVC_RUNTIME_LIBRARY='${_aibgr_runtime}' but the project sets "
        "'${CMAKE_MSVC_RUNTIME_LIBRARY}'. Remove the per-target override.")
    endif()
  endforeach()
endif()
message(STATUS "------------------------------------------------------------------")
