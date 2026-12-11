if (NOT ROMBUNDLER_PORT AND NOT (PLATFORM_PANDORA))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Pandora")
set (ROMBUNDLER_ARCH "arm")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Pandora.cmake")
