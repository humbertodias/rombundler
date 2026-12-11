if (NOT ROMBUNDLER_PORT AND NOT (VITA OR PLAYSTATION_VITA))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Vita")
set (ROMBUNDLER_ARCH "arm")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/PlayStationVita.cmake")
