set (ANDROID_ABI "arm64-v8a" CACHE STRING "Android NDK ABI")
set (ANDROID_PLATFORM "android-28" CACHE STRING "Minimum Android API level")
include ("$ENV{ANDROID_NDK}/build/cmake/android.toolchain.cmake")
