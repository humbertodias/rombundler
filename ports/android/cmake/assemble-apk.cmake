foreach (delay IN ITEMS 0 30 60)
  if (delay GREATER 0)
    message (STATUS "Gradle dependency download was rate-limited (HTTP 429). Retrying in ${delay}s.")
    execute_process (COMMAND "${CMAKE_COMMAND}" -E sleep "${delay}" COMMAND_ERROR_IS_FATAL ANY)
  endif ()

  execute_process (
    COMMAND "${GRADLE}" -p "${PROJECT_DIR}" --no-daemon --no-watch-fs assembleDebug
    RESULT_VARIABLE status
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
    ECHO_OUTPUT_VARIABLE
    ECHO_ERROR_VARIABLE
  )
  if (status STREQUAL "0")
    return ()
  endif ()
  if (NOT "${output}\n${error}" MATCHES "Received status code 429 from server")
    break ()
  endif ()
endforeach ()

message (FATAL_ERROR "Gradle assembleDebug failed (${status}). See the Gradle output above.")
