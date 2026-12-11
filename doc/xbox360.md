# Xbox 360

    make build PORT=xbox360
    make build PORT=xbox360 CORE_LIB=/path/to/xenon_libretro.a ROM=/path/to/game.rom

Copy xenon.elf and the rombundler folder from dist to a FAT32 device. Launch
the ELF with XeLL. Start + Back on the first controller exits.
