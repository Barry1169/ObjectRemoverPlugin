# Shared OpenFX SDK discovery for the DaVinciPlugins workspace.
#
# Call after including this file:
#   barry_find_openfx_sdk(<candidate> [<candidate> ...])
#
# Search order:
#   1. -DOFX_SDK_DIR=... (or the legacy -DOPENFX_SDK_DIR=...)
#   2. $OFX_SDK_DIR / $OPENFX_SDK_DIR
#   3. each candidate supplied by the caller
#
# The SDK is a third-party checkout and is deliberately not committed here.
include_guard(GLOBAL)

function(barry_find_openfx_sdk)
  set(_barry_found "")

  # An explicitly supplied path is authoritative.  Do not silently fall back
  # to another SDK when a typo in the command line would build the wrong API.
  if(DEFINED OFX_SDK_DIR AND NOT "${OFX_SDK_DIR}" STREQUAL "")
    if(EXISTS "${OFX_SDK_DIR}/include/ofxImageEffect.h" AND
       EXISTS "${OFX_SDK_DIR}/include/ofxCore.h")
      set(_barry_found "${OFX_SDK_DIR}")
    else()
      message(FATAL_ERROR
        "OpenFX SDK headers were not found under OFX_SDK_DIR='${OFX_SDK_DIR}'.\n"
        "Expected include/ofxImageEffect.h and include/ofxCore.h.\n"
        "Pass -DOFX_SDK_DIR=<path-to-your-openfx-checkout>.")
    endif()
  elseif(DEFINED OPENFX_SDK_DIR AND NOT "${OPENFX_SDK_DIR}" STREQUAL "")
    if(EXISTS "${OPENFX_SDK_DIR}/include/ofxImageEffect.h" AND
       EXISTS "${OPENFX_SDK_DIR}/include/ofxCore.h")
      set(_barry_found "${OPENFX_SDK_DIR}")
    else()
      message(FATAL_ERROR
        "OpenFX SDK headers were not found under OPENFX_SDK_DIR='${OPENFX_SDK_DIR}'.\n"
        "Expected include/ofxImageEffect.h and include/ofxCore.h.")
    endif()
  endif()

  if(NOT _barry_found AND DEFINED ENV{OFX_SDK_DIR} AND NOT "$ENV{OFX_SDK_DIR}" STREQUAL "")
    if(EXISTS "$ENV{OFX_SDK_DIR}/include/ofxImageEffect.h" AND
       EXISTS "$ENV{OFX_SDK_DIR}/include/ofxCore.h")
      set(_barry_found "$ENV{OFX_SDK_DIR}")
    else()
      message(FATAL_ERROR
        "OFX_SDK_DIR environment variable does not contain the OpenFX headers:\n"
        "  $ENV{OFX_SDK_DIR}")
    endif()
  elseif(NOT _barry_found AND DEFINED ENV{OPENFX_SDK_DIR} AND NOT "$ENV{OPENFX_SDK_DIR}" STREQUAL "")
    if(EXISTS "$ENV{OPENFX_SDK_DIR}/include/ofxImageEffect.h" AND
       EXISTS "$ENV{OPENFX_SDK_DIR}/include/ofxCore.h")
      set(_barry_found "$ENV{OPENFX_SDK_DIR}")
    else()
      message(FATAL_ERROR
        "OPENFX_SDK_DIR environment variable does not contain the OpenFX headers:\n"
        "  $ENV{OPENFX_SDK_DIR}")
    endif()
  endif()

  if(NOT _barry_found)
    foreach(_barry_candidate IN LISTS ARGV)
      if(_barry_candidate AND EXISTS "${_barry_candidate}/include/ofxImageEffect.h" AND
         EXISTS "${_barry_candidate}/include/ofxCore.h")
        set(_barry_found "${_barry_candidate}")
        break()
      endif()
    endforeach()
  endif()

  if(NOT _barry_found)
    message(FATAL_ERROR
      "OpenFX SDK not found. Looked for include/ofxImageEffect.h in:\n"
      "  -DOFX_SDK_DIR / $OFX_SDK_DIR\n"
      "  -DOPENFX_SDK_DIR / $OPENFX_SDK_DIR\n"
      "  ${ARGV}\n"
      "Place the SDK in OpenFX/SDK, or pass -DOFX_SDK_DIR=<path>.")
  endif()

  get_filename_component(_barry_found "${_barry_found}" ABSOLUTE)
  set(OFX_SDK_DIR "${_barry_found}" CACHE PATH "Path to the shared OpenFX SDK" FORCE)
  # Keep the original BarryBgRemover (formerly ObjectRemoverPlugin) option name working as an alias.
  set(OPENFX_SDK_DIR "${_barry_found}" CACHE PATH "Path to the shared OpenFX SDK" FORCE)
  set(OPENFX_INCLUDE_DIR "${_barry_found}/include" CACHE PATH "OpenFX header directory" FORCE)
  set(OPENFX_SUPPORT_INCLUDE_DIR "${_barry_found}/Support/include" CACHE PATH "OpenFX Support header directory" FORCE)
  message(STATUS "Using OpenFX SDK: ${_barry_found}")
endfunction()
