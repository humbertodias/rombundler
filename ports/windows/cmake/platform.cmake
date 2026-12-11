if (NOT ROMBUNDLER_PORT AND NOT (WIN32))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Windows")
set (ROMBUNDLER_ARCH "x86_64")
set (ROMBUNDLER_PLATFORM_FILE "${ROMBUNDLER_SHARED_DIR}/cmake/platforms/Desktop.cmake")
