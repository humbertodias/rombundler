set (PS5_NATIVE_TOOLS "/opt/ps5-native" CACHE PATH "ProsperoStore native title tools directory")
set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional PS5 static libretro core")
set (ROMBUNDLER_PS5_ROM "" CACHE FILEPATH "Optional ROM to stage in the native title")
set (ROMBUNDLER_PS5_CORE_PACKAGE "" CACHE PATH "Optional libretro package root with system assets")

foreach (_file IN ITEMS app_crt.cpp ps5-pie.ld app-symbols.map ps5-native-tool libc.prx LICENSE)
  if (NOT EXISTS "${PS5_NATIVE_TOOLS}/${_file}")
    message (FATAL_ERROR "Missing PS5 native title tool file: ${PS5_NATIVE_TOOLS}/${_file}")
  endif ()
endforeach ()

set (_platform "${CMAKE_CURRENT_LIST_DIR}/../src")
list (REMOVE_ITEM ROMBUNDLER_SOURCES src/video.c)
set (ROMBUNDLER_PLATFORM_SOURCES
  "${_platform}/platform.c"
  "${_platform}/diagnostics.c"
  "${_platform}/input.c"
  "${ROMBUNDLER_SHARED_DIR}/src/playstation/audio.c"
  "${_platform}/video.c"
)
set (ROMBUNDLER_PLATFORM_INCLUDES "${ROMBUNDLER_SHARED_DIR}/src/static" "${_platform}")
if (ROMBUNDLER_CORE_LIBRARY)
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES
    "${ROMBUNDLER_SHARED_DIR}/src/static/libretro_compat.c"
    "${_platform}/native_compat.c"
  )
else ()
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${CMAKE_SOURCE_DIR}/src/dummy_core.c")
endif ()
rombundler_add_frontend ()

set (_sdk_lib "${PS5_PAYLOAD_SDK}/target/lib")
set (_native_libc "${CMAKE_CURRENT_BINARY_DIR}/libc-native.a")
add_custom_command (
  OUTPUT "${_native_libc}"
  COMMAND "${CMAKE_COMMAND}" -E copy "${_sdk_lib}/libc.a" "${_native_libc}"
  COMMAND "${CMAKE_AR}" d "${_native_libc}" syscalls.o mman.o
  DEPENDS "${_sdk_lib}/libc.a"
  VERBATIM
)
add_custom_target (ps5_native_libc DEPENDS "${_native_libc}")

add_library (ps5_native_crt OBJECT "${PS5_NATIVE_TOOLS}/app_crt.cpp")
target_compile_features (ps5_native_crt PRIVATE cxx_std_20)
target_compile_options (ps5_native_crt PRIVATE -fno-rtti -fno-exceptions)

add_dependencies (rombundler ps5_native_libc)
target_sources (rombundler PRIVATE $<TARGET_OBJECTS:ps5_native_crt>)
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_PS5=1 ROMBUNDLER_SOFTWARE_VIDEO=1 _GNU_SOURCE=1)
target_link_libraries (rombundler PRIVATE
  ${ROMBUNDLER_CORE_LIBRARY}
  kernel SceLibcInternal
  ScePad SceUserService SceVideoOut SceSystemService SceAudioOut
  "${_native_libc}"
)
target_link_options (rombundler PRIVATE
  # The Prospero driver uses this flag to omit the payload's CRT.
  -nostartfiles -nodefaultlibs -Wno-unused-command-line-argument
  "LINKER:-T,${PS5_NATIVE_TOOLS}/ps5-pie.ld"
  "LINKER:--version-script,${PS5_NATIVE_TOOLS}/app-symbols.map"
  "LINKER:--wrap=stat,--wrap=exit,--wrap=_exit,--wrap=_Exit"
  "LINKER:-e,_start,--eh-frame-hdr,--no-dynamic-linker,--as-needed,--gc-sections"
)
if (ROMBUNDLER_CORE_LIBRARY AND ROMBUNDLER_CORE_NAME STREQUAL "hamoopi")
  target_sources (rombundler PRIVATE "${_platform}/sdl_compat.c" "${_platform}/hamoopi_heap.c")
  target_compile_definitions (rombundler PRIVATE ROMBUNDLER_PS5_HAMOOPI=1)
  foreach (_function IN ITEMS malloc calloc free realloc posix_memalign aligned_alloc strdup)
    target_link_options (rombundler PRIVATE "LINKER:--wrap=${_function}")
  endforeach ()
  foreach (_function IN ITEMS init destroy rdlock wrlock tryrdlock trywrlock unlock)
    target_link_options (rombundler PRIVATE "LINKER:--wrap=pthread_rwlock_${_function}")
  endforeach ()
  set (_heap_license "${CMAKE_CURRENT_LIST_DIR}/../docs/heap.LICENSE")
endif ()
set_target_properties (rombundler PROPERTIES
  LINKER_LANGUAGE C
  SUFFIX ".elf"
  LINK_DEPENDS "${PS5_NATIVE_TOOLS}/ps5-pie.ld;${PS5_NATIVE_TOOLS}/app-symbols.map"
)

set (_rom "${ROMBUNDLER_PS5_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${ROMBUNDLER_SHARED_DIR}/assets/dummy.bin")
endif ()
set (_rom_command)
if (_rom)
  if (NOT EXISTS "${_rom}" OR IS_DIRECTORY "${_rom}")
    message (FATAL_ERROR "PS5 ROM file does not exist: ${_rom}")
  endif ()
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported PS5 ROM filename extension: ${_extension}")
  endif ()
  set (PS5_ROM_PATH "/app0/data/game${_extension}")
else ()
  set (PS5_ROM_PATH "")
endif ()
configure_file ("${CMAKE_CURRENT_LIST_DIR}/../assets/config.ini.in" config.ini @ONLY)

set (_title_id PPSA62451)
set (_title "${CMAKE_CURRENT_BINARY_DIR}/title/${_title_id}")
set (_package_commands)
set (_package_files)
if (ROMBUNDLER_PS5_CORE_PACKAGE)
  set (_system "${ROMBUNDLER_PS5_CORE_PACKAGE}/system")
  if (NOT IS_DIRECTORY "${_system}")
    message (FATAL_ERROR "Missing system directory in the PS5 core package: ${_system}")
  endif ()
  target_compile_definitions (rombundler PRIVATE ROMBUNDLER_PS5_BUNDLED_SYSTEM=1)
  file (GLOB_RECURSE _package_files CONFIGURE_DEPENDS LIST_DIRECTORIES false "${_system}/*")
  list (APPEND _package_commands
    COMMAND "${CMAKE_COMMAND}" -E copy_directory "${_system}" "${_title}/system")
  if (EXISTS "${ROMBUNDLER_PS5_CORE_PACKAGE}/LICENSE")
    list (APPEND _package_files "${ROMBUNDLER_PS5_CORE_PACKAGE}/LICENSE")
    list (APPEND _package_commands
      COMMAND "${CMAKE_COMMAND}" -E copy "${ROMBUNDLER_PS5_CORE_PACKAGE}/LICENSE" "${_title}/core.LICENSE")
  endif ()
endif ()
if (_rom)
  set (_rom_command COMMAND "${CMAKE_COMMAND}" -E copy "${_rom}" "${_title}/data/game${_extension}")
endif ()
set (_zip "${CMAKE_CURRENT_BINARY_DIR}/rombundler-ps5-title.zip")

set (ROMBUNDLER_INSTALL_PLATFORM "PlayStation 5")
set (ROMBUNDLER_INSTALL_STEPS "Extract `rombundler-ps5-title.zip` in your native homebrew directory. See `ps5.md` for the title layout and controls.")
set (ROMBUNDLER_INSTALL_DATA "The title reads its bundled `/app0/data/config.ini` and saves SRAM in `/download0/save.srm`.")
set (ROMBUNDLER_INSTALL_LAYOUT "Native PS5 x86_64 title with statically linked libretro core and software video.")
rombundler_package_dist (FILES "${CMAKE_CURRENT_LIST_DIR}/../docs/ps5.md" "${CMAKE_CURRENT_LIST_DIR}/../docs/tilemap.LICENSE" ${_heap_license})

add_custom_command (
  OUTPUT "${STAGE_DIR}/rombundler-ps5-title.zip"
  COMMAND "${CMAKE_COMMAND}" -E rm -rf "${_title}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${_title}/sce_sys" "${_title}/sce_module" "${_title}/data"
  COMMAND "${PS5_NATIVE_TOOLS}/ps5-native-tool" link
    --in "$<TARGET_FILE:rombundler>" --out "${CMAKE_CURRENT_BINARY_DIR}/eboot.elf"
    --stub-dir "${_sdk_lib}" --file-name eboot.elf --module-sdk 0x02000009
    --companion-sdk 0x08050001 --heap-size 0xffffffffffffffff
  COMMAND "${PS5_NATIVE_TOOLS}/ps5-native-tool" self --sign
    --in "${CMAKE_CURRENT_BINARY_DIR}/eboot.elf" --out "${_title}/eboot.bin" --magic 0x1D3D154F
  COMMAND install -m 755 "${PS5_NATIVE_TOOLS}/libc.prx" "${_title}/sce_module/libc.prx"
  COMMAND chmod 755 "${_title}/eboot.bin"
  COMMAND "${CMAKE_COMMAND}" -E copy "${PS5_NATIVE_TOOLS}/LICENSE" "${_title}/sce_module/libc.prx.LICENSE.txt"
  COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_CURRENT_LIST_DIR}/../assets/param.json" "${_title}/sce_sys/param.json"
  COMMAND "${CMAKE_COMMAND}" -E copy "${ROMBUNDLER_SHARED_DIR}/assets/playstation/icon0.png" "${_title}/sce_sys/icon0.png"
  COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_CURRENT_BINARY_DIR}/config.ini" "${_title}/data/config.ini"
  ${_rom_command}
  ${_package_commands}
  COMMAND "${CMAKE_COMMAND}" -E chdir "${CMAKE_CURRENT_BINARY_DIR}/title"
    "${CMAKE_COMMAND}" -E tar cf "${_zip}" --format=zip "${_title_id}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${STAGE_DIR}"
  COMMAND "${CMAKE_COMMAND}" -E copy "${_zip}" "${STAGE_DIR}/rombundler-ps5-title.zip"
  DEPENDS rombundler "${CMAKE_CURRENT_BINARY_DIR}/config.ini" ${_rom} ${_package_files}
    "${CMAKE_CURRENT_LIST_DIR}/../assets/param.json" "${ROMBUNDLER_SHARED_DIR}/assets/playstation/icon0.png"
    "${PS5_NATIVE_TOOLS}/ps5-native-tool" "${PS5_NATIVE_TOOLS}/libc.prx" "${PS5_NATIVE_TOOLS}/LICENSE"
  COMMENT "Packaging PS5 native title"
  VERBATIM
)
add_custom_target (ps5_title ALL DEPENDS "${STAGE_DIR}/rombundler-ps5-title.zip")
