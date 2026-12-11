#define SDL_MAIN_HANDLED
#include <SDL3/SDL_main.h>
#include <SDL3/SDL.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "config.h"
#include "ini.h"
#include "options.h"
#include "platform.h"

static bool closing;

void dreamcast_set_app_directory(const char *executable)
{
	if (!executable)
		return;
	char *directory = strdup(executable);
	if (!directory)
		return;
	char *last_slash = strrchr(directory, '/');
	char *boundary = last_slash ? last_slash : strchr(directory, ':');
	if (boundary) {
		boundary[1] = '\0';
		chdir(directory);
	}
	free(directory);
}

int platform_boot(struct config *cfg)
{
	chdir("/cd");
	SDL_SetMainReady();
	if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_GAMEPAD)) {
		platform_debug(SDL_GetError());
		return 0;
	}
	ini_parse("options.ini", opt_handler, NULL);
	return ini_parse("config.ini", cfg_handler, cfg) >= 0;
}

void platform_debug(const char *message)
{
	if (message)
		fprintf(stderr, "%s\n", message);
}

void platform_fatal(const char *message)
{
	platform_debug(message);
	platform_deinit();
	exit(EXIT_FAILURE);
}

FILE *platform_fopen(const char *path, const char *mode)
{
	return path && path[0] ? fopen(path, mode) : NULL;
}

const char *platform_core_directory(void) { return "."; }
const char *platform_srm_path(void) { return "/rd/save.srm"; }
void platform_prepare_core(const char *path) { (void)path; }
void platform_poll(void) {}
void platform_set_should_close(bool close) { closing = close; }

void platform_enter_loop(void (*frame)(void), void (*cleanup)(void))
{
	while (!closing)
		frame();
	if (cleanup)
		cleanup();
}

void platform_deinit(void)
{
	SDL_Quit();

}
