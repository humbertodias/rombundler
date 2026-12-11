set (ROMBUNDLER_CORE_LIBRARY "" CACHE FILEPATH "Optional Apple ARM64 static libretro core")
set (ROMBUNDLER_APPLE_ROM "" CACHE FILEPATH "Optional ROM to package in the app bundle")
set (_platform "${ROMBUNDLER_SHARED_DIR}/src/apple")
list (REMOVE_ITEM ROMBUNDLER_SOURCES src/video.c)
set (ROMBUNDLER_PLATFORM_INCLUDES "${ROMBUNDLER_SHARED_DIR}/src/static")
set (ROMBUNDLER_PLATFORM_SOURCES
  "${_platform}/platform.c" "${ROMBUNDLER_SHARED_DIR}/src/sdl/media.c"
)
if (ROMBUNDLER_CORE_LIBRARY)
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${ROMBUNDLER_SHARED_DIR}/src/static/libretro_compat.c")
else ()
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${CMAKE_SOURCE_DIR}/src/dummy_core.c")
endif ()
rombundler_add_frontend ()
if (CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux")
  enable_language (OBJC)
  target_sources (rombundler PRIVATE "${_platform}/availability.m")
endif ()

include (FetchContent)
set (SDL_SHARED OFF CACHE BOOL "" FORCE)
set (SDL_STATIC ON CACHE BOOL "" FORCE)
foreach (_option OPENGL OPENGLES HIDAPI VIRTUAL_JOYSTICK TESTS TEST_LIBRARY)
  set (SDL_${_option} OFF CACHE BOOL "" FORCE)
endforeach ()
FetchContent_Declare (sdl3 GIT_REPOSITORY https://github.com/libsdl-org/SDL.git GIT_TAG release-3.4.14 GIT_SHALLOW TRUE)
FetchContent_MakeAvailable (sdl3)
if (CMAKE_SYSTEM_NAME STREQUAL "tvOS")
  # The Docker tvOS SDK lacks the deprecated feature set constant.
  set (_metal "${sdl3_SOURCE_DIR}/src/render/metal/SDL_render_metal.m")
  file (READ "${_metal}" _metal_source)
  string (REPLACE "[mtldevice supportsFeatureSet:MTLFeatureSet_tvOS_GPUFamily2_v1]"
    "[mtldevice supportsFamily:MTLGPUFamilyApple3]" _metal_source "${_metal_source}")
  file (WRITE "${_metal}" "${_metal_source}")
endif ()
target_compile_definitions (rombundler PRIVATE ROMBUNDLER_APPLE_MOBILE=1 ROMBUNDLER_SOFTWARE_VIDEO=1)
target_link_libraries (rombundler PRIVATE ${ROMBUNDLER_CORE_LIBRARY} SDL3::SDL3-static)
if (CMAKE_SYSTEM_NAME STREQUAL "tvOS")
  set (APPLE_BUNDLE_IDENTIFIER "org.rombundler.tvos")
  set (APPLE_DEVICE_FAMILIES "<integer>3</integer>")
else ()
  set (APPLE_BUNDLE_IDENTIFIER "org.rombundler.ios")
  set (APPLE_DEVICE_FAMILIES "<integer>1</integer><integer>2</integer>")
endif ()
set_target_properties (rombundler PROPERTIES
  MACOSX_BUNDLE TRUE OUTPUT_NAME ROMBundler
  MACOSX_BUNDLE_INFO_PLIST "${ROMBUNDLER_SHARED_DIR}/assets/apple/Info.plist.in"
  XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED NO
)

set (_rom "${ROMBUNDLER_APPLE_ROM}")
if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
  set (_rom "${ROMBUNDLER_SHARED_DIR}/assets/dummy.bin")
endif ()
set (_resources "${CMAKE_CURRENT_BINARY_DIR}/resources")
file (MAKE_DIRECTORY "${_resources}")
set (_files "${_resources}/config.ini")
if (_rom)
  get_filename_component (_extension "${_rom}" LAST_EXT)
  if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
    message (FATAL_ERROR "Unsupported ROM filename extension: ${_extension}")
  endif ()
  set (APPLE_ROM_PATH "game${_extension}")
  configure_file ("${_rom}" "${_resources}/${APPLE_ROM_PATH}" COPYONLY)
  list (APPEND _files "${_resources}/${APPLE_ROM_PATH}")
endif ()
configure_file ("${ROMBUNDLER_SHARED_DIR}/assets/apple/config.ini.in" "${_resources}/config.ini" @ONLY)

string (TOLOWER "${CMAKE_SYSTEM_NAME}" _doc_platform)
set (ROMBUNDLER_INSTALL_PLATFORM "${CMAKE_SYSTEM_NAME} ARM64")
set (ROMBUNDLER_INSTALL_STEPS "Sign ROMBundler.app before installing on a device.")
set (ROMBUNDLER_INSTALL_DATA "The application stores saves in its private app data directory.")
set (ROMBUNDLER_INSTALL_LAYOUT "Unsigned .app with a static libretro core.")
rombundler_package_dist (FILES "${CMAKE_SOURCE_DIR}/ports/${_doc_platform}/docs/${_doc_platform}.md" "${ROMBUNDLER_SHARED_DIR}/docs/apple/toolchain.LICENSE")

add_custom_command (
  OUTPUT "${STAGE_DIR}/ROMBundler.app/Info.plist"
  COMMAND "${CMAKE_COMMAND}" -E rm -rf "${STAGE_DIR}/ROMBundler.app"
  COMMAND "${CMAKE_COMMAND}" -E copy_directory "$<TARGET_BUNDLE_DIR:rombundler>" "${STAGE_DIR}/ROMBundler.app"
  COMMAND "${CMAKE_COMMAND}" -E copy ${_files} "${STAGE_DIR}/ROMBundler.app"
  DEPENDS rombundler "${ROMBUNDLER_SHARED_DIR}/assets/apple/Info.plist.in" ${_files}
  VERBATIM
)
add_custom_target (apple_bundle ALL DEPENDS "${STAGE_DIR}/ROMBundler.app/Info.plist")
