set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional XBOX360 static libretro core")
set (ROMBUNDLER_XBOX360_ROM "" CACHE FILEPATH "Optional ROM to package with the XBOX360 application")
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
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_SOFTWARE_VIDEO=1 ROMBUNDLER_XBOX360=1)
find_library (XENON xenon PATHS "${DEVKITXENON}/usr/lib" NO_DEFAULT_PATH REQUIRED)
find_library (XENON_FAT fat PATHS "${DEVKITXENON}/usr/lib" NO_DEFAULT_PATH REQUIRED)
target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY}
  "-Wl,--start-group" "${XENON_FAT}" "${XENON}" m "-Wl,--end-group"
)
set_target_properties (rombundler PROPERTIES SUFFIX ".elf" POSITION_INDEPENDENT_CODE OFF)

set (_rom "${ROMBUNDLER_XBOX360_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_app "${STAGE_DIR}/rombundler")
set (_rom_command)
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported XBOX360 ROM filename extension: ${_extension}")
  endif ()
  set (XBOX360_ROM_PATH "game${_extension}")
  set (_rom_command COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${_rom}" "${_app}/${XBOX360_ROM_PATH}")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (ROMBUNDLER_INSTALL_PLATFORM "Xbox 360")
set (ROMBUNDLER_INSTALL_STEPS "Copy the staged folder to a writable device and launch xenon.elf from XeLL.")
set (ROMBUNDLER_INSTALL_DATA "ROMBundler keeps config, SRAM and logs in the application folder.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native XBOX360 homebrew ELF with a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/xbox360.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/toolchain.LICENSE")

add_custom_command (
  OUTPUT "${STAGE_DIR}/xenon.elf" "${_app}/config.ini"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${_app}"
  COMMAND "${CMAKE_OBJCOPY}" -O elf32-powerpc --adjust-vma 0x80000000
    "$<TARGET_FILE:rombundler>" "${STAGE_DIR}/xenon.elf"
  COMMAND "${CMAKE_STRIP}" "${STAGE_DIR}/xenon.elf"
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different config.ini "${_app}/config.ini"
  ${_rom_command}
  DEPENDS rombundler "${CMAKE_CURRENT_BINARY_DIR}/config.ini" ${_rom}
  VERBATIM
)
add_custom_target (xbox360_elf ALL DEPENDS "${STAGE_DIR}/xenon.elf" "${_app}/config.ini")
