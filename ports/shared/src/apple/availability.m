#import <Foundation/Foundation.h>
#import <TargetConditionals.h>
#include <mach-o/loader.h>
#include <stdint.h>

/* Standalone Apple SDKs lack the compiler-rt helper for Clang's @available checks. */
int32_t __isPlatformVersionAtLeast(uint32_t platform, uint32_t major, uint32_t minor, uint32_t patch)
{
#if TARGET_OS_TV
	if (platform != PLATFORM_TVOS && platform != PLATFORM_TVOSSIMULATOR)
		return 0;
#elif TARGET_OS_OSX
	if (platform != PLATFORM_MACOS)
		return 0;
#else
	if (platform != PLATFORM_IOS && platform != PLATFORM_IOSSIMULATOR)
		return 0;
#endif

	NSOperatingSystemVersion version = { major, minor, patch };
	return [[NSProcessInfo processInfo] isOperatingSystemAtLeastVersion:version];
}
