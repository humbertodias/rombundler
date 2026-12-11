#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/time.h>

#include "audio.h"
#include "config.h"
#include "ini.h"
#include "input.h"
#include "options.h"
#include "platform.h"
#include "utils.h"
#include "video.h"

#define APP_DIR "fs:/mod/rbnd"
static bool closing;
static FILE *log_file;
static uint64_t next_frame;

static uint64_t now_us(void)
{
	struct timeval time;
	gettimeofday(&time, NULL);
	return 1000000ull * time.tv_sec + time.tv_usec;
}

int platform_boot(struct config *cfg)
{
	log_file = fopen(APP_DIR "/udata/rombundler.log", "w");
	ini_parse(APP_DIR "/options.ini", opt_handler, NULL);
	return ini_parse(APP_DIR "/config.ini", cfg_handler, cfg) >= 0;
}

void platform_debug(const char *message)
{
	if (message && log_file) {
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
	if (!path || !*path)
		return NULL;
	if (strchr(path, ':') || *path == '/')
		return fopen(path, mode);
	char absolute[256];
	if (snprintf(absolute, sizeof(absolute), "%s/%s", APP_DIR, path) >= sizeof(absolute))
		return NULL;
	return fopen(absolute, mode);
}

const char *platform_core_directory(void) { return APP_DIR; }
const char *platform_srm_path(void) { return APP_DIR "/udata/save.srm"; }
void platform_prepare_core(const char *path) { (void)path; }
void platform_poll(void) {}
void platform_set_should_close(bool close) { closing = close; }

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

enum { MODULE_BASE = 0x10000, PRESENT_SLOT = 117, AUDIO_SLOT = 118 };

static void *interface_slot(unsigned version, unsigned slot)
{
	uint32_t found = *(volatile const uint32_t *)(uintptr_t)(MODULE_BASE - 8);
	if (found < version)
		return NULL;
	void **table = *(void ***)(uintptr_t)(MODULE_BASE - 4);
	return table ? table[slot] : NULL;
}

typedef uint32_t (*push_audio)(const void *, uint32_t, uint32_t, uint32_t);
static push_audio audio_output;
static unsigned audio_rate, queued;
static int16_t audio_buffer[2048];

void rb_audio_init(int frequency)
{
	if (frequency > 0) {
		audio_rate = frequency;
		audio_output = (push_audio)interface_slot(3, AUDIO_SLOT);
	}
}

static void flush_audio(void)
{
	if (audio_output && queued) {
		audio_output(audio_buffer, queued * sizeof(*audio_buffer), audio_rate, 2);
		queued = 0;
	}
}

void rb_audio_sample(int16_t left, int16_t right)
{
	if (!audio_output)
		return;
	audio_buffer[queued++] = left;
	audio_buffer[queued++] = right;
	if (queued == sizeof(audio_buffer) / sizeof(*audio_buffer))
		flush_audio();
}

size_t rb_audio_sample_batch(const int16_t *samples, size_t frames)
{
	if (!audio_output)
		return frames;
	if (!queued)
		audio_output(samples, frames * 2 * sizeof(*samples), audio_rate, 2);
	else
		for (size_t i = 0; i < frames; i++)
			rb_audio_sample(samples[2 * i], samples[2 * i + 1]);
	return frames;
}

void rb_audio_deinit(void) { flush_audio(); }

typedef int (*get_bitmap)(void *, void **);
typedef int (*query_bitmap)(void *, uint32_t, void **);
typedef int (*update_display)(void *);
typedef uint32_t (*present_buffer)(const void *, uint32_t, uint32_t, uint32_t);

static void *display;
static uint16_t *screen;
static unsigned screen_pitch, width = 640, height = 480, rotation;
static float aspect;
static enum retro_pixel_format format = RETRO_PIXEL_FORMAT_0RGB1555;
static present_buffer present;
static uint16_t *staging;

void zeebo_set_display(void *value) { display = value; }

void video_set_geometry(const struct retro_game_geometry *geometry)
{
	aspect = geometry->aspect_ratio;
	if (!(aspect > 0) && geometry->base_height)
		aspect = (float)geometry->base_width / geometry->base_height;
}

void video_configure(const struct retro_game_geometry *geometry)
{
	video_set_geometry(geometry);
	present = (present_buffer)interface_slot(2, PRESENT_SLOT);

	if (!present && display) {
		void *bitmap = NULL, *dib = NULL;
		get_bitmap get = (get_bitmap)(*(void ***)display)[16];
		if (get(display, &bitmap) == 0 && bitmap) {
			query_bitmap query = (query_bitmap)(*(void ***)bitmap)[2];
			if (query(bitmap, 0x01001045, &dib) == 0 && dib) {
				const uint8_t *layout = dib;
				screen = *(uint16_t **)(layout + 8);
				width = *(const uint16_t *)(layout + 20);
				height = *(const uint16_t *)(layout + 22);
				screen_pitch = *(const uint16_t *)(layout + 24);
			}
		}
	}
	if (!width || !height || width > 640 || height > 480 ||
		(!present && (!screen || screen_pitch < width * 2)))
		die("Could not open Zeebo video");
	staging = calloc(width * height, sizeof(*staging));
	if (!staging)
		die("Could not allocate Zeebo framebuffer");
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

static uint16_t pixel_565(const uint8_t *data)
{
	if (format == RETRO_PIXEL_FORMAT_XRGB8888) {
		uint32_t pixel;
		memcpy(&pixel, data, sizeof(pixel));
		return ((pixel >> 8) & 0xf800) | ((pixel >> 5) & 0x07e0) | ((pixel >> 3) & 31);
	}
	uint16_t pixel;
	memcpy(&pixel, data, sizeof(pixel));
	if (format == RETRO_PIXEL_FORMAT_RGB565)
		return pixel;
	return ((pixel & 0x7fe0) << 1) | ((pixel >> 4) & 0x20) | (pixel & 31);
}

void video_refresh(const void *data, unsigned sw, unsigned sh, size_t pitch)
{
	unsigned bpp = format == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2;
	if (!staging || !data || data == RETRO_HW_FRAME_BUFFER_VALID || !sw || !sh || pitch < bpp * sw)
		return;

	unsigned dw = width, dh = height;
	float ratio = aspect > 0 ? aspect : (float)sw / sh;
	if (rotation & 1)
		ratio = 1.0f / ratio;
	if (ratio > (float)width / height)
		dh = width / ratio;
	else
		dw = height * ratio;
	if (!dw || !dh)
		return;
	unsigned left = (width - dw) / 2, top = (height - dh) / 2;
	unsigned u_extent = (rotation & 1) ? sh : sw, v_extent = (rotation & 1) ? sw : sh;
	unsigned x_map[640];
	for (unsigned x = 0; x < dw; x++)
		x_map[x] = x * u_extent / dw;
	memset(staging, 0, width * height * sizeof(*staging));
	for (unsigned y = 0; y < dh; y++) {
		unsigned v = y * v_extent / dh;
		uint16_t *row = staging + (top + y) * width + left;
		for (unsigned x = 0; x < dw; x++) {
			unsigned u = x_map[x], sx, sy;
			switch (rotation) {
			case 1: sx = sw - 1 - v; sy = u; break;
			case 2: sx = sw - 1 - u; sy = sh - 1 - v; break;
			case 3: sx = v; sy = sh - 1 - u; break;
			default: sx = u; sy = v; break;
			}
			row[x] = pixel_565((const uint8_t *)data + sy * pitch + sx * bpp);
		}
	}

	if (present) {
		present(staging, width, height, width * 2);
	} else {
		for (unsigned y = 0; y < height; y++)
			memcpy((uint8_t *)screen + y * screen_pitch, staging + y * width, width * 2);
		((update_display)(*(void ***)display)[7])(display);
	}
}

void video_render(void) {}
void video_deinit(void) { free(staging); }
void video_should_close(int close) { platform_set_should_close(close != 0); }
void platform_set_swap_interval(int interval) { (void)interval; }

void platform_swap_buffers(void)
{
	flush_audio();
	next_frame += 16667;
	uint64_t current = now_us();
	if (next_frame > current && next_frame - current <= 16667) {
		struct timespec delay = {.tv_nsec = (long)(next_frame - current) * 1000};
		nanosleep(&delay, NULL);
	} else if (current > next_frame + 16667) {
		next_frame = current;
	}
}

/* IHID setup and reports adapted from BennuGD64. See ../docs/toolchain.LICENSE. */
#define AEECLSID_HID 0x0106c411u
#define UID_JOYSTICK 0x0106c3fdu

/* IHID and IHIDDevice slots, in the order zeebx-core publishes them. */
#define HID_CREATE_DEVICE 3
#define HID_GET_CONNECTED 7
#define DEV_GET_BUTTON 6
#define DEV_GET_POSITION 9

#define PAD_BUTTONS 12
#define PAD_INFO 16
#define AXIS_WORDS 25
#define AXIS_DEAD 8000

typedef int ( *zeebo_create_fn )( void * shell, uint32_t clsid, void ** out );
typedef int ( *zeebo_connected_fn )( void * hid, uint32_t type, uint32_t * handles, uint32_t len, uint32_t * needed );
typedef int ( *zeebo_device_fn )( void * hid, uint32_t handle, void ** out );
typedef int ( *zeebo_button_fn )( void * dev, uint32_t id, uint32_t * info );
typedef int ( *zeebo_position_fn )( void * dev, uint32_t * info );

extern void * zeebo_get_shell( void );

static void * zeebo_hid;
static void * zeebo_dev;
static int zeebo_ready;
static int zeebo_btn[PAD_INFO];
static int zeebo_axis[4];

static void ** zeebo_vt( void * obj )
{
    return *( void *** )obj;
}

static int zeebo_open( void )
{
    zeebo_create_fn create;
    zeebo_connected_fn connected;
    zeebo_device_fn make;
    void * shell;
    void * hid;
    void * dev = 0;
    uint32_t handles[2];
    uint32_t needed = 0;

    if ( zeebo_dev ) return 1;
    shell = zeebo_get_shell();
    if ( !shell ) return 0;
    if ( !zeebo_hid )
    {
        hid = 0;
        create = ( zeebo_create_fn )( uintptr_t )zeebo_vt( shell )[2];
        if ( create( shell, AEECLSID_HID, &hid ) != 0 || !hid ) return 0;
        zeebo_hid = hid;
    }
    connected = ( zeebo_connected_fn )( uintptr_t )zeebo_vt( zeebo_hid )[HID_GET_CONNECTED];
    handles[0] = handles[1] = 0;
    if ( connected( zeebo_hid, UID_JOYSTICK, handles, 2, &needed ) != 0 || needed == 0 || handles[0] == 0 )
        return 0;
    make = ( zeebo_device_fn )( uintptr_t )zeebo_vt( zeebo_hid )[HID_CREATE_DEVICE];
    if ( make( zeebo_hid, handles[0], &dev ) != 0 || !dev ) return 0;
    zeebo_dev = dev;
    zeebo_ready = 1;
    return 1;
}

static int zeebo_sdl_axis( uint32_t raw )
{
    int v = ( ( int )raw - 128 ) * 256;
    if ( v > 32767 ) v = 32767;
    if ( v < -32768 ) v = -32768;
    return v;
}

static void zeebo_refresh( void )
{
    zeebo_button_fn button;
    zeebo_position_fn position;
    uint32_t info[5];
    uint32_t axes[AXIS_WORDS];
    int i;

    for ( i = 0; i < PAD_INFO; i++ ) zeebo_btn[i] = 0;
    for ( i = 0; i < 4; i++ ) zeebo_axis[i] = 0;
    if ( !zeebo_open() ) return;

    button = ( zeebo_button_fn )( uintptr_t )zeebo_vt( zeebo_dev )[DEV_GET_BUTTON];
    for ( i = 0; i < PAD_INFO; i++ )
    {
        info[0] = info[1] = info[2] = info[3] = info[4] = 0;
        if ( button( zeebo_dev, ( uint32_t )i, info ) == 0 )
            zeebo_btn[i] = info[1] ? 1 : 0;
    }

    position = ( zeebo_position_fn )( uintptr_t )zeebo_vt( zeebo_dev )[DEV_GET_POSITION];
    for ( i = 0; i < AXIS_WORDS; i++ ) axes[i] = 128;
    axes[0] = 0;
    if ( position( zeebo_dev, axes ) == 0 )
    {
        /* X, Y, Z, RZ sit in words 1, 2, 3 and 6. */
        zeebo_axis[0] = zeebo_sdl_axis( axes[1] );
        zeebo_axis[1] = zeebo_sdl_axis( axes[2] );
        zeebo_axis[2] = zeebo_sdl_axis( axes[3] );
        zeebo_axis[3] = zeebo_sdl_axis( axes[6] );
    }

    if ( abs( zeebo_axis[0] ) < AXIS_DEAD && abs( zeebo_axis[1] ) < AXIS_DEAD )
    {
        if ( zeebo_btn[13] ) zeebo_axis[0] = -32767;
        if ( zeebo_btn[15] ) zeebo_axis[0] = 32767;
        if ( zeebo_btn[12] ) zeebo_axis[1] = -32767;
        if ( zeebo_btn[14] ) zeebo_axis[1] = 32767;
    }
}


void input_poll(void)
{
	zeebo_refresh();
	if (zeebo_ready && zeebo_btn[8] && zeebo_btn[9])
		platform_set_should_close(true);
}

void input_set_keyboard_callback(retro_keyboard_event_t callback) { (void)callback; }

int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id)
{
	if (port || !zeebo_ready)
		return 0;
	if (device == RETRO_DEVICE_ANALOG && index < 2 && id < 2)
		return zeebo_axis[2 * index + id];
	if (device != RETRO_DEVICE_JOYPAD)
		return 0;
	switch (id) {
	case RETRO_DEVICE_ID_JOYPAD_B: return zeebo_btn[0];
	case RETRO_DEVICE_ID_JOYPAD_A: return zeebo_btn[1];
	case RETRO_DEVICE_ID_JOYPAD_Y: return zeebo_btn[2];
	case RETRO_DEVICE_ID_JOYPAD_X: return zeebo_btn[3];
	case RETRO_DEVICE_ID_JOYPAD_L: return zeebo_btn[4];
	case RETRO_DEVICE_ID_JOYPAD_R: return zeebo_btn[5];
	case RETRO_DEVICE_ID_JOYPAD_START: return zeebo_btn[8];
	case RETRO_DEVICE_ID_JOYPAD_SELECT: return zeebo_btn[9];
	case RETRO_DEVICE_ID_JOYPAD_UP: return zeebo_btn[12];
	case RETRO_DEVICE_ID_JOYPAD_LEFT: return zeebo_btn[13];
	case RETRO_DEVICE_ID_JOYPAD_DOWN: return zeebo_btn[14];
	case RETRO_DEVICE_ID_JOYPAD_RIGHT: return zeebo_btn[15];
	default: return 0;
	}
}
