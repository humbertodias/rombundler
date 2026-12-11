#include <direct.h>
#include <hal/audio.h>
#include <hal/debug.h>
#include <hal/video.h>
#include <nxdk/mount.h>
#include <nxdk/path.h>
#include <stdatomic.h>
#include <usbh_lib.h>
#include <windows.h>
#include <xboxkrnl/xboxkrnl.h>
#include "xid_driver.h"

#include <float.h>
#include <stdlib.h>
#include <string.h>

#include "audio.h"
#include "config.h"
#include "ini.h"
#include "input.h"
#include "options.h"
#include "platform.h"
#include "utils.h"
#include "video.h"

extern config g_cfg;
static bool closing;
static FILE *log_file;
static void start_controllers(void);

int platform_boot(struct config *cfg)
{
	XVideoSetMode(640, 480, 32, REFRESH_DEFAULT);
	debugClearScreen();
	char path[MAX_PATH];
	nxGetCurrentXbeNtPath(path);
	char *end = strrchr(path, '\\');
	if (end) {
		end[1] = '\0';
		if (nxIsDriveMounted('D'))
			nxUnmountDrive('D');
		nxMountDrive('D', path);
	}
	if (_chdir("D:\\") != 0 || ini_parse("config.ini", cfg_handler, cfg) < 0)
		return 0;
	CreateDirectoryA("E:\\UDATA\\ROMBundler", NULL);
	log_file = fopen("E:\\UDATA\\ROMBundler\\rombundler.log", "w");
	ini_parse("options.ini", opt_handler, NULL);
	start_controllers();
	return 1;
}

void platform_debug(const char *message)
{
	if (!message)
		return;
	debugPrint("%s\n", message);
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
const char *platform_srm_path(void) { return "E:\\UDATA\\ROMBundler\\save.srm"; }
void platform_prepare_core(const char *path) { (void)path; }
void platform_poll(void) { usbh_pooling_hubs(); }
void platform_set_should_close(bool close) { closing = close; }
void video_should_close(int close) { platform_set_should_close(close != 0); }

void platform_enter_loop(void (*frame)(void), void (*cleanup)(void))
{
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

/* XID callbacks adapted from BennuGD64. See ../docs/toolchain.LICENSE. */
#define XBOX_PADS CONFIG_XID_MAX_DEV
#define XBOX_DPAD_UP    0x0001
#define XBOX_DPAD_DOWN  0x0002
#define XBOX_DPAD_LEFT  0x0004
#define XBOX_DPAD_RIGHT 0x0008
#define XBOX_START      0x0010
#define XBOX_BACK       0x0020
#define XBOX_LSTICK     0x0040
#define XBOX_RSTICK     0x0080

static xid_gamepad_in xbox_pad[XBOX_PADS];
static int xbox_connected[XBOX_PADS];

static void xbox_store_pad( xid_dev_t * dev, xid_gamepad_in * report )
{
    xid_dev_t * list;
    int index = 0;

    if ( !dev || !report ) return;
    for ( list = usbh_xid_get_device_list(); list; list = list->next, index++ )
    {
        if ( list == dev && index < XBOX_PADS )
        {
            xbox_pad[index] = *report;
            xbox_connected[index] = 1;
            return;
        }
    }
}

static void xbox_read_callback( UTR_T * utr )
{
    xid_dev_t * xid;
    if ( !utr || utr->status != 0 || utr->xfer_len < sizeof( xid_gamepad_in ) )
        return;
    xid = ( xid_dev_t * )utr->context;
    xbox_store_pad( xid, ( xid_gamepad_in * )utr->buff );
    /* Re-queue the next interrupt transfer. */
    usbh_xid_read( xid, 0, ( void * )xbox_read_callback );
}

static void xbox_on_connect( xid_dev_t * xid, int param )
{
    ( void )param;
    if ( !xid ) return;
    if ( usbh_xid_get_type( xid ) == GAMECONTROLLER_S ||
         usbh_xid_get_type( xid ) == GAMECONTROLLER_DUKE ||
         ( usbh_xid_get_type( xid ) >> 8 ) == XID_TYPE_GAMECONTROLLER )
        usbh_xid_read( xid, 0, ( void * )xbox_read_callback );
}

static void xbox_on_disconnect( xid_dev_t * xid, int param )
{
    xid_dev_t * list;
    int index = 0;
    ( void )param;
    for ( list = usbh_xid_get_device_list(); list; list = list->next, index++ )
    {
        if ( list == xid && index < XBOX_PADS )
        {
            xbox_connected[index] = 0;
            memset( &xbox_pad[index], 0, sizeof( xbox_pad[index] ) );
            return;
        }
    }
}


static void start_controllers(void)
{
	usbh_core_init();
	usbh_xid_init();
	usbh_install_xid_conn_callback(xbox_on_connect, xbox_on_disconnect);
	usbh_pooling_hubs();
}

void input_poll(void)
{
	if (xbox_connected[0] &&
		(xbox_pad[0].dButtons & (XBOX_START | XBOX_BACK)) == (XBOX_START | XBOX_BACK))
		platform_set_should_close(true);
}

void input_set_keyboard_callback(retro_keyboard_event_t cb) { (void)cb; }

static int16_t invert_axis(int value)
{
	return value == INT16_MIN ? INT16_MAX : -value;
}

int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id)
{
	if (port >= XBOX_PADS || !xbox_connected[port])
		return 0;
	const xid_gamepad_in *pad = &xbox_pad[port];
	if (device == RETRO_DEVICE_ANALOG && id <= RETRO_DEVICE_ID_ANALOG_Y) {
		if (index == RETRO_DEVICE_INDEX_ANALOG_LEFT)
			return id ? invert_axis(pad->leftStickY) : pad->leftStickX;
		if (index == RETRO_DEVICE_INDEX_ANALOG_RIGHT)
			return id ? invert_axis(pad->rightStickY) : pad->rightStickX;
	}
	if (device != RETRO_DEVICE_JOYPAD)
		return 0;
	switch (id) {
	case RETRO_DEVICE_ID_JOYPAD_B: return pad->a > 32;
	case RETRO_DEVICE_ID_JOYPAD_A: return pad->b > 32;
	case RETRO_DEVICE_ID_JOYPAD_Y: return pad->x > 32;
	case RETRO_DEVICE_ID_JOYPAD_X: return pad->y > 32;
	case RETRO_DEVICE_ID_JOYPAD_SELECT: return !!(pad->dButtons & XBOX_BACK);
	case RETRO_DEVICE_ID_JOYPAD_START: return !!(pad->dButtons & XBOX_START);
	case RETRO_DEVICE_ID_JOYPAD_L: return pad->l > 32;
	case RETRO_DEVICE_ID_JOYPAD_R: return pad->r > 32;
	case RETRO_DEVICE_ID_JOYPAD_L2: return pad->white > 127;
	case RETRO_DEVICE_ID_JOYPAD_R2: return pad->black > 127;
	case RETRO_DEVICE_ID_JOYPAD_L3: return !!(pad->dButtons & XBOX_LSTICK);
	case RETRO_DEVICE_ID_JOYPAD_R3: return !!(pad->dButtons & XBOX_RSTICK);
	case RETRO_DEVICE_ID_JOYPAD_LEFT: return (pad->dButtons & XBOX_DPAD_LEFT) || (g_cfg.map_analog_to_dpad && pad->leftStickX < -16384);
	case RETRO_DEVICE_ID_JOYPAD_RIGHT: return (pad->dButtons & XBOX_DPAD_RIGHT) || (g_cfg.map_analog_to_dpad && pad->leftStickX > 16384);
	case RETRO_DEVICE_ID_JOYPAD_UP: return (pad->dButtons & XBOX_DPAD_UP) || (g_cfg.map_analog_to_dpad && pad->leftStickY > 16384);
	case RETRO_DEVICE_ID_JOYPAD_DOWN: return (pad->dButtons & XBOX_DPAD_DOWN) || (g_cfg.map_analog_to_dpad && pad->leftStickY < -16384);
	default: return 0;
	}
}


static uint32_t *framebuffer;
static unsigned width, height, stride, rotation;
static float aspect;
static enum retro_pixel_format format = RETRO_PIXEL_FORMAT_0RGB1555;

void video_configure(const struct retro_game_geometry *geometry)
{
	VIDEO_MODE mode = XVideoGetMode();
	framebuffer = (uint32_t *)XVideoGetFB();
	width = mode.width;
	height = mode.height;
	stride = width;
	if (!framebuffer || !width || !height || width > 1920 || height > 1080)
		die("Unsupported Xbox framebuffer geometry");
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

static uint32_t scanout_pixel(const uint8_t *data)
{
	if (format == RETRO_PIXEL_FORMAT_XRGB8888) {
		uint32_t pixel;
		memcpy(&pixel, data, sizeof(pixel));
		return pixel;
	}
	uint16_t pixel;
	memcpy(&pixel, data, sizeof(pixel));
	unsigned n = format == RETRO_PIXEL_FORMAT_RGB565 ? 6 : 5;
	unsigned r = (pixel >> (5 + n)) & 31, g = (pixel >> 5) & ((1u << n) - 1), b = pixel & 31;
	r = (r << 3) | (r >> 2);
	g = (g << (8 - n)) | (g >> (2 * n - 8));
	b = (b << 3) | (b >> 2);
	return (r << 16) | (g << 8) | b;
}

void video_refresh(const void *data, unsigned sw, unsigned sh, size_t pitch)
{
	unsigned bpp = format == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2;
	if (!framebuffer || !data || data == RETRO_HW_FRAME_BUFFER_VALID || !sw || !sh || pitch < sw * bpp)
		return;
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
			framebuffer[y * stride + x] = pixel;
		}
	}

}

void video_render(void) {}
void video_deinit(void) {}
void platform_set_swap_interval(int interval) { (void)interval; }

void platform_swap_buffers(void)
{
	XVideoWaitForVBlank();
	XVideoFlushFB();
}

enum { AUDIO_RATE = 48000, AUDIO_BLOCK = 512, AUDIO_BUFFERS = 4 };
static atomic_uint produced, consumed;
static uint16_t *pcm[AUDIO_BUFFERS], *silence;
static unsigned rate, sample_count, phase;

/* PAC97 needs a physically contiguous DMA buffer. Keep the most recently
 * submitted block reserved until the next completion callback. */
static void audio_callback(void *device, void *data)
{
	(void)device;
	(void)data;
	unsigned read = atomic_load_explicit(&consumed, memory_order_relaxed);
	unsigned write = atomic_load_explicit(&produced, memory_order_acquire);
	static uint16_t *active;
	if (active && active != silence) {
		++read;
		atomic_store_explicit(&consumed, read, memory_order_release);
	}
	uint16_t *next = silence;
	if (read != write)
		next = pcm[read % AUDIO_BUFFERS];
	XAudioProvideSamples((unsigned char *)next, AUDIO_BLOCK * 2 * sizeof(*next), 0);
	active = next;
}

void rb_audio_init(int frequency)
{
	if (frequency <= 0)
		return;
	for (unsigned i = 0; i <= AUDIO_BUFFERS; i++) {
		uint16_t *buffer = MmAllocateContiguousMemoryEx(
			AUDIO_BLOCK * 2 * sizeof(*buffer), 0, 0x03ffafff, 0, PAGE_READWRITE | PAGE_WRITECOMBINE);
		if (!buffer)
			return;
		if (i == AUDIO_BUFFERS)
			silence = buffer;
		else
			pcm[i] = buffer;
	}
	memset(silence, 0, AUDIO_BLOCK * 2 * sizeof(*silence));
	rate = (unsigned)frequency;
	XAudioInit(16, 2, audio_callback, NULL);
	XAudioProvideSamples((unsigned char *)silence, AUDIO_BLOCK * 2 * sizeof(*silence), 0);
	XAudioPlay();
}

void rb_audio_sample(int16_t left, int16_t right)
{
	if (!rate)
		return;
	phase += AUDIO_RATE;
	while (phase >= rate) {
		phase -= rate;
		unsigned write = atomic_load_explicit(&produced, memory_order_relaxed);
		unsigned read = atomic_load_explicit(&consumed, memory_order_acquire);
		if (write - read == AUDIO_BUFFERS)
			continue;
		uint16_t *current = pcm[write % AUDIO_BUFFERS];
		current[sample_count * 2] = (uint16_t)left;
		current[sample_count * 2 + 1] = (uint16_t)right;
		if (++sample_count == AUDIO_BLOCK) {
			sample_count = 0;
			atomic_store_explicit(&produced, write + 1, memory_order_release);
		}
	}
}

size_t rb_audio_sample_batch(const int16_t *samples, size_t frames)
{
	for (size_t i = 0; i < frames; i++)
		rb_audio_sample(samples[2 * i], samples[2 * i + 1]);
	return frames;
}

void rb_audio_deinit(void)
{
	if (rate)
		XAudioPause();
	rate = 0;
}
