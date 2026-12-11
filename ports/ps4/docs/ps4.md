# PlayStation 4

Run the PS4 build from the ROMBundler root with Docker.

    make build PORT=ps4
    make build PORT=ps4 CORE=hamoopi
    make build PORT=ps4 CORE_LIB=/path/to/core_libretro.a ROM=/path/to/game.rom

The build creates an installable homebrew package named `ROMBundler.pkg` in
`dist/ROMBundler-PS4-<core>-x86_64/`. The ROM and configuration are read from
`/app0/data/`. For HAMOOPI, use the packaged core layout with `system/` beside
`cores/`. Its data files are included in the PKG, and it starts without
a `ROM` setting.

The runtime writes its log and SRAM under /data/rombundler/. To override the
bundled configuration, place rombundler.ini in that directory. If the title
cannot open its shared log, it tries /download0/rombundler.log.

The controller of the initial user is discovered first. Assign another
DualShock to a second profile or guest for local multiplayer. Hold Options
and press the touchpad on the first controller to exit.
