if (NOT ROMBUNDLER_PORT AND NOT (PLATFORM_ZEEBO))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Zeebo")
set (ROMBUNDLER_ARCH "arm")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Zeebo.cmake")
