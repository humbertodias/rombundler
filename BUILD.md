# Building ROMBundler

Ports live in separate Docker images. Only [Docker](https://www.docker.com/get-started/) is required. Dependency tags are in `versions.env`.

## Dependencies

- **Desktop:** GLFW 3 and OpenAL (fetched by CMake), OpenGL 2.1
- **Switch:** libnx + switch-mesa (OpenGL 4.3 / EGL), libnx `audout`
- **Vita:** vitasdk + vitaGL / GLSL ES, `sceAudioOut`
- **PS4:** OpenOrbis, VideoOut and AudioOut with an installable PKG
- **PS5:** ps5-payload-sdk and ProsperoStore native title tools, VideoOut and AudioOut
- **WASM:** Emscripten (GLFW3, WebGL2 / GLES3, OpenAL)

## Docker builds

```shell
bash build.sh linux
bash build.sh windows
bash build.sh macos
bash build.sh macos arm64
bash build.sh switch
bash build.sh switch /path/to/genesis_plus_gx_libretro_libnx.a
bash build.sh switch --fetch-core genesis_plus_gx
bash build.sh switch --fetch-core genesis
bash build.sh vita
bash build.sh vita --fetch-core genesis
bash build.sh ps4
bash build.sh ps4 --fetch-core hamoopi
bash build.sh ps5
bash build.sh ps5 --fetch-core hamoopi
bash build.sh ps5 --core /path/to/ps5_libretro.a --rom /path/to/game.rom
bash build.sh wasm
bash build.sh wasm --loader
bash build.sh wasm --side-module core_libretro.a
bash build.sh wasm --fetch-core genesis_plus_gx
bash build.sh wasm --fetch-core genesis --rom game.md
```

`--fetch-core` (Switch, Vita, PS4, PS5, and WASM) runs [`cores.sh`](cores.sh) in the same image, then links the resulting `.a` / `.bc` into ROMBundler. Pass a **name** from [`cores.env`](cores.env) (case-insensitive — prefer lowercase). Or pass an existing archive path / `--core` as before. WASM also accepts `--rom` to preload a game into the Emscripten FS (required for Genesis — it will not run on `/dummy.bin`). `bash build.sh wasm --loader` is the GitHub Pages page: it does not bake a core or a ROM. `bash build.sh wasm --side-module core.a` writes `dist/<core>.wasm`, a side module that page can load.

Each command runs CMake inside the corresponding toolchain image. The existing CMake presets remain available for direct use. Desktop links GLFW and OpenAL-Soft statically. WASM uses Emscripten ports. Output is the folder `dist/ROMBundler-<port>-<core>-<arch>/` (`core` defaults to `dummy`). The PS4 build writes ROMBundler.pkg and the PS5 build writes `rombundler-ps5-title.zip` in that folder. If the BennuGD64 toolchain image is already installed, reuse it with `SKIP_DOCKER_BUILD=1 ROMBUNDLER_PS5_IMAGE=bennugd64-ps5 bash build.sh ps5`.

### Toolchain shell

Repo mounted at `/src`:

```shell
bash build.sh linux shell
bash build.sh windows shell
bash build.sh macos shell
bash build.sh switch shell
bash build.sh vita shell
bash build.sh ps5 shell
bash build.sh wasm shell
```

`sdk` is an alias for `shell`. Then e.g. `cmake --preset switch && cmake --build --preset switch`.

### Dev Containers

Zed, VS Code, and Cursor can use [Dev Containers](https://containers.dev/) (`.devcontainer/`). Default is Linux; pick **Windows (MinGW)**, **macOS (osxcross)**, **Switch (devkitA64)**, **Vita (vitasdk)**, or **WASM (Emscripten)** in the config picker.

## Adding a port

Use a lowercase ID made of letters and digits. Put the port's files in the following locations.

- `ports/<id>/port.sh` declares its toolchain, optional core and ROM support, and CI targets.
- `ports/<id>/platform.cmake` selects the CMake frontend. Set `ROMBUNDLER_PORT_OS`, `ROMBUNDLER_ARCH` and `ROMBUNDLER_PLATFORM_FILE`.
- `docker/Dockerfile.<id>` provides the toolchain. Keep port-specific frontend code, CMake and packaging with the port.

For example, a PowerPC port with a static core supplied by the caller could use this descriptor.

```bash
PORT_TOOLCHAIN=cmake/toolchains/example.cmake
PORT_ROM_VAR=ROMBUNDLER_EXAMPLE_ROM
PORT_LOCAL_DOCKER_PLATFORM=linux/amd64
CI_ROWS=(
  'example-powerpc|ubuntu-24.04||90|linux/amd64'
)
```

Each CI row contains the artifact name, runner, CLI variant, timeout in minutes and Docker platform. The variant may be empty. For ports with multiple variants, declare accepted names with `PORT_VARIANT_ALIASES=(simulator:simulator)`. A variant can override the toolchain with `ports/<id>/<variant>.toolchain.cmake`. Set `PORT_MAKE_PLATFORM` to enable `--fetch-core` and provide the corresponding `PORT_ALLOWED_CORES` list. An empty allowlist enables the full catalog. `PORT_EXCLUDED_CORES` can exclude specific keys. Use `PORT_CORE_MAKE_FLAGS` for defaults specific to that toolchain.

For a port selected through `build.sh`, start its CMake module with the following guard so a bare CMake configure still detects the host or existing toolchain.

```cmake
if (NOT ROMBUNDLER_PORT)
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Example")
set (ROMBUNDLER_ARCH "powerpc")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_SOURCE_DIR}/cmake/platforms/Example.cmake")
```

Run `./build.sh <id>` to build it. The `all` matrix discovers the descriptor automatically. To expose the port as an individual choice in GitHub's manual dropdowns, add its ID to the relevant workflows' `workflow_dispatch` options.

## Local CMake

With a host toolchain, CMake 3.24+, and Ninja:

```shell
cmake --preset linux    # or macos on Darwin, wasm with emsdk, etc.
cmake --build --preset linux
```

Static cores (Switch / Vita / PS4 / PS5 / WASM):

```shell
cmake --preset switch -DROMBUNDLER_CORE_LIBRARY=/path/to/core.a
cmake --build --preset switch
```

## Static libretro cores (`.a`)

Two steps under the hood (core archive, then frontend link). One command:

```shell
bash build.sh switch --fetch-core genesis_plus_gx
bash build.sh switch --fetch-core genesis
```

Or keep them separate with [`cores.sh`](cores.sh):

```shell
bash cores.sh switch genesis_plus_gx
bash build.sh switch cores/switch/genesis_plus_gx_libretro_libnx.a
```

Names live in [`cores.env`](cores.env) (`NAME=git-url,branch,command`). Add a line there to register a new core; lookup is case-insensitive (docs use lowercase). Archives land in `cores/<port>/` (gitignored). Optional make knobs: `MAKE_FLAGS='HAVE_CHD=0' bash build.sh switch --fetch-core genesis`.

CI: [`.github/workflows/cores.yml`](.github/workflows/cores.yml) — manual runs have dropdowns for platform and core. The platform defaults to `all`, with individual choices for Switch, Vita, PS4, PS5, and WASM. For the core, choose a name from `cores.env`, `all` for all compatible entries, or `dummy` to skip the build. Push smoke tests build `genesis_plus_gx` and `snes9x2010` for Switch, Vita, and WASM, `hamoopi` for PS4, and `fceumm` for PS5. PS4 and PS5 artifacts include the core and any bundled system files. The WASM job also links the chosen core into a droppable side module.

Manual [CI](.github/workflows/ci.yml) and [CD](.github/workflows/cd.yml) runs offer a platform dropdown. CI defaults to `all`. CD defaults to `ps5` with the HAMOOPI core. Choose `switch`, `ps4`, or `ps5` when building HAMOOPI. Push, pull request, and release builds continue to target all platforms with the demo core. The CD job for WASM side modules runs for `wasm`, `all`, and releases.

Per-port notes: [doc/desktop.md](doc/desktop.md), [doc/switch.md](doc/switch.md), [doc/vita.md](doc/vita.md), [doc/ps4.md](doc/ps4.md), [doc/ps5.md](doc/ps5.md), [doc/wasm.md](doc/wasm.md).
