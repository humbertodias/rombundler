#!/usr/bin/env bash
# Source with ROOT set to the repository root.

port_exists() {
  [[ "$1" =~ ^[a-z][a-z0-9]*$ && -f "${ROOT}/ports/$1/port.sh" &&
    -f "${ROOT}/ports/$1/platform.cmake" ]]
}

port_list() {
  local descriptor id
  for descriptor in "${ROOT}"/ports/*/port.sh; do
    id="${descriptor%/port.sh}"
    if port_exists "${id##*/}"; then
      printf '%s\n' "${id##*/}"
    fi
  done
}

port_load() {
  local id="$1"
  port_exists "$id" || return 1
  PORT_NAME="$id"
  PORT_PRESET=""
  PORT_TOOLCHAIN=""
  PORT_GENERATOR=Ninja
  PORT_DEFAULT_VARIANT=""
  PORT_VARIANT_ALIASES=()
  PORT_ROM_VAR=""
  PORT_CORE_PACKAGE_VAR=""
  PORT_CORE_LABEL_FROM_ARCHIVE=0
  PORT_IMAGE_VAR=""
  PORT_LOCAL_DOCKER_PLATFORM=""
  PORT_DOCKER_BUILD_ARGS=()
  PORT_MAKE_PLATFORM=""
  PORT_CORE_MAKE_FLAGS=""
  PORT_HAMOOPI_GENERATOR=Ninja
  PORT_HAMOOPI_TOOLCHAIN=""
  PORT_PUSH_CORES=()
  PORT_ALLOWED_CORES=(DUMMY)
  PORT_EXCLUDED_CORES=()
  PORT_SKIP_UNSUPPORTED_ALL=1
  CI_ROWS=()
  # shellcheck disable=SC1090
  source "${ROOT}/ports/$id/port.sh"
}

# Each row contains artifact, runner, CLI variant, timeout and Docker platform.
port_matrix() (
  local requested="${1:-all}" id row artifact runner variant timeout docker_platform json
  local rows=()
  if [[ "$requested" != all ]]; then
    port_exists "$requested" || return 1
  fi
  while IFS= read -r id; do
    [[ "$requested" == all || "$requested" == "$id" ]] || continue
    port_load "$id" || return 1
    for row in ${CI_ROWS[@]+"${CI_ROWS[@]}"}; do
      IFS='|' read -r artifact runner variant timeout docker_platform <<< "$row"
      json="$(jq -cn --arg platform "$id" --arg artifact "$artifact" --arg runner "$runner" \
        --arg extra "$variant" --argjson timeout "$timeout" --arg docker_platforms "$docker_platform" \
        --arg fetch_core "$PORT_MAKE_PLATFORM" \
        '{ $platform, $artifact, $runner, $extra, $timeout, $docker_platforms, fetch_core: ($fetch_core != "") }')" || return 1
      rows+=("$json")
    done
  done < <(port_list)
  printf '%s\n' ${rows[@]+"${rows[@]}"} | jq -ecs '{include: .} | select(.include | length > 0)'
)

port_can_fetch_core() (
  port_load "$1" && [[ -n "$PORT_MAKE_PLATFORM" ]]
)

port_skips_unsupported_core_in_all() (
  port_load "$1" && [[ "$PORT_SKIP_UNSUPPORTED_ALL" == 1 ]]
)

port_has_only_dummy() (
  port_load "$1" && [[ "${#PORT_ALLOWED_CORES[@]}" == 1 && "${PORT_ALLOWED_CORES[0]}" == DUMMY ]]
)

port_has_core_allowlist() (
  port_load "$1" && [[ "${#PORT_ALLOWED_CORES[@]}" -gt 0 ]]
)

port_push_cores() (
  port_load "$1" && printf '%s\n' ${PORT_PUSH_CORES[@]+"${PORT_PUSH_CORES[@]}"}
)

port_variant() {
  local alias
  for alias in ${PORT_VARIANT_ALIASES[@]+"${PORT_VARIANT_ALIASES[@]}"}; do
    if [[ "${alias%%:*}" == "$1" ]]; then
      printf '%s\n' "${alias#*:}"
      return 0
    fi
  done
  return 1
}

port_image() {
  local image="rombundler-${PORT_NAME}"
  if [[ -n "${PORT_IMAGE_VAR}" ]]; then
    image="${!PORT_IMAGE_VAR:-${image}}"
  fi
  printf '%s\n' "$image"
}
