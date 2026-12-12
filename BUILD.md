# Building ROMBundler

The Make targets use per-port Docker images by default and require GNU Make. See [local builds](#local-cmake) for the `NATIVE=1` option and direct CMake commands. CI planning also uses Python 3. Dependency tags are in `versions.env`.

## Dependencies

- **Desktop:** GLFW 3 and OpenAL (fetched by CMake), OpenGL 2.1
- **Switch:** libnx + switch-mesa (OpenGL 4.3 / EGL), libnx `audout`
- **Vita:** vitasdk + vitaGL / GLSL ES, `sceAudioOut`
- **PS4:** OpenOrbis, VideoOut and AudioOut with an installable PKG
- **PS5:** ps5-payload-sdk and ProsperoStore native title tools, VideoOut and AudioOut
- **WASM:** Emscripten (GLFW3, WebGL2 / GLES3, OpenAL)

## Docker builds

```shell
make -C ports/psp
make -C ports/psp CORE=fceumm ROM=/path/to/game.nes
make -f Makefile.libretro PORT=psp CORE=fceumm
make -f Makefile.libretro PORT=macos CORE=genesis
make -C ports/tvos VARIANT=simulator
```

From the repository root, `make psp` and `make build PORT=psp` are shortcuts for the frontend build. With `-C`, relative paths for `ROM`, `CORE_LIB` and `SIDE_MODULE` start in the selected port directory. The root shortcuts resolve paths from the repository root.

Run `make libretro PORT=<port> CORE=<name>` to compile a supported core from [`cores.env`](cores.env) in the port's toolchain image. Android, iOS, Linux, macOS, PS3, tvOS, Windows, Xbox, Xbox 360 and Zeebo support `fceumm`. The Cores workflow uses the same recipes.

Ports that link static cores accept `CORE=<name>` in the frontend build or `CORE_LIB` for a prebuilt archive. On desktop, selecting HAMOOPI in CD bundles the runtime library (`.dylib`, `.so`, or `.dll`), the game assets, and a configured `config.ini`. To build the same bundle locally, run `make build PORT=linux CORE=hamoopi` with `linux`, `macos`, or `windows` as the port. For a separate desktop core build, copy the library from `cores/<port>/` into the frontend bundle and set `core` in `config.ini`. [Desktop guide](ports/shared/docs/desktop.md)

Cores uses the default target for each port. The macOS Genesis Plus GX build produces `cores/macos/genesis_plus_gx_libretro_x86_64.dylib` by default. Pass `VARIANT=arm64` on Apple Silicon to build `genesis_plus_gx_libretro_arm64.dylib`. For an iOS or tvOS simulator core, pass `VARIANT=simulator`.

Use `ROM` to include a game on ports that support it. `make loader PORT=wasm` builds the GitHub Pages loader. `make side-module PORT=wasm SIDE_MODULE=core.a` creates `dist/<core>.wasm`.

Each command runs CMake inside the corresponding toolchain image. The existing CMake presets remain available for direct use. Desktop links GLFW and OpenAL-Soft statically. WASM uses Emscripten ports. Output is the folder `dist/ROMBundler-<port>-<core>-<arch>/` (`core` defaults to `dummy`). The PS4 build writes ROMBundler.pkg and the PS5 build writes `rombundler-ps5-title.zip` in that folder. If the BennuGD64 toolchain image is already installed, reuse it with `SKIP_DOCKER_BUILD=1 ROMBUNDLER_PS5_IMAGE=bennugd64-ps5 make build PORT=ps5`.

Make refreshes a CMake cache that still points to a toolchain in the old layout. With direct CMake, run `cmake --fresh --preset <name>` once for an existing build directory.

Make and the CMake presets put build files in `build/<port>/`, with a suffix for variants such as `build/tvos-simulator/`. Run `make clean` from the repository root to remove `build/` and `dist/`. Compiled Libretro cores stay in `cores/`.

### Toolchain shell

Run `make shell PORT=psp` to enter the toolchain container with the repository mounted at `/src`. The command prints the CMake invocation for that port. `sdk` is an alias for `shell`.

### Dev Containers

Zed, VS Code, and Cursor can use [Dev Containers](https://containers.dev/) (`.devcontainer/`). Linux is the default. Use the configuration picker to select the port's toolchain. The container builds from the port's Dockerfile and mounts the repository at `/src`.

## Adding a port

Use a lowercase ID made of letters and digits. Put the port's files in the following locations.

- `ports/<id>/Makefile` declares the frontend toolchain and ROM support.
- `ports/<id>/port.mk` holds shared settings, including CI targets and Libretro recipes.
- `ports/<id>/cmake/` contains the platform descriptor, toolchains, frontend rules, and any named presets. Register `cmake/CMakePresets.json` in the root `CMakePresets.json`.
- `ports/<id>/src/` contains platform-specific source code and headers.
- `ports/<id>/assets/` contains configuration templates and files included in the bundle.
- `ports/<id>/scripts/` contains tools used by the port's build or packaging steps.
- `ports/<id>/packaging/` contains packaging projects such as Android's Gradle project.
- `ports/<id>/Dockerfile` provides the toolchain image, with `ports/` as the build context.
- `ports/<id>/docs/` contains port documentation and licenses that can be shipped with the bundle.
- `.devcontainer/<id>/devcontainer.json` exposes the toolchain in the editor's configuration picker.

Use `ports/shared/` for files used by multiple ports. It holds common Make and CMake rules in `mk/` and `cmake/`, shared platform sources in `src/`, and reusable assets, scripts, and documentation in `assets/`, `scripts/`, and `docs/`.

For example, save this as `ports/example/Makefile`:

```make
PORT_TOOLCHAIN := ports/example/cmake/example.toolchain.cmake
PORT_ROM_VAR := ROMBUNDLER_EXAMPLE_ROM

include port.mk
include ../shared/mk/port.mk ../shared/mk/frontend.mk
```

In `ports/example/port.mk`, set the image platform and CI artifact.

```make
PORT_LOCAL_DOCKER_PLATFORM := linux/amd64
CI_ARTIFACT := example-powerpc
```

A single CI target needs only `CI_ARTIFACT`. The defaults are `ubuntu-24.04`, 90 minutes and `linux/amd64`. Set `CI_RUNNER`, `CI_TIMEOUT` or `CI_DOCKER_PLATFORM` to override them. Use `CI_ROWS` for multiple targets. Each row contains artifact, runner, variant, timeout and Docker platform, separated by `|`. Separate rows with spaces.

A port that builds cores from the catalog sets `PORT_MAKE_PLATFORM` in its `port.mk`. Keep Docker image settings, toolchain flags such as `PORT_CORE_MAKE_FLAGS`, and CI targets in that file. The root `Makefile.libretro` loads the settings for the selected `PORT`. The frontend includes its local `port.mk` before `include ../shared/mk/port.mk ../shared/mk/frontend.mk`.

Ports use the full catalog in [`cores.env`](cores.env) by default. The shared [port rules](ports/shared/mk/port.mk) record known incompatibilities and report which toolchain settings each port provides. The build and the CI planner use that information to select compatible cores.

The Cores workflow calls `ci-build`, which uses the port's `CI_CORE_TARGET` and defaults to `build`. WASM selects `side-module`. Desktop ports set `PORT_CORE_SHARED_EXT` to publish libraries for runtime loading.

Each record in [`cores.env`](cores.env) uses `CORE_NAME=URL,BRANCH,BUILD_CMD`. The build command runs from the cloned repository. In the command, `@port@` expands to the selected port. An explicit `@cmake_config@` or `@cargo_config@` requires the corresponding toolchain configuration. The root [Makefile.libretro](Makefile.libretro) publish the HAMOOPI archive and its system files together.

For a new port that requires explicit CMake selection, put this guard at the top of `cmake/platform.cmake`:

```cmake
if (NOT ROMBUNDLER_PORT)
  return ()
endif ()

set (ROMBUNDLER_PORT_OS "Example")
set (ROMBUNDLER_ARCH "powerpc")
set (ROMBUNDLER_PLATFORM_FILE "${CMAKE_CURRENT_LIST_DIR}/frontend.cmake")
```

Run `make -C ports/<id>` to build the frontend. Use `make -f Makefile.libretro PORT=<id> CORE=<name>` for a standalone core build. The `all` matrix discovers the descriptor automatically. To expose the port as an individual choice in GitHub's manual dropdowns, add its ID to the relevant workflows' `workflow_dispatch` options.

CI checks the manual dropdowns against the port metadata and `cores.env`. The Cores platform dropdown lists ports with standalone Libretro builds. Run `make check-dropdowns` locally with PyYAML installed for the selected Python interpreter.

## Local CMake

Build without Docker from the repository root using a C/C++ toolchain, Ninja, and CMake 3.25 or later. The project uses preset schema version 6. [CMake preset versions](https://cmake.org/cmake/help/latest/manual/cmake-presets.7.html#versions)

`NATIVE=1` runs the Make frontend build with the local toolchain. It keeps a separate CMake build directory, such as `build/macos-native/`, and stages the package in `dist/`.

```shell
make build PORT=macos NATIVE=1
make build PORT=linux NATIVE=1
```

For a target that links a static Libretro core, compile the core separately and pass its archive as `CORE_LIB`. You can pass extra CMake configuration arguments as `CMAKE_ARGS`.

### Libretro cores

From the repository root, use `Makefile.libretro` to build a core from [`cores.env`](cores.env) with the local macOS, Linux, or Windows toolchain. On Windows, use an MSYS2 shell with a native GCC toolchain, such as UCRT64, and put GNU Make and Git on `PATH`.

```shell
make -f Makefile.libretro CORE=genesis_plus_gx STATIC=0
make -f Makefile.libretro CORE=genesis_plus_gx STATIC=1
```

The native build stages the library under `cores/<host>-native/`. `STATIC=0` is the native default and selects `.dylib` on macOS, `.so` on Linux, and `.dll` on Windows for `core` in `config.ini`. For desktop builds, `STATIC=1` selects `.a` for link-time use and requires a Make recipe that supports `STATIC_LINKING`. Build the archive with the toolchain for the frontend's target before passing it as `CORE_LIB`.

In the GitHub Actions **CI**, **CD**, and **Cores** workflows, the **static** dropdown defaults to `auto`, which uses each port's usual format. Select `0` for desktop shared libraries or `1` for static cores. When you select all platforms, the planner includes the platforms compatible with that format. In CI and CD, `1` links the core into the desktop executable and gives the bundle a `-static` suffix. The equivalent local build is `make build PORT=linux CORE=hamoopi STATIC=1`. To build just the core, run `make -f Makefile.libretro PORT=linux CORE=hamoopi STATIC=1`.

CD and Cores downloads use `static-` or `dynamic-` prefixes based on the actual format. WASM side modules use `dynamic-` because the loader opens them at runtime.

For HAMOOPI, desktop `STATIC=1` enables its upstream static CMake target. For macOS Docker builds, set `VARIANT=arm64` to target Apple Silicon. The build stores the static core and its assets in `hamoopi-static/` alongside the shared package in `hamoopi/`.

### Desktop

On macOS with Clang, use the host preset for the architecture of your Mac.

```shell
cmake --preset macos
cmake --build --preset macos
```

On Linux, use the Linux host preset.

```shell
cmake --preset linux
cmake --build --preset linux
```

CMake downloads GLFW and OpenAL. The build stages the executable and `config.ini` under `dist/`. Run the executable from that folder. [Desktop guide](ports/shared/docs/desktop.md)

The native macOS Make build uses CoreAudio and disables the optional PortAudio backend to avoid a conflict with Homebrew's `fmt` headers. If you hit that conflict with direct CMake, reconfigure with `cmake --preset macos -DALSOFT_BACKEND_PORTAUDIO=OFF` and run the build again.

### ZeebX on desktop

Run Cargo from the root of a ZeebX checkout that contains the `zeebx-libretro` package.

```shell
cargo build --release -p zeebx-libretro
```

On macOS, copy `target/release/libzeebx_libretro.dylib` and your ROM into the ROMBundler package under `dist/`. Set the paths in the package's `config.ini`. On Linux, use `libzeebx_libretro.so`.

```ini
core = ./libzeebx_libretro.dylib
rom = ./game.bin
```

### WASM and consoles

Install the toolchain for the target platform locally. Build the Libretro core separately for that target and pass the absolute path of its static archive to CMake. With Emscripten active in the shell, build a WASM bundle with these commands. [WASM guide](ports/wasm/docs/wasm.md)

```shell
cmake --preset wasm -DROMBUNDLER_CORE_LIBRARY=/path/to/libzeebx_libretro.a
cmake --build --preset wasm
```

With the Switch toolchain installed, use the Switch preset and an archive compiled for libnx. [Switch guide](ports/switch/docs/switch.md)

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

Manual [CI](.github/workflows/ci.yml) and [CD](.github/workflows/cd.yml) runs offer `platform`, `core`, and `static` dropdowns. CI defaults to platform `all` with the `dummy` core. CD defaults to `ps5` with the HAMOOPI core. To bundle HAMOOPI, select `linux`, `macos`, `windows`, `switch`, `ps4`, or `ps5`. Push, pull request, and release builds continue to target all platforms with the demo core. The CD job for WASM side modules runs for `wasm`, `all`, and releases.

## Platform guides

- [Desktop](ports/shared/docs/desktop.md) (Linux, Windows, macOS)
- [Android](ports/android/docs/android.md)
- [Nintendo Switch](ports/switch/docs/switch.md)
- [PlayStation Portable](ports/psp/docs/psp.md)
- [PlayStation Vita](ports/vita/docs/vita.md)
- [iOS](ports/ios/docs/ios.md)
- [Pandora](ports/pandora/docs/pandora.md)
- [Xbox 360](ports/xbox360/docs/xbox360.md)
- [Dreamcast](ports/dreamcast/docs/dreamcast.md)
- [Xbox](ports/xbox/docs/xbox.md)
- [Nintendo Wii](ports/wii/docs/wii.md)
- [Zeebo](ports/zeebo/docs/zeebo.md)
- [PlayStation 2](ports/ps2/docs/ps2.md)
- [PlayStation 3](ports/ps3/docs/ps3.md)
- [PlayStation 4](ports/ps4/docs/ps4.md)
- [PlayStation 5](ports/ps5/docs/ps5.md)
- [tvOS](ports/tvos/docs/tvos.md)
- [WebAssembly](ports/wasm/docs/wasm.md)
