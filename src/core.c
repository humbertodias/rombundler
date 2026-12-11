#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <stdbool.h>
#include <errno.h>
#include <string.h>
#include <stdint.h>
#ifdef ROMBUNDLER_XBOX
#include <windows.h>
#else
#include <sys/time.h>
#endif

#include "libretro.h"
#include "utils.h"
#include "video.h"
#include "audio.h"
#include "input.h"
#include "options.h"
#include "config.h"
#include "platform.h"
#include "core_load.h"

static struct {
	void *handle;
	bool initialized;
	struct retro_system_info info;

	void (*retro_init)(void);
	void (*retro_deinit)(void);
	unsigned (*retro_api_version)(void);
	void (*retro_get_system_info)(struct retro_system_info *info);
	void (*retro_get_system_av_info)(struct retro_system_av_info *info);
	void (*retro_set_controller_port_device)(unsigned port, unsigned device);
	void (*retro_reset)(void);
	void (*retro_run)(void);
	bool (*retro_load_game)(const struct retro_game_info *game);
	void (*retro_unload_game)(void);
	void* (*retro_get_memory_data)(unsigned);
	size_t (*retro_get_memory_size)(unsigned);
} core;

static struct retro_frame_time_callback runloop_frame_time;
static retro_usec_t runloop_frame_time_last = 0;
static bool support_no_game;
static char core_last_log[1024];
extern config g_cfg;

static void RETRO_CALLCONV core_log(enum retro_log_level level, const char *fmt, ...)
{
	/* Keep debug messages out of the platform sinks by default. */
	if (level == RETRO_LOG_DEBUG)
		return;

	static const char *const levels[] = {
		[RETRO_LOG_INFO] = "INFO",
		[RETRO_LOG_WARN] = "WARN",
		[RETRO_LOG_ERROR] = "ERROR",
	};
	unsigned index = (unsigned)level;
	const char *severity = index < sizeof(levels) / sizeof(*levels) ? levels[index] : "UNKNOWN";
	const char *name = core.info.library_name;
	if (!name || !*name)
		name = "Libretro";

	char message[4096];
	va_list va;

	va_start(va, fmt);
	int written = vsnprintf(message, sizeof(message), fmt, va);
	va_end(va);

	if (written <= 0)
		return;

	size_t length = strlen(message);
	while (length && (message[length - 1] == '\n' || message[length - 1] == '\r'))
		message[--length] = '\0';

	if (message[0])
		snprintf(core_last_log, sizeof(core_last_log), "%s", message);

	for (const char *start = message; *start;) {
		size_t length = strcspn(start, "\n");
		size_t text_length = length;
		if (text_length && start[text_length - 1] == '\r')
			--text_length;

		char line[4096];
		snprintf(line, sizeof(line), "[%s] [%.127s] %.*s",
			severity, name, (int)text_length, start);
		platform_debug(line);
		start += length;
		if (*start)
			++start;
	}
}

static retro_time_t get_time_usec()
{
#ifdef ROMBUNDLER_XBOX
	LARGE_INTEGER counter, frequency;
	QueryPerformanceCounter(&counter);
	QueryPerformanceFrequency(&frequency);
	return counter.QuadPart / frequency.QuadPart * 1000000
		+ counter.QuadPart % frequency.QuadPart * 1000000 / frequency.QuadPart;
#else
	struct timeval tv;
	gettimeofday(&tv,NULL);
	return tv.tv_sec*(int64_t)1000000+tv.tv_usec;
#endif
}

static bool core_environment(unsigned cmd, void *data)
{
	static unsigned env_traced;

	if (env_traced < 40) {
		char line[48];

		env_traced++;
		snprintf(line, sizeof(line), "env %u", cmd);
		platform_debug(line);
	}

	switch (cmd) {
		case RETRO_ENVIRONMENT_SET_ROTATION: {
			video_set_rotation(*(const unsigned *)data);
		}
		break;
		case RETRO_ENVIRONMENT_GET_LOG_INTERFACE: {
			struct retro_log_callback *cb = (struct retro_log_callback *)data;
			cb->log = core_log;
		}
		break;
		case RETRO_ENVIRONMENT_GET_CAN_DUPE: {
			*(bool*)data = true;
		}
		break;
		case RETRO_ENVIRONMENT_GET_LANGUAGE: {
			*(unsigned*)data = RETRO_LANGUAGE_ENGLISH;
		}
		break;
		case RETRO_ENVIRONMENT_GET_USERNAME: {
			*(const char**)data = NULL;
		}
		break;
		case RETRO_ENVIRONMENT_GET_FASTFORWARDING: {
			*(bool*)data = false;
		}
		break;
		case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE: {
			*(bool*)data = false;
		}
		break;
		case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME: {
			support_no_game = data && *(const bool *)data;
		}
		break;
		case RETRO_ENVIRONMENT_SHUTDOWN: {
			video_should_close(1);
		}
		break;
		case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE: {
			*(int*)data = 1 << 0 | 1 << 1;
		}
		break;
		case RETRO_ENVIRONMENT_SET_FRAME_TIME_CALLBACK: {
			const struct retro_frame_time_callback *cb =
				(const struct retro_frame_time_callback*)data;
			runloop_frame_time = *cb;
		}
		break;
		case RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK: {
			const struct retro_keyboard_callback *cb =
				(const struct retro_keyboard_callback*)data;
			input_set_keyboard_callback(cb->callback);
		}
		break;
		case RETRO_ENVIRONMENT_GET_PERF_INTERFACE: {
			struct retro_perf_callback *perf_cb = (struct retro_perf_callback*)data;
			perf_cb->get_time_usec = get_time_usec;
		}
		break;
		case RETRO_ENVIRONMENT_SET_GEOMETRY: {
			const struct retro_game_geometry *geom = (const struct retro_game_geometry*)data;
			video_set_geometry(geom);
		}
		break;
		case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION: {
			*(unsigned *)data = 0;
		}
		break;
		case RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER: {
#ifdef ROMBUNDLER_SOFTWARE_VIDEO
			*(unsigned *)data = RETRO_HW_CONTEXT_NONE;
#else
			// printf("RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER: RETRO_HW_CONTEXT_OPENGL\n");
			*(unsigned *)data = RETRO_HW_CONTEXT_OPENGL;
#endif
		}
		break;
		case RETRO_ENVIRONMENT_SET_HW_RENDER: {
#ifdef ROMBUNDLER_SOFTWARE_VIDEO
			return false;
#else
			struct retro_hw_render_callback *hw = (struct retro_hw_render_callback*)data;
			hw->get_current_framebuffer = video_get_current_framebuffer;
			hw->get_proc_address = (retro_hw_get_proc_address_t)platform_get_proc_address;
			video_set_hw(*hw);
			// printf("RETRO_ENVIRONMENT_SET_HW_RENDER: %d\n", hw->context_type);
#endif
		}
		break;
		case RETRO_ENVIRONMENT_SET_VARIABLES: {
			return true;
		}
		case RETRO_ENVIRONMENT_GET_VARIABLE: {
			struct retro_variable *var = (struct retro_variable*) data;
			return get_option(var->key, &var->value);
		}
		break;
		case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
			const enum retro_pixel_format *fmt = (enum retro_pixel_format *)data;
			return video_set_pixel_format(*fmt);
		}
		break;
		case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
#ifdef ROMBUNDLER_PS5
			*(const char **)data = ps5_system_directory();
		break;
#elif defined(ROMBUNDLER_PS4)
			*(const char **)data = ps4_system_directory();
		break;
#endif
		case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
		case RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY:
			*(const char **)data = platform_core_directory();
		break;

		default:
			return false;
	}

	return true;
}

void input_poll_dummy(void) {}

void core_load(const char *sofile)
{
	void (*set_environment)(retro_environment_t) = NULL;
	void (*set_video_refresh)(retro_video_refresh_t) = NULL;
	void (*set_input_poll)(retro_input_poll_t) = NULL;
	void (*set_input_state)(retro_input_state_t) = NULL;
	void (*set_audio_sample)(retro_audio_sample_t) = NULL;
	void (*set_audio_sample_batch)(retro_audio_sample_batch_t) = NULL;

	memset(&core, 0, sizeof(core));
	support_no_game = false;
	platform_prepare_core(sofile);
	core.handle = load_lib(sofile);

	if (!core.handle)
		die("Failed to load core");

	load_retro_sym(retro_init);
	load_retro_sym(retro_deinit);
	load_retro_sym(retro_api_version);
	load_retro_sym(retro_get_system_info);
	load_retro_sym(retro_get_system_av_info);
	load_retro_sym(retro_set_controller_port_device);
	load_retro_sym(retro_reset);
	load_retro_sym(retro_run);
	load_retro_sym(retro_load_game);
	load_retro_sym(retro_unload_game);
	load_retro_sym(retro_get_memory_data);
	load_retro_sym(retro_get_memory_size);

	load_sym(set_environment, retro_set_environment);
	load_sym(set_video_refresh, retro_set_video_refresh);
	load_sym(set_input_poll, retro_set_input_poll);
	load_sym(set_input_state, retro_set_input_state);
	load_sym(set_audio_sample, retro_set_audio_sample);
	load_sym(set_audio_sample_batch, retro_set_audio_sample_batch);

	core.retro_get_system_info(&core.info);
	set_environment(core_environment);
	core.retro_init();
	set_video_refresh(video_refresh);
	set_input_poll(input_poll_dummy);
	set_input_state(input_state);
	set_audio_sample(rb_audio_sample);
	set_audio_sample_batch(rb_audio_sample_batch);

	core.initialized = true;
}

static void core_started(void)
{
	struct retro_system_av_info av = {0};

	/* Open the window before another sdmc commit. Logging after the game
	 * is loaded can block on the filesystem and leave the panel black. */
	core.retro_get_system_av_info(&av);
	video_configure(&av.geometry);
	platform_debug("presented");
	rb_audio_init(av.timing.sample_rate);
	if (g_cfg.port0) core.retro_set_controller_port_device(0, g_cfg.port0);
	if (g_cfg.port1) core.retro_set_controller_port_device(1, g_cfg.port1);
	if (g_cfg.port2) core.retro_set_controller_port_device(2, g_cfg.port2);
	if (g_cfg.port3) core.retro_set_controller_port_device(3, g_cfg.port3);
}

void core_load_game(const char *filename)
{
	struct retro_game_info info = { filename, 0 };
	FILE *file;

	core_last_log[0] = '\0';
	if (!filename || !filename[0]) {
#ifdef ROMBUNDLER_PS5
		platform_debug("retro_load_game (no content file)");
#endif
		if (!core.retro_load_game(NULL)) {
			if (core_last_log[0])
				die("The core failed to initialize.\n%s", core_last_log);
			die(support_no_game
				? "The core failed to initialize."
				: "This core needs a ROM.");
		}
		core_started();
		return;
	}

	file = platform_fopen(filename, "rb");
	if (!file)
		die("The core could not open the ROM '%s'.", filename);

	fseek(file, 0, SEEK_END);
	info.size = ftell(file);
	rewind(file);

	if (!core.info.need_fullpath) {
		info.data = malloc(info.size);

		if (!info.data || !fread((void*)info.data, info.size, 1, file))
			die("The core could not read the file.");
	}

	platform_debug("retro_load_game");
	if (!core.retro_load_game(&info)) {
		if (core_last_log[0])
			die("The core failed to load the content.\n%s", core_last_log);
		die("The core failed to load the content.");
	}

	core_started();
}

void core_run()
{
	if (runloop_frame_time.callback) {
		retro_time_t current = get_time_usec();
		retro_time_t delta = current - runloop_frame_time_last;

		if (!runloop_frame_time_last)
			delta = runloop_frame_time.reference;
		runloop_frame_time_last = current;
		runloop_frame_time.callback(delta);
	}

	core.retro_run();
}

size_t core_get_memory_size(unsigned id)
{
	return core.retro_get_memory_size(id);
}

void *core_get_memory_data(unsigned id)
{
	return core.retro_get_memory_data(id);
}

void core_unload()
{
	if (core.initialized)
		core.retro_deinit();

	if (core.handle)
		close_lib(core.handle);
}
