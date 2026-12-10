#include <fcntl.h>
#include <orbis/SystemService.h>
#include <orbis/UserService.h>
#include <orbis/libkernel.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

#include "audio.h"
#include "config.h"
#include "ini.h"
#include "options.h"
#include "platform.h"

#define DATA_DIR "/data/rombundler"
#define APP_DATA_DIR "/app0/data"

static int log_fd = -1;
static bool closing;

void platform_debug(const char *message)
{
	if (!message || !*message)
		return;
	char line[4096];
	int length = snprintf(line, sizeof(line), "%.4094s\n", message);
	if (length <= 0)
		return;
	if (log_fd >= 0)
		write(log_fd, line, (size_t)length);
	sceKernelDebugOutText(0, line);
}

static void log_signal(int signum)
{
	static const char message[] = "Fatal signal during PS4 execution\n";
	if (log_fd >= 0)
		write(log_fd, message, sizeof(message) - 1);
	_exit(128 + signum);
}

__attribute__((constructor))
static void initialize_diagnostics(void)
{
	mkdir("/data", 0777);
	mkdir(DATA_DIR, 0777);
	const int flags = O_WRONLY | O_CREAT | O_TRUNC | O_APPEND;
	log_fd = open(DATA_DIR "/rombundler.log", flags, 0666);
	if (log_fd < 0)
		log_fd = open("/download0/rombundler.log", flags, 0666);
	platform_debug("ROMBundler PS4 startup");
}

void platform_fatal(const char *message)
{
	platform_debug(message);
	exit(EXIT_FAILURE);
}

int platform_boot(struct config *cfg)
{
	signal(SIGABRT, log_signal);
	signal(SIGBUS, log_signal);
	signal(SIGFPE, log_signal);
	signal(SIGILL, log_signal);
	signal(SIGSEGV, log_signal);

	if (ini_parse(DATA_DIR "/rombundler.ini", cfg_handler, cfg) < 0 &&
		ini_parse(APP_DATA_DIR "/config.ini", cfg_handler, cfg) < 0)
		return 0;
	if (ini_parse(DATA_DIR "/options.ini", opt_handler, NULL) < 0)
		ini_parse(APP_DATA_DIR "/options.ini", opt_handler, NULL);

	OrbisUserServiceInitializeParams params = {.priority = ORBIS_KERNEL_PRIO_FIFO_LOWEST};
	sceUserServiceInitialize(&params);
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

const char *ps4_system_directory(void)
{
#ifdef ROMBUNDLER_PS4_BUNDLED_SYSTEM
	return "/app0/system";
#else
	return DATA_DIR;
#endif
}

void platform_prepare_core(const char *path)
{
	(void)path;
	platform_debug("Initializing the libretro core");
}

void platform_enter_loop(void (*frame)(void), void (*cleanup)(void))
{
	platform_debug("Starting the frame loop");
	uint64_t start = sceKernelGetProcessTime();
	unsigned frames = 0;
	while (!closing) {
		frame();
		if (++frames == 300) {
			uint64_t now = sceKernelGetProcessTime();
			if (now > start) {
				unsigned underruns, dropped;
				char line[112];
				playstation_audio_stats(&underruns, &dropped);
				snprintf(line, sizeof(line), "PS4: %.1f fps, %u audio underruns, %u dropped samples",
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
