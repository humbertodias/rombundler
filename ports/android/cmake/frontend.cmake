set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional Android ARM64 static libretro core")
set (ROMBUNDLER_ANDROID_ROM "" CACHE FILEPATH "Optional ROM to package in the Android app")
set (_platform "${CMAKE_CURRENT_LIST_DIR}/../src")
list (REMOVE_ITEM ROMBUNDLER_SOURCES src/video.c)

include (FetchContent)
set (SDL_SHARED ON CACHE BOOL "" FORCE)
set (SDL_STATIC OFF CACHE BOOL "" FORCE)
set (SDL_HIDAPI OFF CACHE BOOL "" FORCE)
set (SDL_TESTS OFF CACHE BOOL "" FORCE)
set (SDL_TEST_LIBRARY OFF CACHE BOOL "" FORCE)
FetchContent_Declare (sdl3 GIT_REPOSITORY https://github.com/libsdl-org/SDL.git GIT_TAG release-3.4.14 GIT_SHALLOW TRUE)
FetchContent_MakeAvailable (sdl3)

add_library (rombundler SHARED ${ROMBUNDLER_SOURCES}
  "${_platform}/platform.c" "${CMAKE_SOURCE_DIR}/src/platforms/sdl/media.c"
)
if (ROMBUNDLER_CORE_LIBRARY)
  target_sources (rombundler PRIVATE "${CMAKE_SOURCE_DIR}/src/platforms/static/libretro_compat.c")
else ()
  target_sources (rombundler PRIVATE "${CMAKE_SOURCE_DIR}/src/dummy_core.c")
endif ()
target_include_directories (rombundler PRIVATE
  "${CMAKE_SOURCE_DIR}/src" "${CMAKE_SOURCE_DIR}/include" "${CMAKE_SOURCE_DIR}/src/platforms/static"
)
set_target_properties (rombundler PROPERTIES OUTPUT_NAME main)
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_ANDROID=1 ROMBUNDLER_SOFTWARE_VIDEO=1)
target_compile_options (rombundler PRIVATE -Wall)
target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY} SDL3::SDL3 android log)

set (_rom "${ROMBUNDLER_ANDROID_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_apk_work "${CMAKE_CURRENT_BINARY_DIR}/apk")
set (_assets "${_apk_work}/app/src/main/assets")
set (_libs "${_apk_work}/app/src/main/jniLibs/arm64-v8a")
set (_rom_command)
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported Android ROM filename extension: ${_extension}")
  endif ()
  set (ANDROID_ROM_PATH "game${_extension}")
  set (_rom_command COMMAND "${CMAKE_COMMAND}" -E copy "${_rom}" "${_assets}/${ANDROID_ROM_PATH}")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)
file (GLOB_RECURSE _gradle CONFIGURE_DEPENDS LIST_DIRECTORIES false "${CMAKE_CURRENT_LIST_DIR}/../packaging/gradle/*")
find_program (GRADLE gradle REQUIRED)
set (ROMBUNDLER_INSTALL_PLATFORM "Android ARM64")
set (ROMBUNDLER_INSTALL_STEPS "Install ROMBundler.apk on an ARM64 Android device.")
set (ROMBUNDLER_INSTALL_DATA "The application extracts the bundled ROM and config into private app storage.")
set (ROMBUNDLER_INSTALL_LAYOUT "Android APK with the SDL3 activity and a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/android.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/toolchain.LICENSE")

add_custom_command (
  OUTPUT "${STAGE_DIR}/ROMBundler.apk"
  COMMAND "${CMAKE_COMMAND}" -E rm -rf "${_apk_work}"
  COMMAND "${CMAKE_COMMAND}" -E copy_directory "${CMAKE_CURRENT_LIST_DIR}/../packaging/gradle" "${_apk_work}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${_assets}" "${_libs}"
  COMMAND "${CMAKE_COMMAND}" -E copy_directory
    "${sdl3_SOURCE_DIR}/android-project/app/src/main/java" "${_apk_work}/app/src/main/java"
  COMMAND "${CMAKE_COMMAND}" -E copy "$<TARGET_FILE:rombundler>" "${_libs}/libmain.so"
  COMMAND "${CMAKE_COMMAND}" -E copy "$<TARGET_FILE:SDL3-shared>" "${_libs}/libSDL3.so"
  COMMAND "${CMAKE_COMMAND}" -E copy config.ini "${_assets}/config.ini"
  ${_rom_command}
  COMMAND "${CMAKE_COMMAND}" -E env "GRADLE_USER_HOME=${CMAKE_CURRENT_BINARY_DIR}/gradle-cache"
    "${GRADLE}" -p "${_apk_work}" --no-daemon --no-watch-fs assembleDebug
  COMMAND "${CMAKE_COMMAND}" -E copy "${_apk_work}/app/build/outputs/apk/debug/app-debug.apk" "${STAGE_DIR}/ROMBundler.apk"
  DEPENDS rombundler SDL3-shared "${CMAKE_CURRENT_BINARY_DIR}/config.ini" ${_gradle} ${_rom}
  VERBATIM
)
add_custom_target (android_apk ALL DEPENDS "${STAGE_DIR}/ROMBundler.apk")
