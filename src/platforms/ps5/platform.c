#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

#include "config.h"
#include "ini.h"
#include "options.h"
#include "platform.h"
#include "sce.h"

#define DATA_DIR "/download0"
#define APP_DATA_DIR "/app0/data"

static bool closing;

int platform_boot(struct config *cfg)
{
	if (ini_parse(DATA_DIR "/rombundler.ini", cfg_handler, cfg) < 0 &&
		ini_parse(APP_DATA_DIR "/config.ini", cfg_handler, cfg) < 0)
		return 0;
	if (ini_parse(DATA_DIR "/options.ini", opt_handler, NULL) < 0)
		ini_parse(APP_DATA_DIR "/options.ini", opt_handler, NULL);

	sceUserServiceInitialize(NULL);
	sceSystemServiceHideSplashScreen();
	return 1;
}

void platform_debug(const char *msg)
{
	sceKernelDebugOutText(0, msg);
	sceKernelDebugOutText(0, "\n");
}

void platform_fatal(const char *msg)
{
	platform_debug(msg);
	FILE *file = fopen(DATA_DIR "/rombundler-error.log", "w");
	if (file) {
		fputs(msg, file);
		fputc('\n', file);
		fclose(file);
	}
	exit(EXIT_FAILURE);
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
	struct stat info;
	if (stat("/app0/system", &info) == 0 && S_ISDIR(info.st_mode))
		return "/app0/system";
	return platform_core_directory();
}

void platform_prepare_core(const char *path)
{
	(void)path;
}

void platform_enter_loop(void (*frame)(void), void (*cleanup)(void))
{
	while (!closing)
		frame();
	if (cleanup)
		cleanup();
}

void platform_set_should_close(bool close)
{
	closing = close;
}

int __wrap_stat(const char *path, struct stat *info);
_Noreturn void __wrap_exit(int status);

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

_Noreturn void __wrap_exit(int status)
{
	(void)status;
	fflush(NULL);
	sceSystemServiceLoadExec("exit", NULL);
	for (;;)
		sceKernelUsleep(1000000);
}

_Noreturn void __wrap__exit(int status) __attribute__((alias("__wrap_exit")));
_Noreturn void __wrap__Exit(int status) __attribute__((alias("__wrap_exit")));

FILE *__stdinp;
FILE *__stdoutp;
FILE *__stderrp;

__attribute__((constructor))
static void initialize_streams(void)
{
	__stdinp = fopen("/dev/null", "r");
	__stdoutp = fopen("/dev/null", "w");
	__stderrp = fopen("/dev/null", "w");
}
