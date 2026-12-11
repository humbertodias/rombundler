if (NOT ROMBUNDLER_PORT AND NOT (NINTENDO_SWITCH))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Switch")
set (ROMBUNDLER_ARCH "aarch64")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/NintendoSwitch.cmake")
