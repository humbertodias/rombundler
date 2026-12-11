# Building ROMBundler

Ports live in separate Docker images. GNU Make and [Docker](https://www.docker.com/get-started/) are required. CI planning also uses Python 3. Dependency tags are in `versions.env`.

## Dependencies

- **Desktop:** GLFW 3 and OpenAL (fetched by CMake), OpenGL 2.1
- **Switch:** libnx + switch-mesa (OpenGL 4.3 / EGL), libnx `audout`
- **Vita:** vitasdk + vitaGL / GLSL ES, `sceAudioOut`
- **PS4:** OpenOrbis, VideoOut and AudioOut with an installable PKG
- **PS5:** ps5-payload-sdk and ProsperoStore native title tools, VideoOut and AudioOut
- **WASM:** Emscripten (GLFW3, WebGL2 / GLES3, OpenAL)

## Docker builds

```shell
make build PORT=linux
make build PORT=windows
make build PORT=macos
make build PORT=macos VARIANT=arm64
make build PORT=switch
make build PORT=switch CORE_LIB=/path/to/genesis_plus_gx_libretro_libnx.a
make build PORT=switch CORE=genesis_plus_gx
make build PORT=switch CORE=genesis
make build PORT=vita
make build PORT=vita CORE=genesis
make build PORT=ps4
make build PORT=ps4 CORE=hamoopi
make build PORT=ps5
make build PORT=ps5 CORE=hamoopi
make build PORT=ps5 CORE_LIB=/path/to/ps5_libretro.a ROM=/path/to/game.rom
make build PORT=wasm
make loader PORT=wasm
make side-module PORT=wasm SIDE_MODULE=core_libretro.a
make build PORT=wasm CORE=genesis_plus_gx
make build PORT=wasm CORE=genesis ROM=game.md
```

Set `CORE` to a name in [`cores.env`](cores.env) to compile a static core in the port's toolchain image. Use `CORE_LIB` to link an existing archive and `ROM` to include a game on ports that support it. `make loader PORT=wasm` builds the GitHub Pages loader. `make side-module PORT=wasm SIDE_MODULE=core.a` creates `dist/<core>.wasm`.

Each command runs CMake inside the corresponding toolchain image. The existing CMake presets remain available for direct use. Desktop links GLFW and OpenAL-Soft statically. WASM uses Emscripten ports. Output is the folder `dist/ROMBundler-<port>-<core>-<arch>/` (`core` defaults to `dummy`). The PS4 build writes ROMBundler.pkg and the PS5 build writes `rombundler-ps5-title.zip` in that folder. If the BennuGD64 toolchain image is already installed, reuse it with `SKIP_DOCKER_BUILD=1 ROMBUNDLER_PS5_IMAGE=bennugd64-ps5 make build PORT=ps5`.

### Toolchain shell

Repo mounted at `/src`:

```shell
make shell PORT=linux
make shell PORT=windows
make shell PORT=macos
make shell PORT=switch
make shell PORT=vita
make shell PORT=ps5
make shell PORT=wasm
```

`sdk` is an alias for `shell`. Then e.g. `cmake --preset switch && cmake --build --preset switch`.

### Dev Containers

Zed, VS Code, and Cursor can use [Dev Containers](https://containers.dev/) (`.devcontainer/`). Default is Linux; pick **Windows (MinGW)**, **macOS (osxcross)**, **Switch (devkitA64)**, **Vita (vitasdk)**, or **WASM (Emscripten)** in the config picker.

## Adding a port

Use a lowercase ID made of letters and digits. Put the port's files in the following locations.

- `ports/<id>/makefile.<id>` declares the frontend toolchain, ROM support and CI targets.
- `ports/<id>/makefile.libretro.<id>` declares libretro recipes for ports that build cores from the catalog.
- `ports/<id>/platform.cmake` selects the CMake frontend and sets the bundle platform and architecture.
- `docker/Dockerfile.<id>` provides the toolchain image.

For example, a PowerPC port can use this frontend makefile.

```make
PORT := example
PORT_TOOLCHAIN := cmake/toolchains/example.cmake
PORT_ROM_VAR := ROMBUNDLER_EXAMPLE_ROM
PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
CI_ROWS := example-powerpc|ubuntu-24.04||90|linux/amd64

include mk/frontend.mk
```

Each CI row contains the artifact name, runner, CLI variant, timeout in minutes and Docker platform. Use a space between rows. Declare variant aliases with `PORT_VARIANT_ALIASES := simulator:simulator` and place an optional variant toolchain in `ports/<id>/<variant>.toolchain.cmake`.

A libretro makefile declares `PORT`, `PORT_MAKE_PLATFORM`, and optionally `PORT_ALLOWED_CORES`, `PORT_EXCLUDED_CORES` and `PORT_CORE_MAKE_FLAGS`. An empty allowlist enables the catalog. End the file with the shared rules:

```make
include mk/libretro.mk
```

For a new port that requires explicit CMake selection, put this guard at the top of its platform module:

```cmake
if (NOT ROMBUNDLER_PORT)
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Example")
set (ROMBUNDLER_ARCH "powerpc")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Example.cmake")
```

Run `make build PORT=<id>` or `make -f ports/<id>/makefile.<id>` from the repository root. Use `make -f ports/<id>/makefile.libretro.<id> CORE=<name>` for a standalone core build. The `all` matrix discovers the descriptor automatically. To expose the port as an individual choice in GitHub's manual dropdowns, add its ID to the relevant workflows' `workflow_dispatch` options.

## Local CMake

With a host toolchain, CMake 3.24+, and Ninja:

```shell
cmake --preset linux    # or macos on Darwin, wasm with emsdk, etc.
cmake --build --preset linux
```

Example with a static archive on Switch:

```shell
cmake --preset switch -DROMBUNDLER_CORE_LIBRARY=/path/to/core.a
cmake --build --preset switch
```

## Static libretro cores (`.a`)

Two steps under the hood (core archive, then frontend link). One command:

```shell
make build PORT=switch CORE=genesis_plus_gx
make build PORT=switch CORE=genesis
```

To build the archive and frontend separately:

```shell
make libretro PORT=switch CORE=genesis_plus_gx
make build PORT=switch CORE_LIB=cores/switch/genesis_plus_gx_libretro_libnx.a
```

Names live in [`cores.env`](cores.env) (`NAME=git-url,branch,command`). Add a line there to register a new core; lookup is case-insensitive (docs use lowercase). Archives land in `cores/<port>/` (gitignored). Optional make knobs: `MAKE_FLAGS='HAVE_CHD=0' make build PORT=switch CORE=genesis`.

CI: [`.github/workflows/cores.yml`](.github/workflows/cores.yml) — manual runs have dropdowns for platform and core. The platform defaults to `all`, with individual choices for ports that provide a libretro makefile. For the core, choose a name from `cores.env`, `all` for all compatible entries, or `dummy` to skip the build. Push smoke tests build `genesis_plus_gx` and `snes9x2010` for Switch, Vita, and WASM, `hamoopi` for PS4, and the `PORT_PUSH_CORES` overrides for ports that declare them. PS4 and PS5 artifacts include the core and any bundled system files. The WASM job also links the chosen core into a droppable side module.

Manual [CI](.github/workflows/ci.yml) and [CD](.github/workflows/cd.yml) runs offer a platform dropdown. CI defaults to `all`. CD defaults to `ps5` with the HAMOOPI core. Choose `switch`, `ps4`, or `ps5` when building HAMOOPI. Push, pull request, and release builds continue to target all platforms with the demo core. The CD job for WASM side modules runs for `wasm`, `all`, and releases.

Per-port notes: [doc/desktop.md](doc/desktop.md), [doc/switch.md](doc/switch.md), [doc/vita.md](doc/vita.md), [doc/ps4.md](doc/ps4.md), [doc/ps5.md](doc/ps5.md), [doc/wasm.md](doc/wasm.md).
