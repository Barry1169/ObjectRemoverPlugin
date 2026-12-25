# SPDX-License-Identifier: MIT
# Compatibility install rules for older BarryBgRemover (formerly ObjectRemoverPlugin) build scripts.
#
# Current workspace and standalone builds use Shared/cmake/BarryPlugin.cmake and
# barry_add_plugin(). This file remains only for projects which still include
# BundleLayout directly. Keep the original install-prefix semantics: with no
# OFX_INSTALL_BUNDLE_ROOT, `cmake --install ... --prefix <dir>` installs
# <dir>/<Name>.ofx.bundle (not <dir>/bundle/<Name>.ofx.bundle).

if(NOT DEFINED OFX_PLUGIN_NAME)
  set(OFX_PLUGIN_NAME "AiBgRemover")
endif()
if(TARGET BarryBgRemover)
  set(_aibgr_plugin_target BarryBgRemover)
elseif(TARGET "${OFX_PLUGIN_NAME}")
  set(_aibgr_plugin_target "${OFX_PLUGIN_NAME}")
else()
  message(FATAL_ERROR "BundleLayout.cmake requires the 'BarryBgRemover' or '${OFX_PLUGIN_NAME}' target")
endif()

if(WIN32)
  set(AIBGR_ARCH_DIR "Win64")
elseif(APPLE)
  set(AIBGR_ARCH_DIR "MacOS")
else()
  set(AIBGR_ARCH_DIR "Linux-x86-64")
endif()
set(AIBGR_BUNDLE_NAME "${OFX_PLUGIN_NAME}.ofx.bundle")
set(AIBGR_BUNDLE_STAGING "${CMAKE_BINARY_DIR}/bundle/${AIBGR_BUNDLE_NAME}")

if(OFX_INSTALL_BUNDLE_ROOT)
  set(_aibgr_install_bundle "${OFX_INSTALL_BUNDLE_ROOT}/${AIBGR_BUNDLE_NAME}")
else()
  set(_aibgr_install_bundle "${AIBGR_BUNDLE_NAME}")
endif()

# Older projects did not have a plist template. When the workspace template is
# present, provide the same complete bundle as the shared helper; otherwise keep
# the original target/notice install behavior rather than failing configuration.
set(_aibgr_plist_template "${CMAKE_CURRENT_SOURCE_DIR}/resources/Info.plist.in")
if(EXISTS "${_aibgr_plist_template}")
  if(NOT DEFINED PLUGIN_VERSION)
    set(PLUGIN_VERSION "${PROJECT_VERSION}")
  endif()
  if(NOT DEFINED PLUGIN_NAME)
    set(PLUGIN_NAME "${OFX_PLUGIN_NAME}")
  endif()
  if(NOT DEFINED PLUGIN_EXE)
    set(PLUGIN_EXE "${OFX_PLUGIN_NAME}.ofx")
  endif()
  if(NOT DEFINED BUNDLE_IDENTIFIER)
    if(DEFINED AIBGR_PLUGIN_UNIQUE_ID)
      set(BUNDLE_IDENTIFIER "${AIBGR_PLUGIN_UNIQUE_ID}")
    else()
      set(BUNDLE_IDENTIFIER "com.hirdesh1729.aibgremover")
    endif()
  endif()
  if(NOT DEFINED BUNDLE_SIGNATURE)
    set(BUNDLE_SIGNATURE "????")
  endif()
  file(MAKE_DIRECTORY "${AIBGR_BUNDLE_STAGING}/Contents")
  set(_aibgr_plist "${AIBGR_BUNDLE_STAGING}/Contents/Info.plist")
  configure_file("${_aibgr_plist_template}" "${_aibgr_plist}" @ONLY)
  install(FILES "${_aibgr_plist}"
    DESTINATION "${_aibgr_install_bundle}/Contents")
endif()

install(TARGETS "${_aibgr_plugin_target}"
  RUNTIME DESTINATION "${_aibgr_install_bundle}/Contents/${AIBGR_ARCH_DIR}"
  LIBRARY DESTINATION "${_aibgr_install_bundle}/Contents/${AIBGR_ARCH_DIR}")
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/packaging/THIRD_PARTY_LICENSES.txt"
  DESTINATION "${_aibgr_install_bundle}/Contents/${AIBGR_ARCH_DIR}")

# Retain the original Windows reminder for projects that include this module
# directly. The workspace helper has its own staging and export checks.
if(WIN32)
  add_custom_command(TARGET "${_aibgr_plugin_target}" POST_BUILD
    COMMAND "${CMAKE_COMMAND}" -E echo
      "Built $<TARGET_FILE:${_aibgr_plugin_target}>"
    COMMAND "${CMAKE_COMMAND}" -E echo
      "  Verify exports:    dumpbin /exports $<TARGET_FILE_NAME:${_aibgr_plugin_target}>"
    COMMAND "${CMAKE_COMMAND}" -E echo
      "  Expect EXACTLY:    OfxGetNumberOfPlugins  OfxGetPlugin"
    COMMAND "${CMAKE_COMMAND}" -E echo
      "  OfxSetHost is NOT required; close Resolve before installing."
    VERBATIM)
endif()
