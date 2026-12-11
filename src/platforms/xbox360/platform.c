#include <cache.h>
#include <console/console.h>
#include <input/input.h>
#include <libfat/fat.h>
#include <time/time.h>
#include <usb/usbmain.h>
#include <xenon_soc/xenon_power.h>
#include <xenon_sound/sound.h>
#include <xenos/xenos.h>

#include <float.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <unistd.h>

#include "audio.h"
#include "config.h"
#include "ini.h"
#include "input.h"
#include "options.h"
#include "platform.h"
#include "utils.h"
#include "video.h"

extern config g_cfg;
static bool closing, show_console = true;
static uint64_t next_frame;
static FILE *log_file;

static uint64_t now_us(void)
{
	struct timeval time;
	gettimeofday(&time, NULL);
	return 1000000ull * time.tv_sec + time.tv_usec;
}

int platform_boot(struct config *cfg)
{
	xenos_init(VIDEO_MODE_AUTO);
	console_init();
	xenon_make_it_faster(XENON_SPEED_FULL);
	usb_init();
	usb_do_poll();
	fatInitDefault();

	const char *dirs[] = {"uda:/rombundler", "udb:/rombundler", "udc:/rombundler", "sda:/rombundler", "."};
	for (unsigned i = 0; i < sizeof(dirs) / sizeof(*dirs); i++) {
		if (!chdir(dirs[i]) && ini_parse("config.ini", cfg_handler, cfg) >= 0) {
			log_file = fopen("rombundler.log", "w");
			ini_parse("options.ini", opt_handler, NULL);
			return 1;
		}
	}
	return 0;
}

void platform_debug(const char *message)
{
	if (!message)
		return;
	if (show_console)
		fprintf(stderr, "%s\n", message);
	if (log_file) {
		fprintf(log_file, "%s\n", message);
		fflush(log_file);
	}
}

void platform_fatal(const char *message)
{
	platform_debug(message);
	exit(EXIT_FAILURE);
}

FILE *platform_fopen(const char *path, const char *mode)
{
	return path && *path ? fopen(path, mode) : NULL;
}

const char *platform_core_directory(void) { return "."; }
const char *platform_srm_path(void) { return "save.srm"; }
void platform_prepare_core(const char *path) { (void)path; }
void platform_poll(void) { usb_do_poll(); }
void platform_set_should_close(bool close) { closing = close; }
void video_should_close(int close) { platform_set_should_close(close != 0); }

void platform_enter_loop(void (*frame)(void), void (*cleanup)(void))
{
	next_frame = now_us();
	while (!closing)
		frame();
	if (cleanup)
		cleanup();
}

void platform_deinit(void)
{
	if (log_file)
		fclose(log_file);
}

enum { PAD_COUNT = 4 };

static struct controller_data_s pads[PAD_COUNT];
static bool connected[PAD_COUNT];

void input_poll(void)
{
	for (unsigned i = 0; i < PAD_COUNT; i++)
		connected[i] = get_controller_data(&pads[i], i) != 0;
	if (connected[0] && pads[0].start && pads[0].back)
		platform_set_should_close(true);
}

void input_set_keyboard_callback(retro_keyboard_event_t cb) { (void)cb; }

static int16_t invert_axis(int value)
{
	return value == INT16_MIN ? INT16_MAX : -value;
}

int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id)
{
	if (port >= PAD_COUNT || !connected[port])
		return 0;
	const struct controller_data_s *pad = &pads[port];
	if (device == RETRO_DEVICE_ANALOG && id <= RETRO_DEVICE_ID_ANALOG_Y) {
		if (index == RETRO_DEVICE_INDEX_ANALOG_LEFT)
			return id ? invert_axis(pad->s1_y) : pad->s1_x;
		if (index == RETRO_DEVICE_INDEX_ANALOG_RIGHT)
			return id ? invert_axis(pad->s2_y) : pad->s2_x;
	}
	if (device != RETRO_DEVICE_JOYPAD)
		return 0;
	switch (id) {
	case RETRO_DEVICE_ID_JOYPAD_B: return pad->a;
	case RETRO_DEVICE_ID_JOYPAD_A: return pad->b;
	case RETRO_DEVICE_ID_JOYPAD_Y: return pad->x;
	case RETRO_DEVICE_ID_JOYPAD_X: return pad->y;
	case RETRO_DEVICE_ID_JOYPAD_SELECT: return pad->back;
	case RETRO_DEVICE_ID_JOYPAD_START: return pad->start;
	case RETRO_DEVICE_ID_JOYPAD_L: return pad->lb;
	case RETRO_DEVICE_ID_JOYPAD_R: return pad->rb;
	case RETRO_DEVICE_ID_JOYPAD_L2: return pad->lt > 127;
	case RETRO_DEVICE_ID_JOYPAD_R2: return pad->rt > 127;
	case RETRO_DEVICE_ID_JOYPAD_L3: return pad->s1_z;
	case RETRO_DEVICE_ID_JOYPAD_R3: return pad->s2_z;
	case RETRO_DEVICE_ID_JOYPAD_LEFT: return pad->left || (g_cfg.map_analog_to_dpad && pad->s1_x < -16384);
	case RETRO_DEVICE_ID_JOYPAD_RIGHT: return pad->right || (g_cfg.map_analog_to_dpad && pad->s1_x > 16384);
	case RETRO_DEVICE_ID_JOYPAD_UP: return pad->up || (g_cfg.map_analog_to_dpad && pad->s1_y > 16384);
	case RETRO_DEVICE_ID_JOYPAD_DOWN: return pad->down || (g_cfg.map_analog_to_dpad && pad->s1_y < -16384);
	default: return 0;
	}
}

/* libXenon uses tiled scanout. The layout follows the BennuGD64 presenter. */
static uint32_t *framebuffer;
static unsigned width, height, stride, rotation;
static float aspect;
static enum retro_pixel_format format = RETRO_PIXEL_FORMAT_0RGB1555;

void video_configure(const struct retro_game_geometry *geometry)
{
	volatile const uint32_t *mode = (volatile const uint32_t *)0xec806100u;
	framebuffer = (uint32_t *)(uintptr_t)(mode[4] | 0x80000000u);
	width = mode[13];
	height = mode[14];
	stride = (width + 31) & ~31u;
	if (!width || !height || width > 1920 || height > 1080)
		die("Unsupported libXenon framebuffer geometry");
	video_set_geometry(geometry);
}

void video_set_geometry(const struct retro_game_geometry *geometry)
{
	aspect = g_cfg.aspect_ratio > 0 ? g_cfg.aspect_ratio : geometry->aspect_ratio;
	if (!(aspect > 0) && geometry->base_height)
		aspect = (float)geometry->base_width / geometry->base_height;
}

void video_set_rotation(unsigned value) { rotation = value % 4; }

bool video_set_pixel_format(unsigned value)
{
	if (value != RETRO_PIXEL_FORMAT_XRGB8888 && value != RETRO_PIXEL_FORMAT_RGB565 &&
		value != RETRO_PIXEL_FORMAT_0RGB1555)
		return false;
	format = value;
	return true;
}

static unsigned tile_index(unsigned x, unsigned y)
{
	return ((y >> 5) * 32 * stride + ((x >> 5) << 10) + (x & 3) +
		((y & 1) << 2) + (((x & 31) >> 2) << 3) + (((y & 31) >> 1) << 6)) ^ ((y & 8) << 2);
}

static uint32_t scanout_pixel(const uint8_t *data)
{
	if (format == RETRO_PIXEL_FORMAT_XRGB8888) {
		uint32_t pixel;
		memcpy(&pixel, data, sizeof(pixel));
		return ((pixel & 0xff) << 24) | ((pixel & 0xff00) << 8) | ((pixel & 0xff0000) >> 8);
	}
	uint16_t pixel;
	memcpy(&pixel, data, sizeof(pixel));
	unsigned n = format == RETRO_PIXEL_FORMAT_RGB565 ? 6 : 5;
	unsigned r = (pixel >> (5 + n)) & 31, g = (pixel >> 5) & ((1u << n) - 1), b = pixel & 31;
	r = (r << 3) | (r >> 2);
	g = (g << (8 - n)) | (g >> (2 * n - 8));
	b = (b << 3) | (b >> 2);
	return (b << 24) | (g << 16) | (r << 8);
}

void video_refresh(const void *data, unsigned sw, unsigned sh, size_t pitch)
{
	unsigned bpp = format == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2;
	if (!framebuffer || !data || data == RETRO_HW_FRAME_BUFFER_VALID || !sw || !sh || pitch < sw * bpp)
		return;
	if (show_console) {
		console_close();
		show_console = false;
	}
	unsigned dw = width, dh = height;
	float ratio = aspect > 0 && aspect <= FLT_MAX ? aspect : (float)sw / sh;
	if (rotation & 1)
		ratio = 1.0f / ratio;
	if (ratio > (float)width / height)
		dh = (unsigned)(width / ratio);
	else
		dw = (unsigned)(height * ratio);
	if (!dw || !dh)
		return;
	unsigned left = (width - dw) / 2, top = (height - dh) / 2;
	unsigned u_extent = (rotation & 1) ? sh : sw, v_extent = (rotation & 1) ? sw : sh;
	unsigned x_map[1920];
	for (unsigned x = 0; x < dw; x++)
		x_map[x] = (uint64_t)x * u_extent / dw;

	for (unsigned y = 0; y < height; y++) {
		unsigned v = y >= top && y < top + dh ? (uint64_t)(y - top) * v_extent / dh : 0;
		for (unsigned x = 0; x < width; x++) {
			uint32_t pixel = 0;
			if (y >= top && y < top + dh && x >= left && x < left + dw) {
				unsigned u = x_map[x - left], sx, sy;
				switch (rotation) {
				case 1: sx = sw - 1 - v; sy = u; break;
				case 2: sx = sw - 1 - u; sy = sh - 1 - v; break;
				case 3: sx = v; sy = sh - 1 - u; break;
				default: sx = u; sy = v; break;
				}
				pixel = scanout_pixel((const uint8_t *)data + sy * pitch + sx * bpp);
			}
			framebuffer[tile_index(x, y)] = pixel;
		}
	}
	memdcbst(framebuffer, stride * ((height + 31) & ~31u) * 4);
}

void video_render(void) {}
void video_deinit(void) {}
void platform_set_swap_interval(int interval) { (void)interval; }

void platform_swap_buffers(void)
{
	next_frame += 16667;
	uint64_t current = now_us();
	if (next_frame > current && next_frame - current <= 16667)
		udelay(next_frame - current);
	else if (current > next_frame + 16667)
		next_frame = current;
}

enum { AUDIO_RATE = 48000, AUDIO_BLOCK = 512 };
static _Alignas(128) uint16_t pcm[AUDIO_BLOCK * 2];
static unsigned rate, sample_count, phase;

void rb_audio_init(int frequency)
{
	if (frequency > 0) {
		rate = (unsigned)frequency;
		xenon_sound_init();
	}
}

void rb_audio_sample(int16_t left, int16_t right)
{
	if (!rate)
		return;
	phase += AUDIO_RATE;
	while (phase >= rate) {
		phase -= rate;
		pcm[sample_count * 2] = __builtin_bswap16((uint16_t)left);
		pcm[sample_count * 2 + 1] = __builtin_bswap16((uint16_t)right);
		if (++sample_count == AUDIO_BLOCK) {
			if (xenon_sound_get_free() >= sizeof(pcm))
				xenon_sound_submit(pcm, sizeof(pcm));
			sample_count = 0;
		}
	}
}

size_t rb_audio_sample_batch(const int16_t *samples, size_t frames)
{
	for (size_t i = 0; i < frames; i++)
		rb_audio_sample(samples[2 * i], samples[2 * i + 1]);
	return frames;
}

void rb_audio_deinit(void) { rate = 0; }
