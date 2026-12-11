# Nintendo Wii

    make build PORT=wii
    make build PORT=wii CORE=fceumm ROM=/path/to/game.nes

Copy the apps folder from dist/ROMBundler-Wii-<core>-powerpc/ to the root of
your SD card, then open ROM Bundler in the Homebrew Channel. The Wii port reads
config.ini and the ROM from apps/rombundler/. It writes save.srm and
rombundler.log to the same directory. Start + Select exits.
