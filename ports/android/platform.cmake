if (NOT ROMBUNDLER_PORT AND NOT (ANDROID))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Android")
set (ROMBUNDLER_ARCH "arm64")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Android.cmake")
