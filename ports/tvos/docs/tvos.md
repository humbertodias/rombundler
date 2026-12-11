# tvOS

    make build PORT=tvos
    make build PORT=tvos VARIANT=simulator
    make build PORT=tvos CORE_LIB=/path/to/apple_libretro.a ROM=/path/to/game.rom

The Docker build stages ROMBundler.app in dist/ROMBundler-tvOS-<core>-arm64/
or the corresponding simulator folder. Device bundles require signing before
installation. Save data lives in the app's writable data directory.
