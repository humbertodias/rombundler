set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional PS4 static libretro core")
set (ROMBUNDLER_PS4_ROM "" CACHE FILEPATH "Optional ROM to stage in the PS4 package")
set (ROMBUNDLER_PS4_CORE_PACKAGE "" CACHE PATH "Optional libretro package root with system assets")

set (_platform "${CMAKE_CURRENT_LIST_DIR}/../src")
list (REMOVE_ITEM ROMBUNDLER_SOURCES src/video.c)
set (ROMBUNDLER_PLATFORM_SOURCES
  "${_platform}/platform.c"
  "${_platform}/input.c"
  "${_platform}/video.c"
  "${CMAKE_SOURCE_DIR}/src/platforms/playstation/audio.c"
)
if (ROMBUNDLER_CORE_LIBRARY)
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${CMAKE_SOURCE_DIR}/src/platforms/static/libretro_compat.c")
else ()
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${CMAKE_SOURCE_DIR}/src/dummy_core.c")
endif ()
set (ROMBUNDLER_PLATFORM_INCLUDES "${CMAKE_SOURCE_DIR}/src/platforms/static")
rombundler_add_frontend ()
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_PS4=1 ROMBUNDLER_SOFTWARE_VIDEO=1)
set_target_properties (rombundler PROPERTIES SUFFIX ".elf" LINK_DEPENDS "${OO_PS4_TOOLCHAIN}/link.x")
target_link_options (rombundler PRIVATE
  -m elf_x86_64 -pie --script "${OO_PS4_TOOLCHAIN}/link.x" --eh-frame-hdr
  "-L${OO_PS4_TOOLCHAIN}/lib" "${OO_PS4_TOOLCHAIN}/lib/crt1.o"
)
target_link_libraries (rombundler PRIVATE
  ${ROMBUNDLER_CORE_LIBRARY} c kernel pthread ScePad SceUserService SceVideoOut SceAudioOut SceSystemService m
)

set (_rom "${ROMBUNDLER_PS4_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_rom_name "")
if (_rom)
  if (NOT EXISTS "${_rom}" OR IS_DIRECTORY "${_rom}")
    message (FATAL_ERROR "PS4 ROM file does not exist: ${_rom}")
  endif ()
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported PS4 ROM filename extension: ${_extension}")
  endif ()
  set (_rom_name "game${_extension}")
  set (PS4_ROM_PATH "/app0/data/${_rom_name}")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (_package_files)
if (ROMBUNDLER_PS4_CORE_PACKAGE)
  set (_system "${ROMBUNDLER_PS4_CORE_PACKAGE}/system")
  if (NOT IS_DIRECTORY "${_system}")
    message (FATAL_ERROR "Missing system directory in the PS4 core package: ${_system}")
  endif ()
  target_compile_definitions (rombundler PRIVATE ROMBUNDLER_PS4_BUNDLED_SYSTEM=1)
  file (GLOB_RECURSE _package_files CONFIGURE_DEPENDS LIST_DIRECTORIES false "${_system}/*")
  if (EXISTS "${ROMBUNDLER_PS4_CORE_PACKAGE}/LICENSE")
    list (APPEND _package_files "${ROMBUNDLER_PS4_CORE_PACKAGE}/LICENSE")
  endif ()
endif ()

set (_icon "${CMAKE_SOURCE_DIR}/assets/playstation/icon0.png")
set (ROMBUNDLER_INSTALL_PLATFORM "PlayStation 4")
set (ROMBUNDLER_INSTALL_STEPS "Install the ROMBundler PKG. See ps4.md for package details.")
set (ROMBUNDLER_INSTALL_DATA "The title reads /app0/data/config.ini and saves SRAM in /data/rombundler/save.srm.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native PS4 x86_64 homebrew PKG with a statically linked libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/ps4.md")

set (_pkg "${STAGE_DIR}/ROMBundler.pkg")
add_custom_command (
  OUTPUT "${_pkg}"
  COMMAND "${CMAKE_COMMAND}" -E env "OO_PS4_TOOLCHAIN=${OO_PS4_TOOLCHAIN}"
    bash "${CMAKE_CURRENT_LIST_DIR}/../scripts/package.sh" "$<TARGET_FILE:rombundler>"
    "${CMAKE_CURRENT_BINARY_DIR}/config.ini" "${_icon}" "${_pkg}"
    "${_rom}" "${_rom_name}" "${ROMBUNDLER_PS4_CORE_PACKAGE}"
  DEPENDS rombundler "${_icon}" "${CMAKE_CURRENT_BINARY_DIR}/config.ini" ${_rom} ${_package_files}
    "${CMAKE_CURRENT_LIST_DIR}/../scripts/package.sh" "${CMAKE_CURRENT_LIST_DIR}/../scripts/write-gp4.py" "${CMAKE_CURRENT_LIST_DIR}/../scripts/patch-libc-init.py"
  COMMENT "Packaging PS4 title"
  VERBATIM
)
add_custom_target (ps4_package ALL DEPENDS "${_pkg}")
