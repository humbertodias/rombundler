#include <SDL3/SDL.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "config.h"
#include "ini.h"
#include "options.h"
#include "platform.h"

static bool closing;
static const char *bundle;
static char *save_directory;

int platform_boot(struct config *cfg)
{
	if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_GAMEPAD))
		return 0;

	bundle = SDL_GetBasePath();
	save_directory = SDL_GetPrefPath("ROMBundler", "ROMBundler");
	if (!bundle || !save_directory || chdir(save_directory) != 0)
		return 0;

	FILE *file = platform_fopen("config.ini", "r");
	if (!file)
		return 0;
	int result = ini_parse_file(file, cfg_handler, cfg);
	fclose(file);
	ini_parse("options.ini", opt_handler, NULL);
	return result >= 0;
}

void platform_debug(const char *message)
{
	if (message)
		SDL_Log("%s", message);
}

void platform_fatal(const char *message)
{
	SDL_LogError(SDL_LOG_CATEGORY_APPLICATION, "%s", message);
	SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "ROM Bundler", message, NULL);
	exit(EXIT_FAILURE);
}

FILE *platform_fopen(const char *path, const char *mode)
{
	if (!path || !*path)
		return NULL;
	FILE *file = fopen(path, mode);
	if (file || !bundle || path[0] == '/' || (strcmp(mode, "rb") && strcmp(mode, "r")))
		return file;

	char *resource = NULL;
	if (SDL_asprintf(&resource, "%s%s", bundle, path) < 0)
		return NULL;
	file = fopen(resource, mode);
	SDL_free(resource);
	return file;
}

const char *platform_core_directory(void) { return save_directory; }
const char *platform_srm_path(void) { return "save.srm"; }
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
	SDL_free(save_directory);
	SDL_Quit();
}
