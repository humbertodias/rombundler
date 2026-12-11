set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional PS3 static libretro core")
set (ROMBUNDLER_PS3_ROM "" CACHE FILEPATH "Optional ROM to package with the PS3 application")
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
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_SOFTWARE_VIDEO=1 ROMBUNDLER_PS3=1)
include (FetchContent)
set (SDL_SHARED OFF CACHE BOOL "" FORCE)
set (SDL_STATIC ON CACHE BOOL "" FORCE)
foreach (_option SYSTEM_ICONV OPENGL OPENGLES RENDER_GPU GPU HIDAPI VIRTUAL_JOYSTICK CAMERA HAPTIC SENSOR TESTS TEST_LIBRARY)
  set (SDL_${_option} OFF CACHE BOOL "" FORCE)
endforeach ()
FetchContent_Declare (sdl3
  GIT_REPOSITORY https://github.com/onesixromcom/SDL.git
  GIT_TAG ps3
  GIT_SHALLOW TRUE
)
foreach (_check HAVE_FDATASYNC HAVE_GETHOSTNAME HAVE_SYSCONF HAVE_GETPAGESIZE)
  set (${_check} OFF CACHE BOOL "" FORCE)
endforeach ()
FetchContent_MakeAvailable (sdl3)
target_link_libraries (SDL3-static PUBLIC gcm_sys rsx sysutil io audio rt lv2 m z)

target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY} SDL3::SDL3-static
  "-Wl,--start-group" gcm_sys rsx sysutil io audio rt lv2 m z "-Wl,--end-group"
)
set_target_properties (rombundler PROPERTIES SUFFIX ".elf" POSITION_INDEPENDENT_CODE OFF)

set (_rom "${ROMBUNDLER_PS3_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_app "${STAGE_DIR}")
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported PS3 ROM filename extension: ${_extension}")
  endif ()
  set (PS3_ROM_PATH "game${_extension}")

endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (ROMBUNDLER_INSTALL_PLATFORM "PlayStation 3")
set (ROMBUNDLER_INSTALL_STEPS "Install ROMBundler.pkg on your homebrew PS3.")
set (ROMBUNDLER_INSTALL_DATA "ROMBundler keeps config, SRAM and logs in the application folder.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native PS3 homebrew PKG with a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/ps3.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/toolchain.LICENSE")

add_custom_command (
  OUTPUT "${STAGE_DIR}/ROMBundler.pkg"
  COMMAND bash "${CMAKE_CURRENT_LIST_DIR}/../scripts/package.sh" "$<TARGET_FILE:rombundler>"
    "${CMAKE_CURRENT_BINARY_DIR}/config.ini" "${_rom}" "${PS3_ROM_PATH}"
    "${STAGE_DIR}/ROMBundler.pkg" "${CMAKE_CURRENT_LIST_DIR}/../assets"
  DEPENDS rombundler "${CMAKE_CURRENT_BINARY_DIR}/config.ini" "${CMAKE_CURRENT_LIST_DIR}/../scripts/package.sh" "${CMAKE_CURRENT_LIST_DIR}/../assets/sfo.xml" ${_rom}
  VERBATIM
)
add_custom_target (ps3_pkg ALL DEPENDS "${STAGE_DIR}/ROMBundler.pkg")
