# tvOS

    bash build.sh tvos
    bash build.sh tvos simulator
    bash build.sh tvos --core /path/to/apple_libretro.a --rom /path/to/game.rom

The Docker build stages ROMBundler.app in dist/ROMBundler-tvOS-<core>-arm64/
or the corresponding simulator folder. Device bundles require signing before
installation. Save data lives in the app's writable data directory.
