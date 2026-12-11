#include <SDL3/SDL.h>
#include <stdlib.h>
#include <unistd.h>

#include "config.h"
#include "ini.h"
#include "options.h"
#include "platform.h"

static bool closing;

static bool unpack_asset(const char *name)
{
	size_t size;
	void *contents = SDL_LoadFile(name, &size);
	if (!contents)
		return false;
	FILE *file = fopen(name, "wb");
	bool success = false;
	if (file) {
		success = fwrite(contents, 1, size, file) == size;
		if (fclose(file) != 0)
			success = false;
	}
	SDL_free(contents);
	return success;
}

int platform_boot(struct config *cfg)
{
	if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_GAMEPAD))
		return 0;
	const char *path = SDL_GetAndroidInternalStoragePath();
	if (!path || chdir(path))
		return 0;
	/* The asset reader falls back to the APK when the relative file is absent. */
	if (access("config.ini", F_OK) && !unpack_asset("config.ini"))
		return 0;
	if (ini_parse("config.ini", cfg_handler, cfg) < 0)
		return 0;
	if (cfg->rom && *cfg->rom && access(cfg->rom, F_OK) && !unpack_asset(cfg->rom))
		return 0;
	ini_parse("options.ini", opt_handler, NULL);
	return 1;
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
	return path && path[0] ? fopen(path, mode) : NULL;
}

const char *platform_core_directory(void) { return "."; }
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

void platform_deinit(void) { SDL_Quit(); }
