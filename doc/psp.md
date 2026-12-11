# PlayStation Portable

Run:

    bash build.sh psp
    bash build.sh psp --fetch-core fceumm --rom /path/to/game.nes
    bash build.sh psp --core /path/to/psp_libretro.a --rom /path/to/game.rom

The Docker build writes an EBOOT.PBP and configuration to
dist/ROMBundler-PSP-<core>-mips/. Copy the contents to PSP/GAME/ROMBundler
on the memory stick. The directory holds the ROM, save.srm and
rombundler.log. Start + Select exits the game.
