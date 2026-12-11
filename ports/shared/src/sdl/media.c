#ifdef ROMBUNDLER_SDL2
#include <SDL2/SDL.h>
#include "sdl2_compat.h"
#else
#include <SDL3/SDL.h>
typedef SDL_PixelFormat SDL_PixelFormatEnum;
#define SDL_GAMEPAD_EVENT_ID(event) ((event).gdevice.which)

#endif
#include <math.h>

#include "audio.h"
#include "config.h"
#include "input.h"
#include "platform.h"
#include "utils.h"
#include "video.h"

extern config g_cfg;
static SDL_Window *window;
static SDL_Renderer *renderer;
static SDL_Texture *texture;
static unsigned texture_width, texture_height;
static SDL_PixelFormatEnum texture_format;
#ifdef ROMBUNDLER_SDL2
static SDL_AudioDeviceID audio;
#else
static SDL_AudioStream *audio;
#endif
static SDL_Gamepad *pads[4];
static SDL_PixelFormatEnum pixel_format = SDL_PIXELFORMAT_XRGB1555;
static unsigned rotation;
static float aspect;

void video_configure(const struct retro_game_geometry *geometry)
{
	video_set_geometry(geometry);
#ifdef ROMBUNDLER_SDL2
	window = SDL_CreateWindow(g_cfg.title, SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED,
		640, 448, SDL_WINDOW_FULLSCREEN);
#else
	window = SDL_CreateWindow(g_cfg.title, 480, 272, SDL_WINDOW_FULLSCREEN);
#endif
	if (!window)
		die("Could not create the SDL window: %s", SDL_GetError());
#ifdef ROMBUNDLER_SDL2
	renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_PRESENTVSYNC);
#else
	renderer = SDL_CreateRenderer(window, NULL);
#endif
	if (!renderer)
		die("Could not create the SDL renderer: %s", SDL_GetError());
}

void video_set_geometry(const struct retro_game_geometry *geometry)
{
	aspect = g_cfg.aspect_ratio > 0 ? g_cfg.aspect_ratio : geometry->aspect_ratio;
	if (!(aspect > 0) && geometry->base_height)
		aspect = (float)geometry->base_width / geometry->base_height;
}

void video_set_rotation(unsigned value)
{
	rotation = value % 4;
}

bool video_set_pixel_format(unsigned format)
{
	switch (format) {
	case RETRO_PIXEL_FORMAT_0RGB1555: pixel_format = SDL_PIXELFORMAT_XRGB1555; return true;
	case RETRO_PIXEL_FORMAT_RGB565: pixel_format = SDL_PIXELFORMAT_RGB565; return true;
	case RETRO_PIXEL_FORMAT_XRGB8888: pixel_format = SDL_PIXELFORMAT_XRGB8888; return true;
	default: return false;
	}
}

static bool update_texture(SDL_Texture *target, const void *data, size_t pitch)
{
#ifdef ROMBUNDLER_SDL2
	return SDL_UpdateTexture(target, NULL, data, pitch) == 0;
#else
	return SDL_UpdateTexture(target, NULL, data, pitch);
#endif
}

void video_refresh(const void *data, unsigned width, unsigned height, size_t pitch)
{
	if (!renderer || !data || data == RETRO_HW_FRAME_BUFFER_VALID || !width || !height)
		return;

	if (texture && (texture_format != pixel_format ||
		texture_width != width || texture_height != height)) {
		SDL_DestroyTexture(texture);
		texture = NULL;
	}
	if (!texture) {
		texture = SDL_CreateTexture(renderer, pixel_format, SDL_TEXTUREACCESS_STREAMING, width, height);
		if (!texture)
			die("Could not create the SDL texture: %s", SDL_GetError());
		SDL_SetTextureScaleMode(texture, SDL_SCALEMODE_NEAREST);
		texture_width = width;
		texture_height = height;
		texture_format = pixel_format;
	}
	if (!update_texture(texture, data, pitch))
		die("Could not update the SDL texture: %s", SDL_GetError());
}

void video_render(void)
{
	if (!renderer || !texture)
		return;

	int output_width, output_height;
#ifdef ROMBUNDLER_SDL2
	if (SDL_GetRendererOutputSize(renderer, &output_width, &output_height) != 0)
#else
	if (!SDL_GetCurrentRenderOutputSize(renderer, &output_width, &output_height))
#endif
		return;
	float ratio = aspect > 0 && isfinite(aspect) ? aspect : (float)texture_width / texture_height;
	float max_width = rotation & 1 ? output_height : output_width;
	float max_height = rotation & 1 ? output_width : output_height;
	float draw_width = SDL_min(max_width, max_height * ratio);
	float draw_height = draw_width / ratio;
	SDL_FRect dest = {(output_width - draw_width) / 2, (output_height - draw_height) / 2,
		draw_width, draw_height};

	SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255);
	SDL_RenderClear(renderer);
#ifdef ROMBUNDLER_SDL2
	SDL_RenderCopyExF(renderer, texture, NULL, &dest, -90.0 * rotation, NULL, SDL_FLIP_NONE);
#else
	SDL_RenderTextureRotated(renderer, texture, NULL, &dest, -90.0 * rotation, NULL, SDL_FLIP_NONE);
#endif
}

void platform_swap_buffers(void)
{
	if (renderer)
		SDL_RenderPresent(renderer);
}

static void playstation_renderer_interval(SDL_Renderer *target, int interval)
{
#ifdef ROMBUNDLER_SDL2
	SDL_RenderSetVSync(target, interval);
#else
	SDL_SetRenderVSync(target, interval);
#endif
}

void platform_set_swap_interval(int interval)
{
	if (renderer)
		playstation_renderer_interval(renderer, interval);
}

void video_should_close(int close)
{
	platform_set_should_close(close != 0);
}

void video_deinit(void)
{
	SDL_DestroyTexture(texture);
	SDL_DestroyRenderer(renderer);
	SDL_DestroyWindow(window);
}

void rb_audio_init(int frequency)
{
	if (frequency <= 0)
		return;
#ifdef ROMBUNDLER_SDL2
	SDL_AudioSpec spec = {.format = AUDIO_S16SYS, .channels = 2, .freq = frequency, .samples = 1024};
	audio = SDL_OpenAudioDevice(NULL, 0, &spec, NULL, 0);
	if (audio)
		SDL_PauseAudioDevice(audio, 0);
	else
		platform_debug(SDL_GetError());
#else
	SDL_AudioSpec spec = {.format = SDL_AUDIO_S16, .channels = 2, .freq = frequency};
	audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
	if (!audio) {
		platform_debug(SDL_GetError());
		return;
	}
	SDL_ResumeAudioStreamDevice(audio);
#endif
}

void rb_audio_sample(int16_t left, int16_t right)
{
	const int16_t samples[] = {left, right};
	rb_audio_sample_batch(samples, 1);
}

size_t rb_audio_sample_batch(const int16_t *samples, size_t frames)
{
	/* Keep at most roughly one tenth of a second queued under load. */
#ifdef ROMBUNDLER_SDL2
	if (audio && SDL_GetQueuedAudioSize(audio) < 19200)
		SDL_QueueAudio(audio, samples, frames * 2 * sizeof(*samples));
#else
	if (audio && SDL_GetAudioStreamQueued(audio) < 19200)
		SDL_PutAudioStreamData(audio, samples, frames * 2 * sizeof(*samples));
#endif
	return frames;
}

void rb_audio_deinit(void)
{
#ifdef ROMBUNDLER_SDL2
	if (audio)
		SDL_CloseAudioDevice(audio);
#else
	SDL_DestroyAudioStream(audio);
#endif
}

static const SDL_GamepadButton buttons[] = {
	[RETRO_DEVICE_ID_JOYPAD_B] = SDL_GAMEPAD_BUTTON_SOUTH,
	[RETRO_DEVICE_ID_JOYPAD_Y] = SDL_GAMEPAD_BUTTON_WEST,
	[RETRO_DEVICE_ID_JOYPAD_SELECT] = SDL_GAMEPAD_BUTTON_BACK,
	[RETRO_DEVICE_ID_JOYPAD_START] = SDL_GAMEPAD_BUTTON_START,
	[RETRO_DEVICE_ID_JOYPAD_UP] = SDL_GAMEPAD_BUTTON_DPAD_UP,
	[RETRO_DEVICE_ID_JOYPAD_DOWN] = SDL_GAMEPAD_BUTTON_DPAD_DOWN,
	[RETRO_DEVICE_ID_JOYPAD_LEFT] = SDL_GAMEPAD_BUTTON_DPAD_LEFT,
	[RETRO_DEVICE_ID_JOYPAD_RIGHT] = SDL_GAMEPAD_BUTTON_DPAD_RIGHT,
	[RETRO_DEVICE_ID_JOYPAD_A] = SDL_GAMEPAD_BUTTON_EAST,
	[RETRO_DEVICE_ID_JOYPAD_X] = SDL_GAMEPAD_BUTTON_NORTH,
	[RETRO_DEVICE_ID_JOYPAD_L] = SDL_GAMEPAD_BUTTON_LEFT_SHOULDER,
	[RETRO_DEVICE_ID_JOYPAD_R] = SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER,
	[RETRO_DEVICE_ID_JOYPAD_L2] = SDL_GAMEPAD_BUTTON_INVALID,
	[RETRO_DEVICE_ID_JOYPAD_R2] = SDL_GAMEPAD_BUTTON_INVALID,
	[RETRO_DEVICE_ID_JOYPAD_L3] = SDL_GAMEPAD_BUTTON_LEFT_STICK,
	[RETRO_DEVICE_ID_JOYPAD_R3] = SDL_GAMEPAD_BUTTON_RIGHT_STICK,
};

void input_poll(void)
{
	SDL_Event event;
	while (SDL_PollEvent(&event)) {
		switch (event.type) {
#ifdef ROMBUNDLER_PANDORA
		case SDL_EVENT_KEY_DOWN:
			if (event.key.scancode == SDL_SCANCODE_ESCAPE)
				platform_set_should_close(true);
			break;
#endif
		case SDL_EVENT_QUIT:
			platform_set_should_close(true);
			break;
		case SDL_EVENT_GAMEPAD_ADDED:
			for (unsigned i = 0; i < SDL_arraysize(pads); i++) {
				if (!pads[i]) {
					pads[i] = SDL_OpenGamepad(SDL_GAMEPAD_EVENT_ID(event));
					break;
				}
			}
			break;
		case SDL_EVENT_GAMEPAD_REMOVED:
			for (unsigned i = 0; i < SDL_arraysize(pads); i++) {
				if (pads[i] && SDL_GetGamepadID(pads[i]) == SDL_GAMEPAD_EVENT_ID(event)) {
					SDL_CloseGamepad(pads[i]);
					pads[i] = NULL;
				}
			}
			break;
		}
	}
	if (pads[0] && SDL_GetGamepadButton(pads[0], SDL_GAMEPAD_BUTTON_START) &&
		SDL_GetGamepadButton(pads[0], SDL_GAMEPAD_BUTTON_BACK))
		platform_set_should_close(true);
}

void input_set_keyboard_callback(retro_keyboard_event_t callback)
{
	(void)callback;
}

int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id)
{
#ifdef ROMBUNDLER_PANDORA
	if (port == 0 && device == RETRO_DEVICE_JOYPAD && id <= RETRO_DEVICE_ID_JOYPAD_R) {
		static const SDL_Scancode keys[] = {
			[RETRO_DEVICE_ID_JOYPAD_B] = SDL_SCANCODE_END,
			[RETRO_DEVICE_ID_JOYPAD_Y] = SDL_SCANCODE_HOME,
			[RETRO_DEVICE_ID_JOYPAD_SELECT] = SDL_SCANCODE_RCTRL,
			[RETRO_DEVICE_ID_JOYPAD_START] = SDL_SCANCODE_RETURN,
			[RETRO_DEVICE_ID_JOYPAD_UP] = SDL_SCANCODE_UP,
			[RETRO_DEVICE_ID_JOYPAD_DOWN] = SDL_SCANCODE_DOWN,
			[RETRO_DEVICE_ID_JOYPAD_LEFT] = SDL_SCANCODE_LEFT,
			[RETRO_DEVICE_ID_JOYPAD_RIGHT] = SDL_SCANCODE_RIGHT,
			[RETRO_DEVICE_ID_JOYPAD_A] = SDL_SCANCODE_PAGEDOWN,
			[RETRO_DEVICE_ID_JOYPAD_X] = SDL_SCANCODE_PAGEUP,
			[RETRO_DEVICE_ID_JOYPAD_L] = SDL_SCANCODE_RSHIFT,
			[RETRO_DEVICE_ID_JOYPAD_R] = SDL_SCANCODE_RALT,
		};
		if (SDL_GetKeyboardState(NULL)[keys[id]])
			return 1;
	}
#endif
	if (port >= SDL_arraysize(pads) || !pads[port])
		return 0;

	SDL_Gamepad *pad = pads[port];
	if (device == RETRO_DEVICE_ANALOG && id <= RETRO_DEVICE_ID_ANALOG_Y) {
		if (index == RETRO_DEVICE_INDEX_ANALOG_LEFT)
			return SDL_GetGamepadAxis(pad, id ? SDL_GAMEPAD_AXIS_LEFTY : SDL_GAMEPAD_AXIS_LEFTX);
		if (index == RETRO_DEVICE_INDEX_ANALOG_RIGHT)
			return SDL_GetGamepadAxis(pad, id ? SDL_GAMEPAD_AXIS_RIGHTY : SDL_GAMEPAD_AXIS_RIGHTX);
	}
	if (device != RETRO_DEVICE_JOYPAD || id >= SDL_arraysize(buttons))
		return 0;
	if (id == RETRO_DEVICE_ID_JOYPAD_L2 || id == RETRO_DEVICE_ID_JOYPAD_R2)
		return SDL_GetGamepadAxis(pad, id == RETRO_DEVICE_ID_JOYPAD_L2 ?
			SDL_GAMEPAD_AXIS_LEFT_TRIGGER : SDL_GAMEPAD_AXIS_RIGHT_TRIGGER) > 16384;
	if (SDL_GetGamepadButton(pad, buttons[id]))
		return 1;
	if (!g_cfg.map_analog_to_dpad)
		return 0;
	switch (id) {
	case RETRO_DEVICE_ID_JOYPAD_LEFT: return SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTX) < -16384;
	case RETRO_DEVICE_ID_JOYPAD_RIGHT: return SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTX) > 16384;
	case RETRO_DEVICE_ID_JOYPAD_UP: return SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTY) < -16384;
	case RETRO_DEVICE_ID_JOYPAD_DOWN: return SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTY) > 16384;
	default: return 0;
	}
}
