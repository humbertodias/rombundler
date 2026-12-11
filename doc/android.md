# Android

    make build PORT=android
    make build PORT=android CORE_LIB=/path/to/arm64_android_libretro.a ROM=/path/to/game.rom

Install ROMBundler.apk from dist/ROMBundler-Android-<core>-arm64/ on an ARM64
device. The port uses Android 9 or newer, and accepts an SDL-compatible gamepad.
The bundled configuration, ROM and save files live in the app's private storage.
