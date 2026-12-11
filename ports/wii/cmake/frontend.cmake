set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional WII static libretro core")
set (ROMBUNDLER_WII_ROM "" CACHE FILEPATH "Optional ROM to package with the WII application")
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
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_SOFTWARE_VIDEO=1 ROMBUNDLER_WII=1
  ROMBUNDLER_APP_DIRECTORY_INIT=wii_set_app_directory
  ROMBUNDLER_LIBRETRO_PATH_HELPERS=1
)
include (FetchContent)
set (SDL_SHARED OFF CACHE BOOL "" FORCE)
set (SDL_STATIC ON CACHE BOOL "" FORCE)
foreach (_option SYSTEM_ICONV OPENGL OPENGLES RENDER_GPU HIDAPI VIRTUAL_JOYSTICK TESTS TEST_LIBRARY)
  set (SDL_${_option} OFF CACHE BOOL "" FORCE)
endforeach ()
# The libogc compile-only probes find headers for APIs absent at link time.
foreach (_check HAVE_SIGACTION HAVE_FDATASYNC HAVE_PTHREAD_SETNAME_NP)
  set (${_check} OFF CACHE BOOL "" FORCE)
endforeach ()
FetchContent_Declare (sdl3
  GIT_REPOSITORY https://github.com/lucaspcamargo/SDL3-libogc2.git
  GIT_TAG fixes
  GIT_SHALLOW TRUE
)
FetchContent_MakeAvailable (sdl3)
target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY} SDL3::SDL3-static
  "-Wl,--start-group" wiiuse bte wiikeyboard aesnd fat ogc m "-Wl,--end-group"
)
set_target_properties (rombundler PROPERTIES SUFFIX ".elf" POSITION_INDEPENDENT_CODE OFF)

set (_rom "${ROMBUNDLER_WII_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_app "${STAGE_DIR}/apps/rombundler")
set (_rom_command)
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported WII ROM filename extension: ${_extension}")
  endif ()
  set (WII_ROM_PATH "game${_extension}")
  set (_rom_command COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${_rom}" "${_app}/${WII_ROM_PATH}")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (ROMBUNDLER_INSTALL_PLATFORM "Nintendo Wii")
set (ROMBUNDLER_INSTALL_STEPS "Copy the apps folder to your SD card and start ROM Bundler in the Homebrew Channel.")
set (ROMBUNDLER_INSTALL_DATA "ROMBundler keeps config, SRAM and logs in the application folder.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native Wii homebrew DOL with a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/wii.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/toolchain.LICENSE")

add_custom_command (
  OUTPUT "${_app}/boot.dol" "${_app}/config.ini"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${_app}"
  COMMAND elf2dol "$<TARGET_FILE:rombundler>" "${_app}/boot.dol"
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different config.ini "${_app}/config.ini"
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${CMAKE_CURRENT_LIST_DIR}/../assets/meta.xml" "${_app}/meta.xml"
  ${_rom_command}
  DEPENDS rombundler "${CMAKE_CURRENT_BINARY_DIR}/config.ini" "${CMAKE_CURRENT_LIST_DIR}/../assets/meta.xml" ${_rom}
  VERBATIM
)
add_custom_target (wii_dol ALL DEPENDS "${_app}/boot.dol" "${_app}/config.ini")
