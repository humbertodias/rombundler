set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional PSP static libretro core")
set (ROMBUNDLER_PSP_ROM "" CACHE FILEPATH "Optional ROM to package with the PSP application")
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
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_SOFTWARE_VIDEO=1 ROMBUNDLER_PSP=1
  ROMBUNDLER_APP_DIRECTORY_INIT=psp_set_app_directory
  ROMBUNDLER_LIBRETRO_PATH_HELPERS=1
)
target_compile_options (rombundler PRIVATE -G0)
find_package (SDL3 CONFIG REQUIRED)
target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY} SDL3::SDL3-static pspdebug psppower)
set_target_properties (rombundler PROPERTIES SUFFIX ".elf" POSITION_INDEPENDENT_CODE OFF)

set (_rom "${ROMBUNDLER_PSP_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_rom_command)
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported PSP ROM filename extension: ${_extension}")
  endif ()
  set (PSP_ROM_PATH "game${_extension}")
  set (_rom_command COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${_rom}" "${STAGE_DIR}/${PSP_ROM_PATH}")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (ROMBUNDLER_INSTALL_PLATFORM "PlayStation Portable")
set (ROMBUNDLER_INSTALL_STEPS "Copy EBOOT.PBP, config.ini and your ROM to PSP/GAME/ROMBundler.")
set (ROMBUNDLER_INSTALL_DATA "ROMBundler keeps config, SRAM and logs in the application folder.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native PSP homebrew EBOOT.PBP with a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/psp.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/toolchain.LICENSE")

add_custom_command (
  OUTPUT "${STAGE_DIR}/EBOOT.PBP" "${STAGE_DIR}/config.ini"
  COMMAND "${CMAKE_COMMAND}" -E copy "$<TARGET_FILE:rombundler>" rombundler-pbp.elf
  COMMAND psp-fixup-imports rombundler-pbp.elf
  COMMAND mksfoex -d MEMSIZE=1 "ROM Bundler" PARAM.SFO
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different config.ini "${STAGE_DIR}/config.ini"
  ${_rom_command}
  COMMAND pack-pbp "${STAGE_DIR}/EBOOT.PBP" PARAM.SFO NULL NULL NULL NULL NULL rombundler-pbp.elf NULL
  DEPENDS rombundler "${CMAKE_CURRENT_BINARY_DIR}/config.ini" ${_rom}
  VERBATIM
)
add_custom_target (psp_pbp ALL DEPENDS "${STAGE_DIR}/EBOOT.PBP" "${STAGE_DIR}/config.ini")
