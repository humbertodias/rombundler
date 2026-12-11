cmake_minimum_required (VERSION 3.24)

project (rombundler C CXX)

set (CMAKE_C_STANDARD 11)
set (CMAKE_POSITION_INDEPENDENT_CODE ON)
set (ROMBUNDLER_VERSION "devel" CACHE STRING "Bundle version string")
set (ROMBUNDLER_CORE_NAME "dummy" CACHE STRING "Core label in dist folder names")

include ("${CMAKE_SOURCE_DIR}/cmake/Package.cmake")

if (ROMBUNDLER_PS5)
  set (ROMBUNDLER_PORT_OS "PS5")
  set (ROMBUNDLER_ARCH "x86_64")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/PlayStation5.cmake")
elseif (ROMBUNDLER_PS4)
  set (ROMBUNDLER_PORT_OS "PS4")
  set (ROMBUNDLER_ARCH "x86_64")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/PlayStation4.cmake")
elseif (PLATFORM_DREAMCAST)
  set (ROMBUNDLER_PORT_OS "Dreamcast")
  set (ROMBUNDLER_ARCH "sh4")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Dreamcast.cmake")
elseif (PLATFORM_XBOX360)
  set (ROMBUNDLER_PORT_OS "Xbox360")
  set (ROMBUNDLER_ARCH "powerpc")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Xbox360.cmake")
elseif (PLATFORM_XBOX)
  set (ROMBUNDLER_PORT_OS "Xbox")
  set (ROMBUNDLER_ARCH "i386")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Xbox.cmake")
elseif (PLATFORM_ZEEBO)
  set (ROMBUNDLER_PORT_OS "Zeebo")
  set (ROMBUNDLER_ARCH "arm")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Zeebo.cmake")
elseif (PLATFORM_PS3)
  set (ROMBUNDLER_PORT_OS "PS3")
  set (ROMBUNDLER_ARCH "ppu")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/PlayStation3.cmake")
elseif (NINTENDO_SWITCH)
  set (ROMBUNDLER_PORT_OS "Switch")
  set (ROMBUNDLER_ARCH "aarch64")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/NintendoSwitch.cmake")
elseif (VITA OR PLAYSTATION_VITA)
  set (ROMBUNDLER_PORT_OS "Vita")
  set (ROMBUNDLER_ARCH "arm")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/PlayStationVita.cmake")
elseif (EMSCRIPTEN)
  set (ROMBUNDLER_PORT_OS "WASM")
  set (ROMBUNDLER_ARCH "wasm32")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/WebAssembly.cmake")
elseif (WIN32)
  set (ROMBUNDLER_PORT_OS "Windows")
  set (ROMBUNDLER_ARCH "x86_64")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Desktop.cmake")
elseif (APPLE)
  set (ROMBUNDLER_PORT_OS "OSX")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Desktop.cmake")
  if (CMAKE_OSX_ARCHITECTURES)
    list (GET CMAKE_OSX_ARCHITECTURES 0 ROMBUNDLER_ARCH)
  elseif (CMAKE_SYSTEM_PROCESSOR MATCHES "arm64|aarch64")
    set (ROMBUNDLER_ARCH "arm64")
  else ()
    set (ROMBUNDLER_ARCH "x86_64")
  endif ()
else ()
  set (ROMBUNDLER_PORT_OS "Linux")
  set (ROMBUNDLER_ARCH "${CMAKE_SYSTEM_PROCESSOR}")
  set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Desktop.cmake")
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
