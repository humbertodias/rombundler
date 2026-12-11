#!/usr/bin/env bash
# Build a static libretro core inside a port Docker image.
# Also sourceable: provides catalog lookup and selection helpers (expects ROOT=repo root).
#
#   bash cores.sh switch genesis_plus_gx
#   bash cores.sh vita mgba
#   bash cores.sh ps5 hamoopi
#   bash cores.sh wasm genesis
#
# Core names are defined in cores.env (NAME=git-url,branch,command).
# Lookup is case-insensitive.
#
# Output: cores/<port>/*_libretro*.a, or cores/<port>/<core>/cores/*_libretro*.a
# for PS4, PS5, and the Switch HAMOOPI package.
# Emscripten may emit *.bc that is actually ar and is renamed to .a.
# Optional: MAKE_FLAGS="HAVE_CHD=0" bash cores.sh switch genesis_plus_gx
# Optional: SKIP_DOCKER_BUILD=1 (reuse existing rombundler-<port> image)

core_normalize_key() {
	printf '%s' "$1" | tr '[:lower:]' '[:upper:]' | tr '-' '_'
}

core_list_keys() {
	local envf="${ROOT}/cores.env"
	local line key
	while IFS= read -r line || [[ -n "${line}" ]]; do
		[[ "${line}" != *=* || "${line}" =~ ^[[:space:]]*# ]] && continue
		key="${line%%=*}"
		[[ -n "${key}" ]] && printf '%s\n' "${key}"
	done < "${envf}"
}

# Resolve NAME from cores.env into CORE_KEY, CORE_URL, CORE_BRANCH, CORE_CMD.
# Line format: NAME=git-url,branch,command
# The command may contain commas; only the first two commas separate fields.
# Returns 1 if unknown.
core_resolve() {
	local raw="${1:-}"
	local envf="${ROOT}/cores.env"
	local want line key rest url branch cmd

	CORE_KEY=""
	CORE_URL=""
	CORE_BRANCH=""
	CORE_CMD=""

	if [[ -z "${raw}" ]]; then
		return 1
	fi

	if [[ ! -f "${envf}" ]]; then
		echo "missing ${envf}" >&2
		return 1
	fi

	want="$(core_normalize_key "${raw}")"
	while IFS= read -r line || [[ -n "${line}" ]]; do
		[[ "${line}" != *=* || "${line}" =~ ^[[:space:]]*# ]] && continue
		key="${line%%=*}"
		rest="${line#*=}"
		if [[ "$(core_normalize_key "${key}")" == "${want}" ]]; then
			url="${rest%%,*}"
			rest="${rest#*,}"
			branch="${rest%%,*}"
			cmd="${rest#*,}"
			url="${url#"${url%%[![:space:]]*}"}"
			url="${url%"${url##*[![:space:]]}"}"
			branch="${branch#"${branch%%[![:space:]]*}"}"
			branch="${branch%"${branch##*[![:space:]]}"}"
			cmd="${cmd#"${cmd%%[![:space:]]*}"}"
			cmd="${cmd%"${cmd##*[![:space:]]}"}"
			CORE_KEY="${key}"
			CORE_URL="${url}"
			CORE_BRANCH="${branch}"
			CORE_CMD="${cmd}"
			return 0
		fi
	done < "${envf}"
	return 1
}

# Print a registry key, or the built-in dummy name, for a single selection.
core_select_one() {
	local raw="${1:-dummy}"
	if [[ "$(core_normalize_key "${raw}")" == "DUMMY" ]]; then
		printf '%s\n' dummy
	elif core_resolve "${raw}"; then
		printf '%s\n' "${CORE_KEY}"
	else
		echo "unknown core '${raw}' (see cores.env)" >&2
		return 1
	fi
}

# Emit lowercase catalog names for a GitHub Actions JSON matrix.
core_matrix() {
	local keys="" core key
	if [[ $# -eq 1 && "$(core_normalize_key "${1:-}")" == "ALL" ]]; then
		keys="$(core_list_keys)" || return
	else
		for core in "$@"; do
			key="$(core_select_one "${core}")" || return
			keys+="${key}"$'\n'
		done
	fi
	jq -Rsc 'split("\n") | map(select(length > 0) | ascii_downcase)' <<< "${keys}"
}

core_supports_port() {
	case "$1:$(core_normalize_key "$2")" in
		xbox360:DUMMY) return 0 ;;
		xbox360:*) return 1 ;;
		xbox:DUMMY) return 0 ;;
		xbox:*) return 1 ;;
		zeebo:DUMMY) return 0 ;;
		zeebo:*) return 1 ;;
		ps3:DUMMY) return 0 ;;
		ps3:*) return 1 ;;
		ps4:HAMOOPI|ps4:DUMMY) return 0 ;;
		dreamcast:DUMMY|dreamcast:FCEUMM) return 0 ;;
		dreamcast:*|ps4:*|vita:HAMOOPI|wasm:HAMOOPI) return 1 ;;
		*) return 0 ;;
	esac
}

core_archive_dir() {
	local port="$1"
	local key
	key="$(core_normalize_key "$2")"
	if [[ "${port}" == "ps4" || "${port}" == "ps5" || ( "${port}" == "switch" && "${key}" == "HAMOOPI" ) ]]; then
		printf 'cores/%s/%s/cores\n' "${port}" "$(printf '%s' "${key}" | tr '[:upper:]' '[:lower:]')"
	else
		printf 'cores/%s\n' "${port}"
	fi
}

# Build the docker command from CORE_CMD. Make gets platform=, -j, and MAKE_FLAGS.
# Wasm prefixes emmake / emcmake. $(nproc) is left for the container shell.
core_assemble_cmd() {
	local cmd="${CORE_CMD:-make -f Makefile.libretro}"

	# cores.env names one command. The Switch entry builds the Horizon
	# staticlib. Vita and wasm still want a cargo staticlib, then a
	# target-specific std rebuild (see the cargo branches below).
	if [[ "${PORT}" != "switch" && "${cmd}" == *frontends/switch/compilar.sh* ]]; then
		cmd="cargo rustc --release -p zeebx-libretro --crate-type staticlib"
	fi

	if [[ "${cmd}" == make\ * ]]; then
		if [[ "${cmd}" != *" platform="* ]]; then
			cmd+=" platform=${MAKE_PLATFORM}"
		fi
		if [[ ( "${PORT}" == "wasm" || "${PORT}" == "ps5" ) && "${cmd}" != *" fpic="* ]]; then
			cmd+=" fpic=-fPIC"
		fi
		if [[ "${PORT}" == "ps5" ]]; then
			cmd+=" CC=prospero-clang CXX=prospero-clang++ AR=prospero-ar STATIC_LINKING=1"
			if [[ "${cmd}" != *" TARGET="* ]]; then
				cmd+=" TARGET=$(printf '%s' "${CORE_KEY}" | tr '[:upper:]' '[:lower:]')_libretro_ps5.a"
			fi
		fi
		if [[ "$PORT" == "dreamcast" ]]; then
			cmd+=" CC=kos-cc AR=kos-ar STATIC_LINKING=1 fpic= TARGET=fceumm_libretro_dreamcast.a PLATFORM_DEFINES='-Dflashrom_read=fceumm_flashrom_read -Dflashrom_write=fceumm_flashrom_write'"
		fi
		if [[ "${cmd}" != *" -j"* ]]; then
			cmd+=' -j$(nproc)'
		fi
		if [[ -n "${MAKE_FLAGS:-}" ]]; then
			cmd+=" ${MAKE_FLAGS}"
		fi
		if [[ "${PORT}" == "wasm" ]]; then
			cmd="emmake ${cmd}"
		fi
	elif [[ "${cmd}" == cmake\ * ]]; then
		if [[ "$PORT" == "dreamcast" ]]; then
			cmd+=" CC=kos-cc AR=kos-ar STATIC_LINKING=1 fpic= TARGET=fceumm_libretro_dreamcast.a PLATFORM_DEFINES='-Dflashrom_read=fceumm_flashrom_read -Dflashrom_write=fceumm_flashrom_write'"
		fi
		if [[ "${cmd}" != *" -j"* ]]; then
			cmd+=' -j$(nproc)'
		fi
		if [[ "${PORT}" == "wasm" ]]; then
			cmd="emcmake ${cmd}"
		fi
	elif [[ "${cmd}" == cargo\ * && "${PORT}" == "wasm" ]]; then
		if [[ "${cmd}" != *" --target "* && "${cmd}" != *"--target="* ]]; then
			cmd+=" --target wasm32-unknown-emscripten"
		fi
		# rustc's emscripten target references __cpp_exception unless panic
		# is abort. The prebuilt std is unwind, so it has to be rebuilt too.
		if [[ "${cmd}" != *"-Z build-std"* ]]; then
			cmd+=" -Z build-std=std,panic_abort"
		fi
	elif [[ "${cmd}" == cargo\ * && "${PORT}" == "vita" ]]; then
		# Host cargo emits the runner's ELF. arm-vita-eabi-ld reports
		# "file format not recognized" for anything that is not ARM.
		if [[ "${cmd}" != *" --target "* && "${cmd}" != *"--target="* ]]; then
			cmd+=" --target armv7-sony-vita-newlibeabihf"
		fi
		# No prebuilt std for this tier-3 target.
		if [[ "${cmd}" != *"-Z build-std"* ]]; then
			cmd+=" -Z build-std=std,panic_abort"
		fi
	elif [[ "${cmd}" == cargo\ * && "${PORT}" == "switch" ]]; then
		# Host cargo emits x86_64 ELF (EM: 62); aarch64-none-elf-ld cannot link it.
		if [[ "${cmd}" != *" --target "* && "${cmd}" != *"--target="* ]]; then
			cmd+=" --target aarch64-unknown-linux-gnu"
		fi
	fi
	printf '%s\n' "${cmd}"
}

# --- CLI (skipped when sourced from build.sh / CI) ---
if [[ "${BASH_SOURCE[0]:-}" != "${0:-}" ]]; then
	return 0
fi

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "${ROOT}"

USAGE="usage: $0 switch|dreamcast|vita|ps4|ps5|wasm <core_name>
examples:
  $0 switch genesis_plus_gx
  $0 vita genesis
  $0 ps5 hamoopi
  MAKE_FLAGS='HAVE_CHD=0' $0 switch genesis
see cores.env for the full name list (case-insensitive)"

PORT="${1:-}"
RAW="${2:-}"
if [[ -z "${PORT}" || -z "${RAW}" ]]; then
	echo "${USAGE}" >&2
	exit 1
fi

case "${PORT}" in
	dreamcast) MAKE_PLATFORM=unix ;;
	switch) MAKE_PLATFORM=libnx ;;
	vita) MAKE_PLATFORM=vita ;;
	ps4) MAKE_PLATFORM=orbis ;;
	ps5) MAKE_PLATFORM=unix ;; # Prospero cross-compiles the portable Unix recipes.
	wasm) MAKE_PLATFORM=emscripten ;;
	*)
		echo "${USAGE}" >&2
		exit 1
		;;
esac

if ! core_resolve "${RAW}"; then
	echo "unknown core '${RAW}' — add it to cores.env or pick a name from:" >&2
	core_list_keys | sed 's/^/  /' >&2
	exit 1
fi
if ! core_supports_port "${PORT}" "${CORE_KEY}"; then
	echo "${CORE_KEY} has no libretro build recipe for ${PORT}." >&2
	exit 1
fi

CORE_SLUG="${CORE_KEY}"
BUILD_DIR="cores/build/${PORT}/${CORE_SLUG}"
OUT_DIR="$(core_archive_dir "${PORT}" "${CORE_SLUG}")"
HAMOOPI=0
if [[ "$(core_normalize_key "${CORE_KEY}")" == "HAMOOPI" ]]; then
	HAMOOPI=1
elif [[ "${PORT}" == "ps5" && "${CORE_CMD:-make -f Makefile.libretro}" != make\ * ]]; then
	echo "${CORE_KEY} needs a PS5 build recipe in cores.sh" >&2
	exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
	echo "Docker is required (https://docs.docker.com/get-docker/)." >&2
	exit 1
fi

IMAGE="rombundler-${PORT}"
if [[ "${PORT}" == "ps5" ]]; then
	IMAGE="${ROMBUNDLER_PS5_IMAGE:-${IMAGE}}"
elif [[ "${PORT}" == "ps4" ]]; then
	IMAGE="${ROMBUNDLER_PS4_IMAGE:-${IMAGE}}"
fi
DOCKER_PLATFORM=()
if [[ "${PORT}" == "switch" || "${PORT}" == "wasm" || "${PORT}" == "dreamcast" || "${PORT}" == "ps4" ]]; then
	DOCKER_PLATFORM=(--platform linux/amd64)
fi

if [[ "${SKIP_DOCKER_BUILD:-}" != "1" ]]; then
	docker build "${DOCKER_PLATFORM[@]}" -t "${IMAGE}" -f "docker/Dockerfile.${PORT}" docker/
fi

MAKE_FLAGS="${MAKE_FLAGS:-}"
if [[ "${HAMOOPI}" == "1" ]]; then
	hamoopi_generator=Ninja
	case "${PORT}" in
		switch) hamoopi_toolchain='-DCMAKE_TOOLCHAIN_FILE=platforms/switch/DevkitA64Libnx.cmake -DNINTENDO_SWITCH=ON' ;;
		ps4)
			hamoopi_generator='"Unix Makefiles"'
			hamoopi_toolchain='-DCMAKE_TOOLCHAIN_FILE=platforms/ps4/ps4dev.cmake -DHAMOOPI_PS4=ON'
			;;
		ps5) hamoopi_toolchain='-DCMAKE_TOOLCHAIN_FILE="$PS5_PAYLOAD_SDK/toolchain/prospero.cmake" -DHAMOOPI_PS5=ON -DCMAKE_POSITION_INDEPENDENT_CODE=ON' ;;
	esac
	RUN_CMD="cmake -S . -B build-core -G ${hamoopi_generator} -DCMAKE_BUILD_TYPE=Release -DHAMOOPI_LIBRETRO=ON ${hamoopi_toolchain}"' &&
	cmake --build build-core --target hamoopi_libretro --parallel "$(nproc)" &&
	cmake --install build-core --component HAMOOPI_Libretro --prefix build-core/libretro'
else
	RUN_CMD="$(core_assemble_cmd)"
fi

if [[ "$PORT" == "dreamcast" ]]; then
	RUN_CMD='export PATH="$KOS_BASE/utils/build_wrappers:$KOS_BASE/utils/gnu_wrappers:$PATH"; '"$RUN_CMD"
fi

echo "image: ${IMAGE}"
echo "port: ${PORT} (make platform=${MAKE_PLATFORM})"
echo "core: ${CORE_KEY}"
echo "url: ${CORE_URL}"
echo "branch: ${CORE_BRANCH}"
echo "cmd: ${RUN_CMD}"
echo "out: ${OUT_DIR}/"

rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}" "${OUT_DIR}"

# Clone on the host (auth/network), build inside the toolchain image.
clone_args=(--depth 1)
if [[ -n "${CORE_BRANCH}" ]]; then
	clone_args+=(--branch "${CORE_BRANCH}")
fi
git clone "${clone_args[@]}" "${CORE_URL}" "${BUILD_DIR}"

# Make cores name their makefile with -f / -C. Confirm it exists before docker.
if [[ "${HAMOOPI}" == "0" && "${CORE_CMD:-make -f Makefile.libretro}" == make\ * ]]; then
	mf_dir="."
	mf_file="Makefile.libretro"
	prev=""
	for w in ${CORE_CMD:-make -f Makefile.libretro}; do
		if [[ "${prev}" == "-C" ]]; then
			mf_dir="${w}"
		elif [[ "${prev}" == "-f" ]]; then
			mf_file="${w}"
		fi
		prev="${w}"
	done
	if [[ ! -f "${BUILD_DIR}/${mf_dir}/${mf_file}" ]]; then
		echo "no ${mf_dir}/${mf_file} in ${CORE_URL} (branch ${CORE_BRANCH})" >&2
		exit 1
	fi
fi

# Emscripten: plain `make` uses host cc and produces ELF .o files that wasm-ld
# skips ("neither Wasm object file nor LLVM bitcode") → undefined retro_* symbols.
# emmake injects CC=emcc CXX=em++ AR=emar. EMCC_CFLAGS=-fPIC covers compiles
# that ignore $(fpic); side modules reject non-PIC objects.
DOCKER_ENV=(-e HOME=/tmp -e CORE_BUILD_CMD="${RUN_CMD}")
if [[ "${PORT}" == "wasm" ]]; then
	DOCKER_ENV+=(-e EMCC_CFLAGS="${EMCC_CFLAGS:-} -fPIC")
	# Side modules reject non-PIC objects. Rust does not read EMCC_CFLAGS.
	# Match RUN_CMD: cores.env may name compilar.sh, which wasm rewrites
	# to cargo. panic=abort has to cover the rebuilt std as well.
	if [[ "${RUN_CMD}" == cargo\ * ]]; then
		DOCKER_ENV+=(
			-e RUSTC_BOOTSTRAP=1
			-e "CARGO_TARGET_WASM32_UNKNOWN_EMSCRIPTEN_RUSTFLAGS=-C link-self-contained=no -C panic=abort -C relocation-model=pic ${RUSTFLAGS:-}"
		)
	fi
elif [[ "${PORT}" == "vita" && "${RUN_CMD}" == cargo\ * ]]; then
	# cc/rusqlite do not infer arm-vita-eabi-* from this triple.
	DOCKER_ENV+=(
		-e RUSTC_BOOTSTRAP=1
		-e CC_armv7_sony_vita_newlibeabihf=/usr/local/vitasdk/bin/arm-vita-eabi-gcc
		-e CXX_armv7_sony_vita_newlibeabihf=/usr/local/vitasdk/bin/arm-vita-eabi-g++
		-e AR_armv7_sony_vita_newlibeabihf=/usr/local/vitasdk/bin/arm-vita-eabi-ar
		-e CARGO_TARGET_ARMV7_SONY_VITA_NEWLIBEABIHF_LINKER=/usr/local/vitasdk/bin/arm-vita-eabi-gcc
		-e "CARGO_TARGET_ARMV7_SONY_VITA_NEWLIBEABIHF_RUSTFLAGS=-C link-self-contained=no -C panic=abort ${RUSTFLAGS:-}"
		-e "LIBSQLITE3_FLAGS=-DSQLITE_OMIT_WAL -DSQLITE_MAX_MMAP_SIZE=0 -DSQLITE_OMIT_LOAD_EXTENSION"
	)
fi
docker run --rm \
	"${DOCKER_PLATFORM[@]}" \
	-u "$(id -u):$(id -g)" \
	-v "${ROOT}:/src" \
	-w "/src/${BUILD_DIR}" \
	"${DOCKER_ENV[@]}" \
	"${IMAGE}" \
	bash -lc 'set -euo pipefail
eval "$CORE_BUILD_CMD"'

if [[ "${HAMOOPI}" == "1" ]]; then
	PACKAGE_DIR="${BUILD_DIR}/build-core/libretro"
	test -s "${PACKAGE_DIR}/cores/hamoopi_libretro.a"
	test -f "${PACKAGE_DIR}/system/hamoopi/SETUP.lua"
	rm -rf "${OUT_DIR%/cores}"
	mv "${PACKAGE_DIR}" "${OUT_DIR%/cores}"
	rm -rf "${BUILD_DIR}"
	echo "built: ${OUT_DIR}/hamoopi_libretro.a"
	echo "done. link with: bash build.sh ${PORT} ${OUT_DIR}/hamoopi_libretro.a"
	exit 0
fi

ARTIFACTS=()
while IFS= read -r -d '' art; do
	ARTIFACTS+=("${art}")
done < <(find "${BUILD_DIR}" -type f \( -name '*_libretro*.a' -o -name '*_libretro*.bc' \) -print0)
if [[ ${#ARTIFACTS[@]} -eq 0 ]]; then
	echo "build finished but no *_libretro*.a / *.bc found under ${BUILD_DIR}" >&2
	exit 1
fi

for art in "${ARTIFACTS[@]}"; do
	base="$(basename "${art}")"
	dest="${OUT_DIR}/${base}"
	# STATIC_LINKING cores (e.g. Genesis on emscripten) write an ar archive
	# but name it *.bc. emcc treats *.bc as LLVM bitcode and fails with
	# "expected integer" / "!<arch>". Normalize to *.a for linking.
	if [[ "$(head -c 7 "${art}" 2>/dev/null || true)" == '!<arch>' ]]; then
		dest="${OUT_DIR}/$(basename "${base}" .bc)"
		case "${dest}" in
			*.a) ;;
			*) dest="${dest}.a" ;;
		esac
	fi
	cp -f "${art}" "${dest}"
	echo "built: ${dest}"
	LAST_OUT="${dest}"
done

rm -rf "${BUILD_DIR}"
echo "done. link with: bash build.sh ${PORT} ${LAST_OUT}"
