# PlayStation 2

    bash build.sh ps2
    bash build.sh ps2 --fetch-core fceumm --rom /path/to/game.nes

Copy the contents of dist/ROMBundler-PS2-<core>-mips/ to a writable device and
launch ROMBUNDLER.ELF. Keep config.ini and the ROM alongside it. The app writes
save.srm and rombundler.log to the same directory. Start + Select exits.
