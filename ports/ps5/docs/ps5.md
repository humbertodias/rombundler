# PlayStation 5

`make build PORT=ps5` creates a native homebrew title for x86_64 using the
same SDK and ProsperoStore tooling as BennuGD64. By default, the
bundled test core draws moving color bars.

```sh
make build PORT=ps5 CORE_LIB=/path/to/core_libretro.a ROM=/path/to/game.rom
```

To build HAMOOPI from source and bundle its assets, run `make build PORT=ps5 CORE=hamoopi`. Use `make libretro PORT=ps5 CORE=hamoopi` to build just the
libretro package. Its archive is at
`cores/ps5/hamoopi/cores/hamoopi_libretro.a`.

Use a PS5-compatible static libretro archive built with position-independent
code and a software renderer. The port uses nearest-neighbor scaling with
aspect ratio and rotation, stereo audio and one DualSense. Touch pad maps to
Select. Hold Options and press the touch pad to exit and save SRAM.

For a libretro package with a `cores/` and a `system/` directory, pass the
archive under `cores/`. The build bundles `system/` as `/app0/system/` and
reports that path to the core. For example, the HAMOOPI package starts from its
bundled `system/hamoopi/SETUP.lua` with the default `ROM` setting.

Extract `dist/ROMBundler-PS5-<core>-x86_64/rombundler-ps5-title.zip` so
`PPSA62451/` is directly inside the directory scanned by your native
homebrew loader, for example `/data/homebrew/`. Keep executable permissions
on `eboot.bin` and `sce_module/libc.prx`.

The shared CI build matrix uses `make build PORT=ps5`. Manual CD runs pass the
selected core to the build and provide the native title ZIP as an artifact.
GitHub releases publish the demo as `ROMBundler-PS5-dummy-x86_64.zip`.

The packaged ROM and config are in `/app0/data/`. For runtime overrides, use
`/download0/rombundler.ini` and `/download0/options.ini`. Use an absolute
`rom=` path in the config. SRAM and fatal errors are written to
`/download0/save.srm` and `/download0/rombundler-error.log`.

Startup messages, core output, and fatal signals go to
`/data/rombundler/rombundler.log`, with `/download0/rombundler.log` as a
fallback. The first message is also sent to the kernel log. Replace the
complete title folder when updating the build so the loader reads the new
`sce_sys/param.json` along with the executable.
