# GLFW + OpenAL ports (Linux, Windows, macOS).

get_filename_component (_core_ext "${ROMBUNDLER_CORE_LIBRARY}" LAST_EXT)
set (_hamoopi_archive OFF)
if (_core_ext STREQUAL CMAKE_STATIC_LIBRARY_SUFFIX AND ROMBUNDLER_CORE_LIBRARY MATCHES "/hamoopi_libretro\\.a$")
  set (_hamoopi_archive ON)
  if (APPLE AND CMAKE_CROSSCOMPILING AND NOT CMAKE_HOST_APPLE)
    enable_language (OBJC)
    set (_availability_src "${ROMBUNDLER_SHARED_DIR}/src/apple/availability.m")
  endif ()
endif ()

include ("${ROMBUNDLER_SHARED_DIR}/cmake/FetchDeps.cmake")

set (ROMBUNDLER_PLATFORM_SOURCES
  "${ROMBUNDLER_SHARED_DIR}/src/desktop/glad.c"
  "${ROMBUNDLER_SHARED_DIR}/src/desktop/platform.c"
  "${ROMBUNDLER_SHARED_DIR}/src/desktop/audio.c"
  "${ROMBUNDLER_SHARED_DIR}/src/desktop/input.c"
  ${_availability_src}
)
set (ROMBUNDLER_PLATFORM_INCLUDES
  "${ROMBUNDLER_SHARED_DIR}/src/desktop"
)
if (_core_ext STREQUAL CMAKE_STATIC_LIBRARY_SUFFIX)
  list (PREPEND ROMBUNDLER_PLATFORM_INCLUDES "${ROMBUNDLER_SHARED_DIR}/src/static")
  list (APPEND ROMBUNDLER_PLATFORM_SOURCES "${ROMBUNDLER_SHARED_DIR}/src/static/libretro_compat.c")
  string (APPEND BUNDLE_NAME "-static")
  set (STAGE_DIR "${DIST_DIR}/${BUNDLE_NAME}")
endif ()
rombundler_add_frontend ()

if (_core_ext STREQUAL CMAKE_STATIC_LIBRARY_SUFFIX)
  target_link_libraries (rombundler PRIVATE "${ROMBUNDLER_CORE_LIBRARY}")
  if (_hamoopi_archive)
    if (APPLE)
      target_link_libraries (rombundler PRIVATE
        "-framework Foundation" "-framework Carbon" "-framework ForceFeedback"
        "-framework GameController" "-framework CoreHaptics" "-framework CoreGraphics"
        "-framework Metal" "-framework QuartzCore" "-framework AVFoundation"
        "-framework CoreMedia" "-framework UniformTypeIdentifiers"
      )
    elseif (WIN32)
      target_link_libraries (rombundler PRIVATE advapi32 oleaut32 version)
    endif ()
  endif ()
endif ()

set (_openal_target OpenAL)
if (TARGET OpenAL::OpenAL)
  set (_openal_target OpenAL::OpenAL)
endif ()

if (WIN32)
  target_link_libraries (rombundler PRIVATE glfw ${_openal_target})
  target_compile_definitions (rombundler PRIVATE AL_LIBTYPE_STATIC)
  set_target_properties (rombundler PROPERTIES WIN32_EXECUTABLE TRUE)
  # Include MinGW's POSIX threading runtime in the executable.
  target_link_options (rombundler PRIVATE -static)
  target_link_libraries (rombundler PRIVATE
    gdi32 user32 shell32 imm32 ole32 uuid winmm ksuser avrt setupapi cfgmgr32 opengl32
  )
  set (ROMBUNDLER_INSTALL_PLATFORM "Windows")
  set (ROMBUNDLER_INSTALL_STEPS [=[Unzip the archive and run `rombundler.exe` from the same folder as `config.ini`.]=])
  set (ROMBUNDLER_INSTALL_DATA [=[See `desktop.md` in this folder. Edit `config.ini` so `core` is a libretro `.dll` and `rom` is your ROM. Place both files next to the executable. SRAM is `save.srm` in this folder.]=])
  set (ROMBUNDLER_INSTALL_LAYOUT [=[This is a static Windows build. GLFW and OpenAL-Soft are linked into the executable.]=])
elseif (APPLE)
  target_link_libraries (rombundler PRIVATE glfw ${_openal_target})
  target_link_libraries (rombundler PRIVATE
    "-framework Cocoa"
    "-framework IOKit"
    "-framework CoreFoundation"
    "-framework CoreVideo"
    "-framework OpenGL"
    "-framework AudioToolbox"
    "-framework CoreAudio"
    "-framework AudioUnit"
    c++
  )
  find_program (OSX_CODESIGN osxcross-codesign)
  if (OSX_CODESIGN)
    add_custom_command (TARGET rombundler POST_BUILD
      COMMAND "${OSX_CODESIGN}" -s - -f "$<TARGET_FILE:rombundler>"
      VERBATIM
    )
  endif ()
  set (ROMBUNDLER_INSTALL_PLATFORM "macOS")
  set (ROMBUNDLER_INSTALL_STEPS [=[Unzip the archive and run `./rombundler` from the same folder as `config.ini`. If Gatekeeper quarantines the binary: `xattr -cr .`]=])
  set (ROMBUNDLER_INSTALL_DATA [=[See `desktop.md` in this folder. Edit `config.ini` so `core` is a libretro `.dylib` and `rom` is your ROM. Place both files next to the executable. SRAM is `save.srm` in this folder.]=])
  set (ROMBUNDLER_INSTALL_LAYOUT [=[This is a static macOS build. GLFW and OpenAL-Soft are linked into the executable.]=])
else ()
  target_link_libraries (rombundler PRIVATE glfw ${_openal_target})
  target_link_libraries (rombundler PRIVATE m dl pthread stdc++)
  set (ROMBUNDLER_INSTALL_PLATFORM "Linux")
  set (ROMBUNDLER_INSTALL_STEPS [=[Unzip the archive and run `./rombundler` from the same folder as `config.ini`.]=])
  set (ROMBUNDLER_INSTALL_DATA [=[See `desktop.md` in this folder. Edit `config.ini` so `core` is a libretro `.so` and `rom` is your ROM. Place both files next to the executable. SRAM is `save.srm` in this folder.]=])
  set (ROMBUNDLER_INSTALL_LAYOUT [=[This is a static Linux build. GLFW and OpenAL-Soft are linked into the executable.]=])
endif ()

if (NOT APPLE)
  include (CheckIPOSupported)
  check_ipo_supported (RESULT _ipo)
  if (_ipo)
    set_property (TARGET rombundler PROPERTY INTERPROCEDURAL_OPTIMIZATION TRUE)
  endif ()
endif ()

set (_desktop_config "${ROMBUNDLER_SHARED_DIR}/assets/desktop/config.ini")
set (_desktop_files "$<TARGET_FILE:rombundler>" "${ROMBUNDLER_SHARED_DIR}/docs/desktop.md")
set (_desktop_dirs "")
if (_core_ext STREQUAL CMAKE_SHARED_LIBRARY_SUFFIX OR _core_ext STREQUAL CMAKE_STATIC_LIBRARY_SUFFIX)
  set (_core_path "")
  if (_core_ext STREQUAL CMAKE_SHARED_LIBRARY_SUFFIX)
    get_filename_component (_core_name "${ROMBUNDLER_CORE_LIBRARY}" NAME)
    set (_core_path "./${_core_name}")
    list (APPEND _desktop_files "${ROMBUNDLER_CORE_LIBRARY}")
    set_property (TARGET rombundler APPEND PROPERTY LINK_DEPENDS "${ROMBUNDLER_CORE_LIBRARY}")
  else ()
    set (ROMBUNDLER_INSTALL_DATA "The Libretro core is linked into the executable. Set the content path in config.ini when required.")
  endif ()
  get_filename_component (_core_dir "${ROMBUNDLER_CORE_LIBRARY}" DIRECTORY)
  get_filename_component (_package_dir "${_core_dir}" DIRECTORY)
  get_filename_component (_core_dir_name "${_core_dir}" NAME)
  set (_rom "")
  if (_core_dir_name STREQUAL "cores")
    if (EXISTS "${_package_dir}/system/hamoopi/SETUP.lua")
      set (_rom "./system/hamoopi/SETUP.lua")
    endif ()
    foreach (_dir system info)
      if (IS_DIRECTORY "${_package_dir}/${_dir}")
        list (APPEND _desktop_dirs "${_package_dir}/${_dir}")
      endif ()
    endforeach ()
  endif ()
  file (READ "${_desktop_config}" _config)
  string (REGEX REPLACE "title = [^\n]*" "title = ${ROMBUNDLER_CORE_NAME}" _config "${_config}")
  string (REGEX REPLACE "core = [^\n]*" "core = ${_core_path}" _config "${_config}")
  string (REGEX REPLACE "rom = [^\n]*" "rom = ${_rom}" _config "${_config}")
  set (_desktop_config "${CMAKE_CURRENT_BINARY_DIR}/config.ini")
  file (CONFIGURE OUTPUT "${_desktop_config}" CONTENT "${_config}" @ONLY)
endif ()
set_property (TARGET rombundler APPEND PROPERTY LINK_DEPENDS "${_desktop_config}")
rombundler_package_dist (FILES ${_desktop_files} "${_desktop_config}" DIRECTORIES ${_desktop_dirs})
