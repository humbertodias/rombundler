# PlayStation 3

    make build PORT=ps3
    make build PORT=ps3 CORE_LIB=/path/to/ppu_libretro.a ROM=/path/to/game.rom

The Docker build writes ROMBundler.pkg to dist/ROMBundler-PS3-<core>-ppu/.
Install the package on a PS3 set up to run homebrew.
