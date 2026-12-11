cmake_minimum_required (VERSION 3.24)

project (rombundler C CXX)

set (CMAKE_C_STANDARD 11)
set (CMAKE_POSITION_INDEPENDENT_CODE ON)
set (ROMBUNDLER_VERSION "devel" CACHE STRING "Bundle version string")
set (ROMBUNDLER_CORE_NAME "dummy" CACHE STRING "Core label in dist folder names")
set (ROMBUNDLER_SHARED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ports/shared")

include ("${ROMBUNDLER_SHARED_DIR}/cmake/Package.cmake")

if (ROMBUNDLER_PORT)
  if (NOT ROMBUNDLER_PORT MATCHES "^[a-z][a-z0-9]*$" OR
      NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/ports/${ROMBUNDLER_PORT}/cmake/platform.cmake")
    message (FATAL_ERROR "Unknown ROMBundler port: ${ROMBUNDLER_PORT}")
  endif ()
  include ("${CMAKE_CURRENT_SOURCE_DIR}/ports/${ROMBUNDLER_PORT}/cmake/platform.cmake")
else ()
  # Direct CMake and the existing presets can still use toolchain detection.
  file (GLOB _port_modules CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/ports/*/cmake/platform.cmake")
  list (REMOVE_ITEM _port_modules
    "${CMAKE_CURRENT_SOURCE_DIR}/ports/linux/cmake/platform.cmake"
    "${CMAKE_CURRENT_SOURCE_DIR}/ports/macos/cmake/platform.cmake"
    "${CMAKE_CURRENT_SOURCE_DIR}/ports/windows/cmake/platform.cmake"
  )
  list (APPEND _port_modules
    "${CMAKE_CURRENT_SOURCE_DIR}/ports/windows/cmake/platform.cmake"
    "${CMAKE_CURRENT_SOURCE_DIR}/ports/macos/cmake/platform.cmake"
    "${CMAKE_CURRENT_SOURCE_DIR}/ports/linux/cmake/platform.cmake"
  )
  foreach (_port_module IN LISTS _port_modules)
    include ("${_port_module}")
    if (ROMBUNDLER_PLATFORM_FILE)
      break ()
    endif ()
  endforeach ()
endif ()
if (NOT ROMBUNDLER_PLATFORM_FILE)
  message (FATAL_ERROR "No frontend module configured for ROMBundler port: ${ROMBUNDLER_PORT}")
endif ()

set (ROMBUNDLER_SOURCES
  src/main.c
  src/config.c
  src/core.c
  src/video.c
  src/options.c
  src/ini.c
  src/utils.c
  src/srm.c
)

# No git version: repeated builds replace dist/ROMBundler-<port>-<core>-<arch>.
set (BUNDLE_NAME "ROMBundler-${ROMBUNDLER_PORT_OS}-${ROMBUNDLER_CORE_NAME}-${ROMBUNDLER_ARCH}")
set (DIST_DIR "${CMAKE_SOURCE_DIR}/dist")
set (STAGE_DIR "${DIST_DIR}/${BUNDLE_NAME}")

include ("${ROMBUNDLER_PLATFORM_FILE}")
