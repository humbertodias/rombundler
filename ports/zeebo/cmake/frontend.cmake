set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional ZEEBO static libretro core")
set (ROMBUNDLER_ZEEBO_ROM "" CACHE FILEPATH "Optional ROM to package with the ZEEBO application")
set (_platform "${CMAKE_CURRENT_LIST_DIR}/../src")
list (REMOVE_ITEM ROMBUNDLER_SOURCES src/video.c)
set (ROMBUNDLER_PLATFORM_INCLUDES "${CMAKE_SOURCE_DIR}/src/platforms/static")
set (ROMBUNDLER_PLATFORM_SOURCES
  "${_platform}/platform.c"
)
if (ROMBUNDLER_CORE_LIBRARY)
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${CMAKE_SOURCE_DIR}/src/platforms/static/libretro_compat.c")
else ()
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${CMAKE_SOURCE_DIR}/src/dummy_core.c")
endif ()
rombundler_add_frontend ()
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_SOFTWARE_VIDEO=1 ROMBUNDLER_ZEEBO=1)
target_sources (rombundler PRIVATE
  "${_platform}/applet.c" "${_platform}/zeebo_file.c" "${_platform}/zeebo_posix.c"
  "${_platform}/zeebo_time.c" "${_platform}/zeebo_dirent.c"
)
target_include_directories (rombundler PRIVATE "${_platform}/include")
find_program (PYTHON python3 REQUIRED)
execute_process (
  COMMAND "${PYTHON}" "${CMAKE_CURRENT_LIST_DIR}/../scripts/zeebo-elf2mod-script.py"
    /opt/brew-toolset/bin/elf2mod/src/gnu/elf2mod.x "${CMAKE_CURRENT_BINARY_DIR}/elf2mod-zeebo.x"
  COMMAND_ERROR_IS_FATAL ANY
)
target_link_options (rombundler PRIVATE
  -nostartfiles "-Wl,--undefined=AEEMod_Load,--emit-relocs,-e,AEEMod_Load,-T,${CMAKE_CURRENT_BINARY_DIR}/elf2mod-zeebo.x"
)
target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY} m)
set_target_properties (rombundler PROPERTIES SUFFIX ".elf" POSITION_INDEPENDENT_CODE OFF)

set (_rom "${ROMBUNDLER_ZEEBO_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_app "${STAGE_DIR}/mod/rbnd")
set (_rom_command)
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported ZEEBO ROM filename extension: ${_extension}")
  endif ()
  set (ZEEBO_ROM_PATH "game${_extension}")
  set (_rom_command COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${_rom}" "${_app}/${ZEEBO_ROM_PATH}")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (ROMBUNDLER_INSTALL_PLATFORM "Zeebo")
set (ROMBUNDLER_INSTALL_STEPS "Copy the staged folder to a writable device and load the rbnd module in your BREW environment.")
set (ROMBUNDLER_INSTALL_DATA "ROMBundler keeps config, SRAM and logs in the application folder.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native ZEEBO homebrew ELF with a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/zeebo.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/toolchain.LICENSE")


add_custom_command (
  OUTPUT "${_app}/rbnd.mod" "${_app}/config.ini"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${_app}/udata" "${STAGE_DIR}/mif"
  COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_CURRENT_LIST_DIR}/../assets/rbnd.mif" "${STAGE_DIR}/mif/rbnd.mif"
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different config.ini "${_app}/config.ini"
  ${_rom_command}
  COMMAND "${PYTHON}" "${CMAKE_CURRENT_LIST_DIR}/../scripts/zeebo-elf2mod-prep.py" "$<TARGET_FILE:rombundler>" rbnd.modin.elf
  COMMAND "${CMAKE_COMMAND}" -E env WINEDEBUG=-all "WINEPREFIX=${CMAKE_CURRENT_BINARY_DIR}/wine"
    wine /opt/brew-toolset/bin/elf2mod.exe -output "${_app}/rbnd.mod" rbnd.modin.elf
  DEPENDS rombundler "${CMAKE_CURRENT_BINARY_DIR}/config.ini" "${CMAKE_CURRENT_LIST_DIR}/../assets/rbnd.mif"
    "${CMAKE_CURRENT_LIST_DIR}/../scripts/zeebo-elf2mod-prep.py" ${_rom}
  VERBATIM
)
add_custom_target (zeebo_app ALL DEPENDS "${_app}/rbnd.mod" "${_app}/config.ini")
