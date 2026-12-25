# Shared plugin target and OFX bundle staging for DaVinciPlugins.
#
# Every plugin calls:
#   barry_add_plugin(<TargetName>
#     VERSION <x.y.z>
#     SOURCES <sources...>
#     [OUTPUT_NAME <binary-base-name>]
#     [BUNDLE_NAME <bundle-base-name>]
#     [BUNDLE_IDENTIFIER <permanent-ofx-id>]
#     [LINK_LIBRARIES <libraries...>]
#     [INCLUDE_DIRS <directories...>]
#     [COMPILE_DEFINITIONS <definitions...>]
#     [COMPILE_OPTIONS <options...>]
#     [LINK_OPTIONS <options...>]
#     [BUNDLE_FILES <files...>])
#
# OUTPUT_NAME/BUNDLE_NAME are useful for a plugin whose historical OFX identity
# differs from its target/folder name.  The default is the target name.
include_guard(GLOBAL)
include(CMakeParseArguments)

# A small interface target gives standalone and workspace builds the same
# Shared/include search path without moving any working plugin code.
if(NOT TARGET BarryShared)
  get_filename_component(_barry_workspace "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
  add_library(BarryShared INTERFACE)
  target_include_directories(BarryShared INTERFACE "${_barry_workspace}/Shared/include")
  target_compile_features(BarryShared INTERFACE cxx_std_17)
endif()

option(OFX_STATIC_CRT "Link the MSVC C/C++ runtime statically" ON)
if(MSVC)
  if(OFX_STATIC_CRT)
    set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
  else()
    set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
  endif()
endif()

function(barry_add_plugin plugin_name)
  cmake_parse_arguments(BARRY_PLUGIN
    ""
    "VERSION;OUTPUT_NAME;BUNDLE_NAME;BUNDLE_IDENTIFIER;BUNDLE_SIGNATURE;ARCH_DIR"
    "SOURCES;LINK_LIBRARIES;INCLUDE_DIRS;COMPILE_DEFINITIONS;COMPILE_OPTIONS;LINK_OPTIONS;BUNDLE_FILES"
    ${ARGN})

  if(BARRY_PLUGIN_UNPARSED_ARGUMENTS)
    message(FATAL_ERROR "barry_add_plugin(${plugin_name}): unknown arguments: ${BARRY_PLUGIN_UNPARSED_ARGUMENTS}")
  endif()
  if(NOT BARRY_PLUGIN_SOURCES)
    message(FATAL_ERROR "barry_add_plugin(${plugin_name}): no SOURCES given.")
  endif()
  if(NOT DEFINED OFX_SDK_DIR OR NOT EXISTS "${OFX_SDK_DIR}/include/ofxImageEffect.h")
    message(FATAL_ERROR
      "barry_add_plugin(${plugin_name}): OpenFX SDK is not resolved (OFX_SDK_DIR='${OFX_SDK_DIR}').\n"
      "Call barry_find_openfx_sdk(...) first.")
  endif()
  if(NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
    message(FATAL_ERROR
      "${plugin_name} must be built as 64-bit. On Windows use:\n"
      "  cmake -S . -B build -G \"Visual Studio 17 2022\" -A x64")
  endif()

  if(BARRY_PLUGIN_VERSION)
    set(_barry_version "${BARRY_PLUGIN_VERSION}")
  else()
    set(_barry_version "1.0.0")
  endif()
  if(BARRY_PLUGIN_OUTPUT_NAME)
    set(_barry_output_name "${BARRY_PLUGIN_OUTPUT_NAME}")
  else()
    set(_barry_output_name "${plugin_name}")
  endif()
  if(BARRY_PLUGIN_BUNDLE_NAME)
    set(_barry_bundle_base "${BARRY_PLUGIN_BUNDLE_NAME}")
  else()
    set(_barry_bundle_base "${plugin_name}")
  endif()
  set(_barry_bundle_name "${_barry_bundle_base}.ofx.bundle")
  if(BARRY_PLUGIN_BUNDLE_IDENTIFIER)
    set(_barry_identifier "${BARRY_PLUGIN_BUNDLE_IDENTIFIER}")
  else()
    set(_barry_identifier "com.BarryOFXPlugin.${plugin_name}")
  endif()
  if(BARRY_PLUGIN_BUNDLE_SIGNATURE)
    set(_barry_signature "${BARRY_PLUGIN_BUNDLE_SIGNATURE}")
  else()
    set(_barry_signature "????")
  endif()

  if(BARRY_PLUGIN_ARCH_DIR)
    set(_barry_arch "${BARRY_PLUGIN_ARCH_DIR}")
  elseif(WIN32)
    set(_barry_arch "Win64")
  elseif(APPLE)
    set(_barry_arch "MacOS")
  else()
    set(_barry_arch "Linux-x86-64")
  endif()

  add_library(${plugin_name} MODULE ${BARRY_PLUGIN_SOURCES})
  target_include_directories(${plugin_name} PRIVATE "${OFX_SDK_DIR}/include")
  if(BARRY_PLUGIN_INCLUDE_DIRS)
    target_include_directories(${plugin_name} PRIVATE ${BARRY_PLUGIN_INCLUDE_DIRS})
  endif()
  target_link_libraries(${plugin_name} PRIVATE BarryShared)
  if(BARRY_PLUGIN_LINK_LIBRARIES)
    target_link_libraries(${plugin_name} PRIVATE ${BARRY_PLUGIN_LINK_LIBRARIES})
  endif()
  if(BARRY_PLUGIN_COMPILE_DEFINITIONS)
    target_compile_definitions(${plugin_name} PRIVATE ${BARRY_PLUGIN_COMPILE_DEFINITIONS})
  endif()
  if(BARRY_PLUGIN_COMPILE_OPTIONS)
    target_compile_options(${plugin_name} PRIVATE ${BARRY_PLUGIN_COMPILE_OPTIONS})
  endif()
  if(BARRY_PLUGIN_LINK_OPTIONS)
    target_link_options(${plugin_name} PRIVATE ${BARRY_PLUGIN_LINK_OPTIONS})
  endif()
  set_target_properties(${plugin_name} PROPERTIES
    PREFIX ""
    SUFFIX ".ofx"
    OUTPUT_NAME "${_barry_output_name}")

  if(MSVC)
    if(OFX_STATIC_CRT)
      set(_barry_runtime "MultiThreaded$<$<CONFIG:Debug>:Debug>")
    else()
      set(_barry_runtime "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
    endif()
    set_property(TARGET ${plugin_name} PROPERTY MSVC_RUNTIME_LIBRARY "${_barry_runtime}")
  endif()

  # Keep a stable generated plist outside the bundle as well as the configure-
  # time bundle copy. Staging can then restore a cleaned bundle without needing
  # to reconfigure or relink the plugin.
  set(_barry_bundle_dir "${CMAKE_BINARY_DIR}/bundle/${_barry_bundle_name}")
  set(_barry_plist_template "${CMAKE_CURRENT_SOURCE_DIR}/resources/Info.plist.in")
  if(NOT EXISTS "${_barry_plist_template}")
    message(FATAL_ERROR
      "barry_add_plugin(${plugin_name}): missing ${_barry_plist_template}\n"
      "Each plugin must provide resources/Info.plist.in.")
  endif()
  file(MAKE_DIRECTORY "${_barry_bundle_dir}/Contents")

  # These names are intentionally the template's public substitution API.
  set(PLUGIN_VERSION "${_barry_version}")
  set(PLUGIN_NAME "${_barry_output_name}")
  set(PLUGIN_EXE "${_barry_output_name}.ofx")
  set(BUNDLE_IDENTIFIER "${_barry_identifier}")
  set(BUNDLE_SIGNATURE "${_barry_signature}")
  set(_barry_plist_source "${CMAKE_CURRENT_BINARY_DIR}/generated/bundle-plists/${_barry_bundle_name}/Info.plist")
  set(_barry_plist_output "${_barry_bundle_dir}/Contents/Info.plist")
  get_filename_component(_barry_plist_source_dir "${_barry_plist_source}" DIRECTORY)
  file(MAKE_DIRECTORY "${_barry_plist_source_dir}")
  configure_file("${_barry_plist_template}" "${_barry_plist_source}" @ONLY)
  configure_file("${_barry_plist_template}" "${_barry_plist_output}" @ONLY)

  set(_barry_stage_commands
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${_barry_bundle_dir}/Contents/${_barry_arch}"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
      "$<TARGET_FILE:${plugin_name}>"
      "${_barry_bundle_dir}/Contents/${_barry_arch}/${_barry_output_name}.ofx"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
      "${_barry_plist_source}"
      "${_barry_plist_output}")
  set(_barry_bundle_source_files "")
  foreach(_barry_bundle_file IN LISTS BARRY_PLUGIN_BUNDLE_FILES)
    if(IS_ABSOLUTE "${_barry_bundle_file}")
      set(_barry_bundle_source "${_barry_bundle_file}")
    else()
      set(_barry_bundle_source "${CMAKE_CURRENT_SOURCE_DIR}/${_barry_bundle_file}")
    endif()
    if(NOT EXISTS "${_barry_bundle_source}")
      message(FATAL_ERROR "barry_add_plugin(${plugin_name}): bundle file not found: ${_barry_bundle_source}")
    endif()
    list(APPEND _barry_bundle_source_files "${_barry_bundle_source}")
    list(APPEND _barry_stage_commands
      COMMAND "${CMAKE_COMMAND}" -E copy_if_different
        "${_barry_bundle_source}"
        "${_barry_bundle_dir}/Contents/${_barry_arch}/")
  endforeach()
  add_custom_command(TARGET ${plugin_name} POST_BUILD ${_barry_stage_commands}
    COMMENT "Staging ${_barry_bundle_name}" VERBATIM)

  # The install batch files clean staging before configure.  An up-to-date
  # target does not run POST_BUILD, so also restage during every default build.
  # Both the binary and the stable generated plist are restored.
  add_custom_target(_barry_stage_${plugin_name} ALL
    ${_barry_stage_commands}
    DEPENDS ${plugin_name}
    COMMENT "Restaging ${_barry_bundle_name}" VERBATIM)

  # Also provide normal CMake install rules.  The default prefix produces
  # <prefix>/bundle/<Name>.ofx.bundle; OFX_INSTALL_BUNDLE_ROOT can override it.
  if(OFX_INSTALL_BUNDLE_ROOT)
    set(_barry_install_root "${OFX_INSTALL_BUNDLE_ROOT}")
  else()
    set(_barry_install_root "bundle")
  endif()
  set(_barry_install_bundle "${_barry_install_root}/${_barry_bundle_name}")
  install(TARGETS ${plugin_name}
    RUNTIME DESTINATION "${_barry_install_bundle}/Contents/${_barry_arch}"
    LIBRARY DESTINATION "${_barry_install_bundle}/Contents/${_barry_arch}")
  install(FILES "${_barry_plist_source}" DESTINATION "${_barry_install_bundle}/Contents")
  if(_barry_bundle_source_files)
    install(FILES ${_barry_bundle_source_files}
      DESTINATION "${_barry_install_bundle}/Contents/${_barry_arch}")
  endif()
endfunction()
