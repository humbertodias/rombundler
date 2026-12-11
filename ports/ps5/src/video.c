#include <emmintrin.h>
#include <float.h>
#include <stdlib.h>
#include <string.h>

#include "config.h"
#include "platform.h"
#include "sce.h"
#include "utils.h"
#include "video.h"

extern config g_cfg;

enum {
	TILE_WIDTH = 512,
	TILE_HEIGHT = 128,
	TILE_PIXELS = TILE_WIDTH * TILE_HEIGHT,
	MAX_WIDTH = 3840,
	MAX_HEIGHT = 2160,
	BUFFER_ALIGNMENT = 0x20000
};

static int handle = -1;
static unsigned width, height;
static size_t buffer_size;
static intptr_t physical;
static void *mapped;
static void *flip_queue;
static bool allocated, registered, frame_ready, flip_pending;
static unsigned displayed;
static unsigned submitted;
static int64_t flip_number;
static Ps5VideoBuffer buffers[2];
static uint32_t columns[MAX_WIDTH / 4], rows[TILE_HEIGHT];
static uint32_t scanline[MAX_WIDTH];
static uint32_t *staging;
static bool fast_frame;

static enum retro_pixel_format pixel_format = RETRO_PIXEL_FORMAT_0RGB1555;
static float aspect;
static unsigned rotation;

/*
 * Tiled scanout indexing adapted from the PS5 video backend in BennuGD64,
 * which adapts SDL_ps5tilemap.c (ps5-payload-dev/SDL).
 * Copyright (C) 2026 John Törnblom <john.tornblom@gmail.com>.
 * This altered version is distributed under the zlib license in ../docs/tilemap.LICENSE.
 */
static uint32_t tile_offset(unsigned x, unsigned y)
{
	static const unsigned x_bits[] = {0, 1, 5, 6, 7, 9, 8, 14, 15};
	static const unsigned y_bits[] = {2, 3, 4, 6, 7, 8, 9};
	uint32_t offset = ((x & 0x10u) << 7) | ((x & 0x40u) << 7) |
		((y & 0x08u) << 7) | ((y & 0x40u) << 6);
	for (unsigned bit = 0; bit < sizeof(x_bits) / sizeof(*x_bits); bit++)
		offset ^= ((x >> bit) & 1u) << x_bits[bit];
	for (unsigned bit = 0; bit < sizeof(y_bits) / sizeof(*y_bits); bit++)
		offset ^= ((y >> bit) & 1u) << y_bits[bit];
	return offset;
}

static void check_video(int result, const char *operation)
{
	if (result < 0) {
		video_deinit();
		die("VideoOut %s failed (0x%08x)", operation, (unsigned)result);
	}
}

static int wait_for_flip(void)
{
	if (!flip_pending)
		return 0;

	uint64_t event[32];
	unsigned timeout = 100000;
	int count = 0;
	flip_pending = false;
	int result = sceKernelWaitEqueue(flip_queue, event, 1, &count, &timeout);
	if (result < 0)
		return result;
	if (!count)
		return -1;
	displayed = submitted;
	return 0;
}

void video_deinit(void)
{
	(void)wait_for_flip();
	if (registered)
		sceVideoOutUnregisterBuffers(handle, 0);
	if (handle >= 0)
		sceVideoOutClose(handle);
	if (flip_queue)
		sceKernelDeleteEqueue(flip_queue);
	if (mapped)
		sceKernelMunmap(mapped, buffer_size * 2);
	if (allocated)
		sceKernelReleaseDirectMemory(physical, buffer_size * 2);
	free(staging);
	staging = NULL;
	handle = -1;
	flip_queue = mapped = NULL;
	registered = allocated = frame_ready = flip_pending = fast_frame = false;
}

static void open_video(void)
{
	handle = sceVideoOutOpen(PS5_SYSTEM_USER, 0, 0, NULL);
	check_video(handle, "open");

#ifdef ROMBUNDLER_PS5_HAMOOPI
	/* The standalone PS5 backend uses a 1080p scanout for the 640x480 game. */
	width = 1920;
	height = 1080;
#else
	Ps5VideoStatus status = {0};
	check_video(sceVideoOutGetOutputStatus(handle, &status), "get output status");
	width = status.resolution == 2 ? MAX_WIDTH : 1920;
	height = status.resolution == 2 ? MAX_HEIGHT : 1080;
#endif

	for (unsigned x = 0; x < width; x += 4)
		columns[x / 4] = (x / TILE_WIDTH) * TILE_PIXELS + tile_offset(x % TILE_WIDTH, 0);
	for (unsigned y = 0; y < TILE_HEIGHT; y++)
		rows[y] = tile_offset(0, y);

	size_t pixels = ((height - 1) / TILE_HEIGHT) * TILE_HEIGHT * width +
		((width + TILE_WIDTH - 1) / TILE_WIDTH) * TILE_PIXELS;
	buffer_size = (pixels * sizeof(uint32_t) + BUFFER_ALIGNMENT - 1) &
		~(size_t)(BUFFER_ALIGNMENT - 1);

	/* Write-combining direct memory, mapped for CPU and GPU access. */
	check_video(sceKernelAllocateMainDirectMemory(buffer_size * 2, BUFFER_ALIGNMENT, 3, &physical),
		"allocate memory");
	allocated = true;
	check_video(sceKernelMapDirectMemory(&mapped, buffer_size * 2, 0x33, 0, physical, BUFFER_ALIGNMENT),
		"map memory");
	memset(mapped, 0, buffer_size * 2);
	buffers[0].data = mapped;
	buffers[1].data = (uint8_t *)mapped + buffer_size;
	staging = calloc(1, buffer_size);
	if (!staging)
		platform_debug("VideoOut is drawing directly into scanout (no cached staging buffer)");

	Ps5VideoAttribute attr = {0};
	sceVideoOutSetBufferAttribute2(&attr, 0x8000000022000000ull, 0, width, height, 0, 0, 0);
	check_video(sceKernelCreateEqueue(&flip_queue, "rombundler-video"), "create flip queue");
	check_video(sceVideoOutAddFlipEvent(flip_queue, handle, NULL), "add flip event");
	check_video(sceVideoOutRegisterBuffers2(handle, 0, 0, buffers, 2, &attr, 0, NULL),
		"register buffers");
	registered = true;
	check_video(sceVideoOutSetFlipRate(handle, 0), "set flip rate");
}

void video_configure(const struct retro_game_geometry *geom)
{
	video_set_geometry(geom);
	if (handle < 0)
		open_video();
}

void video_set_geometry(const struct retro_game_geometry *geom)
{
	aspect = g_cfg.aspect_ratio > 0 ? g_cfg.aspect_ratio : geom->aspect_ratio;
	if (!(aspect > 0) && geom->base_height)
		aspect = (float)geom->base_width / geom->base_height;
}

void video_set_rotation(unsigned value)
{
	rotation = value % 4;
}

bool video_set_pixel_format(unsigned format)
{
	switch (format) {
	case RETRO_PIXEL_FORMAT_0RGB1555:
	case RETRO_PIXEL_FORMAT_XRGB8888:
	case RETRO_PIXEL_FORMAT_RGB565:
		pixel_format = format;
		return true;
	default:
		return false;
	}
}

void video_should_close(int close)
{
	platform_set_should_close(close != 0);
}

static uint32_t rgba(const uint8_t *pixel)
{
	uint32_t red, green, blue;
	if (pixel_format == RETRO_PIXEL_FORMAT_XRGB8888) {
		blue = pixel[0];
		green = pixel[1];
		red = pixel[2];
	} else {
		unsigned value = pixel[0] | ((unsigned)pixel[1] << 8);
		unsigned shift = pixel_format == RETRO_PIXEL_FORMAT_RGB565 ? 6 : 5;
		red = (value >> (shift + 5)) & 31;
		green = (value >> 5) & ((1u << shift) - 1);
		blue = value & 31;
		red = (red << 3) | (red >> 2);
		blue = (blue << 3) | (blue >> 2);
		green = (green << (8 - shift)) | (green >> (2 * shift - 8));
	}
	return 0xff000000u | (blue << 16) | (green << 8) | red;
}

static void copy_scanout(uint32_t *dst)
{
	for (size_t offset = 0; offset < buffer_size / sizeof(uint32_t); offset += 4) {
		__m128i pixels = _mm_loadu_si128((const __m128i *)(staging + offset));
		_mm_stream_si128((__m128i *)(dst + offset), pixels);
	}
}

#ifdef ROMBUNDLER_PS5_HAMOOPI
/* Two adjacent XRGB8888 pixels become four RGBA pixels on two rows.
 * Even row pairs are four words apart in this VideoOut tile layout. */
static void draw_hamoopi_2x(const uint8_t *source, size_t pitch)
{
	const __m128i rb_mask = _mm_set1_epi32(0x00ff00ff);
	const __m128i green = _mm_set1_epi32(0x0000ff00);
	const __m128i alpha = _mm_set1_epi32((int)0xff000000u);
	if (!fast_frame)
		memset(staging, 0, buffer_size);

	for (unsigned y = 0; y < 480; y++) {
		unsigned dy = 60 + y * 2;
		uint32_t *band = staging + (dy / TILE_HEIGHT) * TILE_HEIGHT * width;
		uint32_t row = rows[dy % TILE_HEIGHT];
		const uint8_t *src = source + y * pitch;
		for (unsigned x = 0; x < 640; x += 2) {
			__m128i pair = _mm_loadl_epi64((const __m128i *)(src + x * 4));
			__m128i rb = _mm_and_si128(pair, rb_mask);
			rb = _mm_or_si128(_mm_slli_epi32(rb, 16), _mm_srli_epi32(rb, 16));
			pair = _mm_or_si128(_mm_or_si128(rb, _mm_and_si128(pair, green)), alpha);
			__m128i pixels = _mm_unpacklo_epi32(pair, pair);
			uint32_t *dest = band + (columns[(320 + x * 2) / 4] ^ row);
			_mm_storeu_si128((__m128i *)dest, pixels);
			_mm_storeu_si128((__m128i *)(dest + 4), pixels);
		}
	}
	fast_frame = frame_ready = true;
}
#endif

void video_refresh(const void *data, unsigned source_width, unsigned source_height, size_t pitch)
{
	unsigned bytes_per_pixel = pixel_format == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2;
	if (!data || data == RETRO_HW_FRAME_BUFFER_VALID || handle < 0 ||
		!source_width || !source_height || pitch < (size_t)source_width * bytes_per_pixel)
		return;

#ifdef ROMBUNDLER_PS5_HAMOOPI
	if (staging && !rotation && g_cfg.aspect_ratio == 0 &&
		pixel_format == RETRO_PIXEL_FORMAT_XRGB8888 &&
		source_width == 640 && source_height == 480) {
		draw_hamoopi_2x(data, pitch);
		return;
	}
#endif
	fast_frame = false;
	if (!staging)
		check_video(wait_for_flip(), "wait for flip");

	unsigned view_width = width, view_height = height;
	float ratio = aspect > 0 && aspect <= FLT_MAX ? aspect : (float)source_width / source_height;
	if (rotation & 1)
		ratio = 1.0f / ratio;
	if (ratio > (float)width / height)
		view_height = (unsigned)(width / ratio);
	else
		view_width = (unsigned)(height * ratio);
	if (!view_height)
		view_height = 1;
	if (!view_width)
		view_width = 1;

	unsigned left = (width - view_width) / 2;
	unsigned top = (height - view_height) / 2;
	unsigned x_map[MAX_WIDTH];
	unsigned x_extent = (rotation & 1) ? source_height : source_width;
	unsigned y_extent = (rotation & 1) ? source_width : source_height;
	for (unsigned x = 0; x < view_width; x++)
		x_map[x] = (uint64_t)x * x_extent / view_width;

	const uint8_t *source = data;
	uint32_t *dest = staging ? staging : buffers[displayed ^ 1].data;
	memset(scanline, 0, width * sizeof(*scanline));
	unsigned last_y = y_extent;
	for (unsigned y = 0; y < height; y++) {
		if (y >= top && y - top < view_height) {
			unsigned v = (uint64_t)(y - top) * y_extent / view_height;
			if (v != last_y) {
				for (unsigned x = 0; x < view_width; x++) {
					unsigned u = x_map[x];
					unsigned sx, sy;
					switch (rotation) {
					case 1: sx = source_width - 1 - v; sy = u; break;
					case 2: sx = source_width - 1 - u; sy = source_height - 1 - v; break;
					case 3: sx = v; sy = source_height - 1 - u; break;
					default: sx = u; sy = v; break;
					}
					scanline[left + x] = rgba(source + (size_t)sy * pitch + (size_t)sx * bytes_per_pixel);
				}
				last_y = v;
			}
		} else if (y == top + view_height) {
			memset(scanline + left, 0, view_width * sizeof(*scanline));
		}
		uint32_t *band = dest + (y / TILE_HEIGHT) * TILE_HEIGHT * width;
		uint32_t row = rows[y % TILE_HEIGHT];
		for (unsigned x = 0; x < width; x += 4)
			memcpy(band + (columns[x / 4] ^ row), scanline + x, 4 * sizeof(uint32_t));
	}
	frame_ready = true;
}

void video_render(void)
{
	/* video_refresh prepares the next frame. */
}

void platform_swap_buffers(void)
{
	/* Finish the previous flip only when the next scanout buffer is needed. */
	check_video(wait_for_flip(), "wait for flip");
	unsigned index = frame_ready ? displayed ^ 1 : displayed;
	if (frame_ready && staging)
		copy_scanout(buffers[index].data);
	__builtin_ia32_sfence();
	check_video(sceVideoOutSubmitFlip(handle, index, 1, ++flip_number), "submit flip");
	submitted = index;
	flip_pending = true;
	frame_ready = false;
}

void platform_set_swap_interval(int interval)
{
	(void)interval;
}
