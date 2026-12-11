if (NOT ROMBUNDLER_PORT AND NOT (PLATFORM_PS2))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "PS2")
set (ROMBUNDLER_ARCH "mips")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/PlayStation2.cmake")
