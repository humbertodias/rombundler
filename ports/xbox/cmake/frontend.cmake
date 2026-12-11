set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional XBOX static libretro core")
set (ROMBUNDLER_XBOX_ROM "" CACHE FILEPATH "Optional ROM to package with the XBOX application")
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
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_SOFTWARE_VIDEO=1 ROMBUNDLER_XBOX=1)
set (XBOX_NXDK_LIB_DIR "${NXDK_DIR}/lib")

add_library (Xbox::Nxdk INTERFACE IMPORTED GLOBAL)
target_link_libraries (Xbox::Nxdk INTERFACE
  "${XBOX_NXDK_LIB_DIR}/libnxdk_automount_d.lib"
  "${XBOX_NXDK_LIB_DIR}/nxdk_usb.lib"
  "${XBOX_NXDK_LIB_DIR}/libnxdk_hal.lib"
  "${XBOX_NXDK_LIB_DIR}/libnxdk.lib"
  "${XBOX_NXDK_LIB_DIR}/libxboxrt.lib"
  "${XBOX_NXDK_LIB_DIR}/libwinapi.lib"
  "${XBOX_NXDK_LIB_DIR}/xboxkrnl/libxboxkrnl.lib"
  "${XBOX_NXDK_LIB_DIR}/libpdclib.lib"
)
target_include_directories (Xbox::Nxdk INTERFACE
  "${NXDK_DIR}/lib"
  "${NXDK_DIR}/lib/hal"
  "${NXDK_DIR}/lib/usb"
  "${NXDK_DIR}/lib/usb/libusbohci"
  "${NXDK_DIR}/lib/usb/libusbohci/inc"
  "${NXDK_DIR}/lib/usb/libusbohci_xbox"
  "${NXDK_DIR}/lib/winapi"
)

target_include_directories (rombundler SYSTEM BEFORE PRIVATE "${_platform}/include")
target_sources (rombundler PRIVATE "${_platform}/xbox_compat.c")
target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY} Xbox::Nxdk)
target_link_options (rombundler PRIVATE -stack:1048576)
set_target_properties (rombundler PROPERTIES SUFFIX ".exe" POSITION_INDEPENDENT_CODE OFF)

set (_rom "${ROMBUNDLER_XBOX_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${CMAKE_SOURCE_DIR}/assets/dummy.bin")
endif ()
set (_app "${STAGE_DIR}")
set (_rom_command)
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported XBOX ROM filename extension: ${_extension}")
  endif ()
  set (XBOX_ROM_PATH "game${_extension}")
  set (_rom_command COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${_rom}" "${_app}/${XBOX_ROM_PATH}")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (ROMBUNDLER_INSTALL_PLATFORM "Original Xbox")
set (ROMBUNDLER_INSTALL_STEPS "Copy the staged folder to a writable device and launch default.xbe.")
set (ROMBUNDLER_INSTALL_DATA "ROMBundler keeps config, SRAM and logs in the application folder.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native XBOX homebrew XBE with a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/xbox.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/toolchain.LICENSE")


add_custom_command (
  OUTPUT "${STAGE_DIR}/default.xbe" "${_app}/config.ini"
  COMMAND "${NXDK_DIR}/tools/cxbe/cxbe" "-OUT:${STAGE_DIR}/default.xbe" "-TITLE:ROM Bundler" "$<TARGET_FILE:rombundler>"
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different config.ini "${_app}/config.ini"
  ${_rom_command}
  DEPENDS rombundler "${CMAKE_CURRENT_BINARY_DIR}/config.ini" ${_rom}
  VERBATIM
)
add_custom_target (xbox_xbe ALL DEPENDS "${STAGE_DIR}/default.xbe" "${_app}/config.ini")
