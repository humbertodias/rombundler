# Shared frontend target + dist folder. Call after ROMBUNDLER_PLATFORM_* and
# ROMBUNDLER_INSTALL_* are set. FILES and DIRECTORIES are copied into the bundle.

function (rombundler_add_frontend)
  add_executable (rombundler ${ROMBUNDLER_SOURCES} ${ROMBUNDLER_PLATFORM_SOURCES})
  target_include_directories (rombundler PRIVATE
    ${ROMBUNDLER_PLATFORM_INCLUDES}
    "${CMAKE_SOURCE_DIR}/src"
    "${CMAKE_SOURCE_DIR}/include"
  )
  target_compile_options (rombundler PRIVATE -Wall -O3)
endfunction ()

function (rombundler_select_rom requested_rom path_out extension_out)
  cmake_parse_arguments (PARSE_ARGV 3 ROM "REQUIRE_FILE" "PLATFORM" "")
  set (_rom "${requested_rom}")
  if (NOT _rom AND NOT ROMBUNDLER_CORE_LIBRARY)
    set (_rom "${ROMBUNDLER_SHARED_DIR}/assets/dummy.bin")
  endif ()

  set (_extension "")
  if (_rom)
    set (_label "ROM")
    if (ROM_PLATFORM)
      set (_label "${ROM_PLATFORM} ROM")
    endif ()
    if (ROM_REQUIRE_FILE AND (NOT EXISTS "${_rom}" OR IS_DIRECTORY "${_rom}"))
      message (FATAL_ERROR "${_label} file does not exist: ${_rom}")
    endif ()
    get_filename_component (_extension "${_rom}" LAST_EXT)
    if (NOT _extension MATCHES "^([.][A-Za-z0-9_+-]+)?$")
      message (FATAL_ERROR "Unsupported ${_label} filename extension: ${_extension}")
    endif ()
  endif ()
  set (${path_out} "${_rom}" PARENT_SCOPE)
  set (${extension_out} "${_extension}" PARENT_SCOPE)
endfunction ()

function (rombundler_package_dist)
  cmake_parse_arguments (P "" "COMMENT" "FILES;DIRECTORIES" ${ARGN})
  if (NOT P_COMMENT)
    set (P_COMMENT "Staging dist/${BUNDLE_NAME}")
  endif ()

  # configure_file @ONLY reads this function's scope; copy install strings in.
  set (ROMBUNDLER_INSTALL_PLATFORM "${ROMBUNDLER_INSTALL_PLATFORM}")
  set (ROMBUNDLER_INSTALL_STEPS "${ROMBUNDLER_INSTALL_STEPS}")
  set (ROMBUNDLER_INSTALL_DATA "${ROMBUNDLER_INSTALL_DATA}")
  set (ROMBUNDLER_INSTALL_LAYOUT "${ROMBUNDLER_INSTALL_LAYOUT}")

  configure_file (
    "${ROMBUNDLER_SHARED_DIR}/cmake/INSTALL.md.in"
    "${CMAKE_BINARY_DIR}/INSTALL.md"
    @ONLY
  )

  set (_cmds
    COMMAND "${CMAKE_COMMAND}" -E rm -rf "${STAGE_DIR}"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${STAGE_DIR}"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${DIST_DIR}"
  )
  foreach (_f IN LISTS P_FILES)
    list (APPEND _cmds COMMAND "${CMAKE_COMMAND}" -E copy "${_f}" "${STAGE_DIR}/")
  endforeach ()
  foreach (_dir IN LISTS P_DIRECTORIES)
    get_filename_component (_name "${_dir}" NAME)
    list (APPEND _cmds COMMAND "${CMAKE_COMMAND}" -E copy_directory "${_dir}" "${STAGE_DIR}/${_name}")
  endforeach ()
  list (APPEND _cmds
    COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_BINARY_DIR}/INSTALL.md" "${STAGE_DIR}/"
    COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_SOURCE_DIR}/README.md" "${STAGE_DIR}/"
    COMMAND "${CMAKE_COMMAND}" -E copy "${CMAKE_SOURCE_DIR}/COPYING" "${STAGE_DIR}/"
  )

  add_custom_command (TARGET rombundler POST_BUILD
    ${_cmds}
    COMMENT "${P_COMMENT}"
    VERBATIM
  )
endfunction ()
