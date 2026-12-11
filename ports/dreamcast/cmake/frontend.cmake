set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional DREAMCAST static libretro core")
set (ROMBUNDLER_DREAMCAST_ROM "" CACHE FILEPATH "Optional ROM to package with the DREAMCAST application")
set (_platform "${CMAKE_CURRENT_LIST_DIR}/../src")
list (REMOVE_ITEM ROMBUNDLER_SOURCES src/video.c)
set (ROMBUNDLER_PLATFORM_INCLUDES "${CMAKE_SOURCE_DIR}/src/platforms/static")
set (ROMBUNDLER_PLATFORM_SOURCES
  "${_platform}/platform.c" "${CMAKE_SOURCE_DIR}/src/platforms/sdl/media.c"
)
if (ROMBUNDLER_CORE_LIBRARY)
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${CMAKE_SOURCE_DIR}/src/platforms/static/libretro_compat.c")
else ()
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${CMAKE_SOURCE_DIR}/src/dummy_core.c")
endif ()
rombundler_add_frontend ()
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_SOFTWARE_VIDEO=1 ROMBUNDLER_DREAMCAST=1
  ROMBUNDLER_APP_DIRECTORY_INIT=dreamcast_set_app_directory
  ROMBUNDLER_LIBRETRO_PATH_HELPERS=1
)
include (FetchContent)
set (SDL_SHARED OFF CACHE BOOL "" FORCE)
set (SDL_STATIC ON CACHE BOOL "" FORCE)
foreach (_option SYSTEM_ICONV OPENGL OPENGLES RENDER_GPU HIDAPI VIRTUAL_JOYSTICK TESTS TEST_LIBRARY)
  set (SDL_${_option} OFF CACHE BOOL "" FORCE)
endforeach ()
FetchContent_Declare (sdl3 GIT_REPOSITORY https://github.com/GPF/SDL.git GIT_TAG dreamcastSDL3 GIT_SHALLOW TRUE)
FetchContent_MakeAvailable (sdl3)
include ("${CMAKE_CURRENT_LIST_DIR}/sdl-compat.cmake")
target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY} SDL3::SDL3-static pthread m)
set_target_properties (rombundler PROPERTIES SUFFIX ".elf" POSITION_INDEPENDENT_CODE OFF)

set (_rom "${ROMBUNDLER_DREAMCAST_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_app "${CMAKE_CURRENT_BINARY_DIR}/package")
set (_rom_command)
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported DREAMCAST ROM filename extension: ${_extension}")
  endif ()
  set (DREAMCAST_ROM_PATH "game${_extension}")
  set (_rom_command COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${_rom}" "${_app}/${DREAMCAST_ROM_PATH}")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (ROMBUNDLER_INSTALL_PLATFORM "Dreamcast")
set (ROMBUNDLER_INSTALL_STEPS "Open ROMBundler.cdi in a Dreamcast emulator.")
set (ROMBUNDLER_INSTALL_DATA "ROMBundler keeps config, SRAM and logs in the application folder.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native Dreamcast homebrew package with a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/dreamcast.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/toolchain.LICENSE")

find_program (MKDCDISC mkdcdisc HINTS /opt/toolchains/dc/bin REQUIRED)
add_custom_command (
  OUTPUT "${STAGE_DIR}/ROMBundler.cdi"
  COMMAND "${CMAKE_COMMAND}" -E rm -rf "${_app}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${_app}"
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different config.ini "${_app}/config.ini"
  ${_rom_command}
  COMMAND "${MKDCDISC}" -n "ROM Bundler" -a "ROM Bundler" -N
    -e "$<TARGET_FILE:rombundler>" -D "${_app}" -o "${STAGE_DIR}/ROMBundler.cdi"
  DEPENDS rombundler "${CMAKE_CURRENT_BINARY_DIR}/config.ini" ${_rom}
  VERBATIM
)
add_custom_target (dreamcast_cdi ALL DEPENDS "${STAGE_DIR}/ROMBundler.cdi")
