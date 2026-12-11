if (NOT ROMBUNDLER_PORT AND NOT (PLATFORM_PS3))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "PS3")
set (ROMBUNDLER_ARCH "ppu")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/PlayStation3.cmake")
