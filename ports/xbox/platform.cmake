if (NOT ROMBUNDLER_PORT AND NOT (PLATFORM_XBOX))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Xbox")
set (ROMBUNDLER_ARCH "i386")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Xbox.cmake")
