# iOS

    bash build.sh ios
    bash build.sh ios simulator
    bash build.sh ios --core /path/to/apple_libretro.a --rom /path/to/game.rom

The Docker build stages ROMBundler.app in dist/ROMBundler-iOS-<core>-arm64/
or the corresponding simulator folder. Device bundles require signing before
installation. Save data lives in the app's writable data directory.
