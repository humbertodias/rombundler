#include <emmintrin.h>
#include <float.h>
#include <orbis/VideoOut.h>
#include <orbis/libkernel.h>
#include <stdlib.h>
#include <string.h>

#include "config.h"
#include "platform.h"
#include "utils.h"
#include "video.h"

enum { WIDTH = 1920, HEIGHT = 1080, BUFFER_COUNT = 3, ALIGNMENT = 64 * 1024 };

extern config g_cfg;
static int handle = -1;
static off_t physical;
static size_t mapped_size;
static void *mapping;
static void *buffers[BUFFER_COUNT];
static uint32_t *staging;
static OrbisKernelEqueue flip_queue;
static bool allocated, registered, flip_pending, frame_ready, fast_frame;
static unsigned displayed, submitted;
static int64_t flip_number;
static unsigned rotation;
static float aspect;
static enum retro_pixel_format pixel_format = RETRO_PIXEL_FORMAT_0RGB1555;

static void check_video(int result, const char *operation)
{
	if (result < 0)
		die("PS4 VideoOut %s failed (0x%08x)", operation, (unsigned)result);
}

static int wait_flip(void)
{
	if (!flip_pending)
		return 0;
	OrbisKernelEvent event;
	int count = 0;
	unsigned timeout = 100000;
	int rc = sceKernelWaitEqueue(flip_queue, &event, 1, &count, &timeout);
	if (rc < 0 || !count)
		return rc < 0 ? rc : -1;
	flip_pending = false;
	displayed = submitted;
	return 0;
}

void video_deinit(void)
{
	(void)wait_flip();
	if (flip_queue)
		sceKernelDeleteEqueue(flip_queue);
	if (registered)
		sceVideoOutUnregisterBuffers(handle, 0);
	if (handle >= 0)
		sceVideoOutClose(handle);
	if (mapping)
		sceKernelMunmap(mapping, mapped_size);
	if (allocated)
		sceKernelReleaseDirectMemory(physical, mapped_size);
	free(staging);
}

static void open_video(void)
{
	handle = sceVideoOutOpen(0, ORBIS_VIDEO_OUT_BUS_MAIN, 0, NULL);
	check_video(handle, "open");
	size_t bytes = WIDTH * HEIGHT * sizeof(uint32_t);
	size_t stride = (bytes + ALIGNMENT - 1) & ~(size_t)(ALIGNMENT - 1);
	mapped_size = stride * BUFFER_COUNT;

	check_video(sceKernelAllocateDirectMemory(0, (off_t)sceKernelGetDirectMemorySize(),
		mapped_size, ALIGNMENT, ORBIS_KERNEL_WC_GARLIC, &physical), "allocate buffers");
	allocated = true;
	check_video(sceKernelMapDirectMemory(&mapping, mapped_size,
		ORBIS_KERNEL_PROT_CPU_READ | ORBIS_KERNEL_PROT_CPU_RW | ORBIS_KERNEL_PROT_GPU_READ,
		0, physical, ALIGNMENT), "map buffers");

	memset(mapping, 0, mapped_size);
	for (unsigned i = 0; i < BUFFER_COUNT; i++)
		buffers[i] = (uint8_t *)mapping + i * stride;
	staging = calloc(1, bytes);
	if (!staging)
		die("Could not allocate the PS4 render buffer");

	OrbisVideoOutBufferAttribute attr = {0};
	sceVideoOutSetBufferAttribute(&attr, ORBIS_VIDEO_OUT_PIXEL_FORMAT_A8B8G8R8_SRGB,
		ORBIS_VIDEO_OUT_TILING_MODE_LINEAR, ORBIS_VIDEO_OUT_ASPECT_RATIO_16_9,
		WIDTH, HEIGHT, WIDTH);
	check_video(sceVideoOutRegisterBuffers(handle, 0, buffers, BUFFER_COUNT, &attr), "register buffers");
	registered = true;
	check_video(sceKernelCreateEqueue(&flip_queue, "rombundler-video"), "create flip queue");
	check_video(sceVideoOutAddFlipEvent(flip_queue, handle, NULL), "add flip event");
	check_video(sceVideoOutSetFlipRate(handle, ORBIS_VIDEO_OUT_FLIP_60HZ), "set flip rate");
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

static void draw_2x(const uint8_t *source, size_t pitch)
{
	const __m128i red_blue = _mm_set1_epi32(0x00ff00ff);
	const __m128i green = _mm_set1_epi32(0x0000ff00);
	const __m128i alpha = _mm_set1_epi32((int)0xff000000u);
	if (!fast_frame)
		memset(staging, 0, WIDTH * HEIGHT * sizeof(*staging));

	for (unsigned y = 0; y < 480; y++) {
		const uint8_t *row = source + y * pitch;
		uint32_t *dest = staging + (60 + y * 2) * WIDTH + 320;
		for (unsigned x = 0; x < 640; x += 4) {
			__m128i pixels = _mm_loadu_si128((const __m128i *)(row + x * 4));
			__m128i rb = _mm_and_si128(pixels, red_blue);
			rb = _mm_or_si128(_mm_slli_epi32(rb, 16), _mm_srli_epi32(rb, 16));
			pixels = _mm_or_si128(_mm_or_si128(rb, _mm_and_si128(pixels, green)), alpha);
			_mm_storeu_si128((__m128i *)(dest + x * 2), _mm_unpacklo_epi32(pixels, pixels));
			_mm_storeu_si128((__m128i *)(dest + x * 2 + 4), _mm_unpackhi_epi32(pixels, pixels));
		}
		memcpy(dest + WIDTH, dest, 1280 * sizeof(*dest));
	}
	fast_frame = true;
}

void video_refresh(const void *data, unsigned source_width, unsigned source_height, size_t pitch)
{
	unsigned bytes_per_pixel = pixel_format == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2;
	if (!data || data == RETRO_HW_FRAME_BUFFER_VALID || handle < 0 ||
		!source_width || !source_height || pitch < (size_t)source_width * bytes_per_pixel)
		return;

	/* Match the standalone HAMOOPI port's centered integer 2x scaling. */
	if (!rotation && g_cfg.aspect_ratio == 0 && aspect == 4.0f / 3.0f && source_width == 640 &&
		source_height == 480 && pixel_format == RETRO_PIXEL_FORMAT_XRGB8888) {
		draw_2x(data, pitch);
		frame_ready = true;
		return;
	}

	fast_frame = false;
	unsigned view_width = WIDTH, view_height = HEIGHT;
	float ratio = aspect > 0 && aspect <= FLT_MAX ? aspect : (float)source_width / source_height;
	if (rotation & 1)
		ratio = 1.0f / ratio;
	if (ratio > (float)WIDTH / HEIGHT)
		view_height = (unsigned)(WIDTH / ratio);
	else
		view_width = (unsigned)(HEIGHT * ratio);
	if (!view_height)
		view_height = 1;
	if (!view_width)
		view_width = 1;

	unsigned left = (WIDTH - view_width) / 2;
	unsigned top = (HEIGHT - view_height) / 2;
	unsigned x_map[WIDTH];
	unsigned x_extent = (rotation & 1) ? source_height : source_width;
	unsigned y_extent = (rotation & 1) ? source_width : source_height;
	for (unsigned x = 0; x < view_width; x++)
		x_map[x] = (uint64_t)x * x_extent / view_width;

	const uint8_t *source = data;
	uint32_t *dest = staging;
	uint32_t scanline[WIDTH];
	memset(scanline, 0, WIDTH * sizeof(*scanline));
	unsigned last_y = y_extent;
	for (unsigned y = 0; y < HEIGHT; y++) {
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
		memcpy(dest + y * WIDTH, scanline, sizeof(scanline));
	}
	frame_ready = true;
}

void video_render(void) {}

void platform_swap_buffers(void)
{
	unsigned index = flip_pending ? submitted : displayed;
	if (frame_ready) {
		/* Three buffers leave one writable while VideoOut retires the flip. */
		unsigned next = (index + 1) % BUFFER_COUNT;
		uint32_t *dst = buffers[next];
		for (size_t offset = 0; offset < WIDTH * HEIGHT; offset += 4) {
			__m128i pixels = _mm_loadu_si128((const __m128i *)(staging + offset));
			_mm_stream_si128((__m128i *)(dst + offset), pixels);
		}
		_mm_sfence();
		index = next;
	}
	check_video(wait_flip(), "wait for flip");
	check_video(sceVideoOutSubmitFlip(handle, index, ORBIS_VIDEO_OUT_FLIP_VSYNC,
		++flip_number), "submit flip");
	submitted = index;
	flip_pending = true;
	frame_ready = false;
}

void platform_set_swap_interval(int interval)
{
	(void)interval;
}
