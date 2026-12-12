# Cross-compile to macOS x86_64 with osxcross (o64-clang).
# Used by ports/macos/Dockerfile.

set (CMAKE_SYSTEM_PROCESSOR x86_64)
set (CMAKE_OSX_ARCHITECTURES x86_64)
find_program (CMAKE_C_COMPILER NAMES o64-clang REQUIRED)
find_program (CMAKE_CXX_COMPILER NAMES o64-clang++ REQUIRED)
set (CMAKE_OBJC_COMPILER "${CMAKE_C_COMPILER}")
set (CMAKE_OBJCXX_COMPILER "${CMAKE_CXX_COMPILER}")
set (CMAKE_ASM_COMPILER "${CMAKE_C_COMPILER}")

include (${CMAKE_CURRENT_LIST_DIR}/osxcross-common.cmake)
