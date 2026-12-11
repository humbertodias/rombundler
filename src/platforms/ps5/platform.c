#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include "audio.h"
#include "config.h"
#include "ini.h"
#include "options.h"
#include "platform.h"
#include "sce.h"
#include "utils.h"

#define DATA_DIR "/download0"
#define APP_DATA_DIR "/app0/data"

static bool closing;

int platform_boot(struct config *cfg)
{
	if (ini_parse(DATA_DIR "/rombundler.ini", cfg_handler, cfg) >= 0) {
		platform_debug("Config: " DATA_DIR "/rombundler.ini");
	} else {
		platform_debug("Config: " APP_DATA_DIR "/config.ini");
		if (ini_parse(APP_DATA_DIR "/config.ini", cfg_handler, cfg) < 0)
			return 0;
	}
	if (ini_parse(DATA_DIR "/options.ini", opt_handler, NULL) < 0)
		ini_parse(APP_DATA_DIR "/options.ini", opt_handler, NULL);

	sceUserServiceInitialize(NULL);
	sceSystemServiceHideSplashScreen();
	return 1;
}

FILE *platform_fopen(const char *path, const char *mode)
{
	return path && *path ? fopen(path, mode) : NULL;
}

const char *platform_srm_path(void)
{
	return DATA_DIR "/save.srm";
}

const char *platform_core_directory(void)
{
	return DATA_DIR;
}

const char *ps5_system_directory(void)
{
#ifdef ROMBUNDLER_PS5_BUNDLED_SYSTEM
	/* CMake has already verified and installed this directory in the title. */
	return "/app0/system";
#else
	struct stat info;
	if (stat("/app0/system", &info) == 0 && S_ISDIR(info.st_mode))
		return "/app0/system";
	return platform_core_directory();
#endif
}

void platform_prepare_core(const char *path)
{
	(void)path;
#ifdef ROMBUNDLER_PS5_HAMOOPI
	if (!ps5_hamoopi_heap_start())
		die("Could not reserve direct memory for the HAMOOPI core.");
#endif
	platform_debug("Initializing the libretro core");
}

void platform_enter_loop(void (*frame)(void), void (*cleanup)(void))
{
	platform_debug("Starting the frame loop");
	uint64_t start = sceKernelGetProcessTime();
	unsigned frames = 0;
	bool first = true;
	while (!closing) {
		frame();
		if (first) {
			platform_debug("First frame complete");
			first = false;
		}
		if (++frames == 300) {
			uint64_t now = sceKernelGetProcessTime();
			if (now > start) {
				unsigned underruns, dropped;
				char line[112];
				playstation_audio_stats(&underruns, &dropped);
				snprintf(line, sizeof(line), "PS5: %.1f fps, %u audio underruns, %u dropped samples",
					frames * 1000000.0 / (now - start), underruns, dropped);
				platform_debug(line);
			}
			frames = 0;
			start = now;
		}
	}
	if (cleanup)
		cleanup();
}

void platform_set_should_close(bool close)
{
	closing = close;
}

int __wrap_stat(const char *path, struct stat *info);

int __wrap_stat(const char *path, struct stat *info)
{
	int fd = open(path, O_RDONLY);
	if (fd < 0)
		return -1;
	int result = fstat(fd, info);
	int error = errno;
	close(fd);
	if (result < 0)
		errno = error;
	return result;
}
