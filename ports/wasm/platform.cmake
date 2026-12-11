if (NOT ROMBUNDLER_PORT AND NOT (EMSCRIPTEN))
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "WASM")
set (ROMBUNDLER_ARCH "wasm32")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/WebAssembly.cmake")
