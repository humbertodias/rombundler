# PlayStation Portable

Run:

    make build PORT=psp
    make build PORT=psp CORE=fceumm ROM=/path/to/game.nes
    make build PORT=psp CORE_LIB=/path/to/psp_libretro.a ROM=/path/to/game.rom

The Docker build writes an EBOOT.PBP and configuration to
dist/ROMBundler-PSP-<core>-mips/. Copy the contents to PSP/GAME/ROMBundler
on the memory stick. The directory holds the ROM, save.srm and
rombundler.log. Start + Select exits the game.
