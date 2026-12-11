if (NOT ROMBUNDLER_PORT AND NOT (PLATFORM_XBOX360))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Xbox360")
set (ROMBUNDLER_ARCH "powerpc")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Xbox360.cmake")
