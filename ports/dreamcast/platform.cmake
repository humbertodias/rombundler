if (NOT ROMBUNDLER_PORT AND NOT (PLATFORM_DREAMCAST))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Dreamcast")
set (ROMBUNDLER_ARCH "sh4")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Dreamcast.cmake")
