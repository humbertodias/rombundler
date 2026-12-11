# Zeebo

    make build PORT=zeebo
    make build PORT=zeebo CORE_LIB=/path/to/zeebo_libretro.a ROM=/path/to/game.rom

The distribution contains mif/rbnd.mif and mod/rbnd/rbnd.mod. Copy the two
directories into the BREW environment while preserving their layout. Audio
uses the PCM service offered by Zeebx. Start + Back exits.
