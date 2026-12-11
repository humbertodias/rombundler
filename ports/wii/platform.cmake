if (NOT ROMBUNDLER_PORT AND NOT (NINTENDO_WII))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Wii")
set (ROMBUNDLER_ARCH "powerpc")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/NintendoWii.cmake")
