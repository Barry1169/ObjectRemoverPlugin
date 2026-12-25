cmake_minimum_required(VERSION 3.20)
project(DaVinciPlugins VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

# Only BarryBgRemover is present and enabled in this repository.
# Legacy names remain accepted as aliases so existing command lines keep working.
set(BARRY_ENABLED_PLUGINS "BarryBgRemover" CACHE STRING
  "Semicolon-separated plugin folders under Plugins/ to build")
option(BARRY_BUILD_PLUGINS "Build the selected OpenFX plugin targets (OFF builds tests only)" ON)

include("${CMAKE_CURRENT_SOURCE_DIR}/Shared/cmake/BarryPlugin.cmake")
if(BARRY_BUILD_PLUGINS AND BARRY_ENABLED_PLUGINS)
  include("${CMAKE_CURRENT_SOURCE_DIR}/Shared/cmake/BarryOpenFXSDK.cmake")
  barry_find_openfx_sdk(
    "${CMAKE_CURRENT_SOURCE_DIR}/OpenFX/SDK"
    "${CMAKE_CURRENT_SOURCE_DIR}/../openfx"
    "${CMAKE_CURRENT_SOURCE_DIR}/../../openfx")
endif()

enable_testing()

# Resolve legacy names without creating duplicate source trees or targets.
set(_barry_added_plugins "")
foreach(_barry_requested IN LISTS BARRY_ENABLED_PLUGINS)
  set(_barry_plugin "${_barry_requested}")
  if(_barry_requested STREQUAL "ObjectRemoverPlugin" OR
     _barry_requested STREQUAL "BarryRemoveBg" OR
     _barry_requested STREQUAL "AiBgRemover")
    set(_barry_plugin "BarryBgRemover")
  endif()
  list(FIND _barry_added_plugins "${_barry_plugin}" _barry_index)
  if(_barry_index EQUAL -1)
    set(_barry_plugin_dir "${CMAKE_CURRENT_SOURCE_DIR}/Plugins/${_barry_plugin}")
    if(NOT EXISTS "${_barry_plugin_dir}/CMakeLists.txt")
      message(FATAL_ERROR
        "Plugin '${_barry_requested}' selected, but Plugins/${_barry_plugin}/CMakeLists.txt does not exist.\n"
        "Check BARRY_ENABLED_PLUGINS or add the plugin folder first.")
    endif()
    add_subdirectory("Plugins/${_barry_plugin}")
    list(APPEND _barry_added_plugins "${_barry_plugin}")
  endif()
endforeach()

message(STATUS "DaVinciPlugins enabled plugins: ${_barry_added_plugins}")
