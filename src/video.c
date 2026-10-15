#include <stdio.h>
#include <stdlib.h>
#include <stdbool.h>
#include <assert.h>
#include <string.h>
#include <stdint.h>
#include <math.h>

#if defined(__aarch64__)
#include <arm_neon.h>
#endif

#include <glad/glad.h>

#include "libretro.h"
#include "config.h"
#include "utils.h"
#include "shaders.h"
#include "platform.h"

#ifdef __APPLE__
#define glGenVertexArrays glGenVertexArraysAPPLE
#define glBindVertexArray glBindVertexArrayAPPLE
#define glDeleteVertexArrays glDeleteVertexArraysAPPLE
#define glBindFramebuffer glBindFramebufferEXT
#define glGenFramebuffers glGenFramebuffersEXT
#define glGenRenderbuffers glGenRenderbuffersEXT
#define glBindRenderbuffer glBindRenderbufferEXT
#define glFramebufferTexture2D glFramebufferTexture2DEXT
#define glCheckFramebufferStatus glCheckFramebufferStatusEXT
#define glRenderbufferStorage glRenderbufferStorageEXT
#define glFramebufferRenderbuffer glFramebufferRenderbufferEXT
#define GL_FRAMEBUFFER GL_FRAMEBUFFER_EXT
#define GL_COLOR_ATTACHMENT0 GL_COLOR_ATTACHMENT0_EXT
#define GL_RENDERBUFFER GL_RENDERBUFFER_EXT
#define GL_FRAMEBUFFER_COMPLETE GL_FRAMEBUFFER_COMPLETE_EXT
#define GL_DEPTH_ATTACHMENT GL_DEPTH_ATTACHMENT_EXT
#define GL_STENCIL_ATTACHMENT GL_STENCIL_ATTACHMENT_EXT
#define GL_DEPTH24_STENCIL8 GL_DEPTH24_STENCIL8_EXT
#endif

extern config g_cfg;

static struct {
	GLuint tex_id;
	GLuint fbo_id;
	GLuint rbo_id;

	GLuint pitch;
	GLint tex_w, tex_h;
	GLint gl_w, gl_h;
	GLuint clip_w, clip_h;
	float aspect_ratio;
	unsigned rot;

	GLuint pixfmt;
	GLuint pixtype;
	GLuint bpp;

	float quad[16];

	struct retro_hw_render_callback hw;
} video = {0};

static struct {
	GLuint vao;
	GLuint vbo;
	GLuint program;

	GLint i_pos;
	GLint i_coord;
	GLint u_tex;
	GLint u_tex_size;
	GLint u_mvp;
} shader = {0};

static GLuint compile_shader(unsigned type, unsigned count, const char **strings)
{
	GLuint shader;
	GLint status;
	const char *kind = type == GL_VERTEX_SHADER ? "vertex" : "fragment";

	shader = glCreateShader(type);
	glShaderSource(shader, count, strings, NULL);
	glCompileShader(shader);

	glGetShaderiv(shader, GL_COMPILE_STATUS, &status);

	if (status == GL_FALSE) {
		char buffer[4096];
		glGetShaderInfoLog(shader, sizeof(buffer), NULL, buffer);
		die("Failed to compile %s shader: %s", kind, buffer);
	}

	return shader;
}

static void ortho2d(float m[4][4], float left, float right, float bottom, float top)
{
	m[0][0] = 1; m[0][1] = 0; m[0][2] = 0; m[0][3] = 0;
	m[1][0] = 0; m[1][1] = 1; m[1][2] = 0; m[1][3] = 0;
	m[2][0] = 0; m[2][1] = 0; m[2][2] = 1; m[2][3] = 0;
	m[3][0] = 0; m[3][1] = 0; m[3][2] = 0; m[3][3] = 1;

	m[0][0] = 2.0f / (right - left);
	m[1][1] = 2.0f / (top - bottom);
	m[2][2] = -1.0f;
	m[3][0] = -(right + left) / (right - left);
	m[3][1] = -(top + bottom) / (top - bottom);
}

static void rotate_uv(float va[16], unsigned rot) {
	switch (rot) {
	case 1: // 90 degrees
		va[2] = 0;
		va[3] = 0;
		va[6] = 1;
		va[7] = 0;
		va[10] = 0;
		va[11] = 1;
		va[14] = 1;
		va[15] = 1;
		break;
	case 2: // 180 degrees
		va[2] = 1;
		va[3] = 0;
		va[6] = 1;
		va[7] = 1;
		va[10] = 0;
		va[11] = 0;
		va[14] = 0;
		va[15] = 1;
		break;
	case 3: // 270 degrees
		va[2] = 1;
		va[3] = 1;
		va[6] = 0;
		va[7] = 1;
		va[10] = 1;
		va[11] = 0;
		va[14] = 0;
		va[15] = 0;
		break;
	}
}

static void core_ratio_viewport()
{
	int fbw = 0, fbh = 0;
	platform_get_framebuffer_size(&fbw, &fbh);

	float ffbw = (float)fbw;
	float ffbh = (float)fbh;

	if (video.aspect_ratio == 0)
		video.aspect_ratio = ffbw / ffbh;

	float h = ffbh;
	float w = ffbh * video.aspect_ratio;
	if (w > ffbw)
	{
		h = ffbw / video.aspect_ratio;
		w = ffbw;
	}
#ifdef VITA
	/* 640x480 fitted to 960x544 is about 1.13x. Nearest filtering then
	 * doubles some columns and not others, so the picture looks warped.
	 * An integer multiple keeps every source pixel the same size. */
	if (video.clip_w && video.clip_h) {
		int scale = (int)(w / (float)video.clip_w);
		if (scale < 1)
			scale = 1;
		w = (float)video.clip_w * scale;
		h = (float)video.clip_h * scale;
	}
#endif

	float x = (ffbw - w) / 2.0;
	float y = (ffbh - h) / 2.0;

	float x1 = x;
	float x2 = x;
	float x3 = x + w;
	float x4 = x + w;
	float y1 = fbh - (y + h);
	float y2 = fbh - y;
	float y3 = fbh - (y + h);
	float y4 = fbh - y;

	float vertex_data[] = {
		//  X, Y, U, V
		x1/ffbw*2 - 1, y1/ffbh*2 - 1, 0, 1, // left-bottom
		x2/ffbw*2 - 1, y2/ffbh*2 - 1, 0, 0, // left-top
		x3/ffbw*2 - 1, y3/ffbh*2 - 1, 1, 1, // right-bottom
		x4/ffbw*2 - 1, y4/ffbh*2 - 1, 1, 0, // right-top
	};

	rotate_uv(vertex_data, video.rot);
	memcpy(video.quad, vertex_data, sizeof(video.quad));

	if (!shader.vao)
		return;

	glBindVertexArray(shader.vao);

	glBindBuffer(GL_ARRAY_BUFFER, shader.vbo);
	glBufferData(GL_ARRAY_BUFFER, sizeof(vertex_data), vertex_data, GL_STATIC_DRAW);

	glEnableVertexAttribArray(shader.i_pos);
	glEnableVertexAttribArray(shader.i_coord);
	glVertexAttribPointer(shader.i_pos, 2, GL_FLOAT, GL_FALSE, sizeof(float)*4, 0);
	glVertexAttribPointer(shader.i_coord, 2, GL_FLOAT, GL_FALSE, sizeof(float)*4, (void*)(2 * sizeof(float)));

	glBindVertexArray(0);
	glBindBuffer(GL_ARRAY_BUFFER, 0);
}

void rot2d(float m[4][4], float a)
{
	float c = cos(a);
	float s = sin(a);

	m[0][0] =  c;
	m[0][1] =  s;
	m[1][0] = -s;
	m[1][1] =  c;
}

static void init_shaders()
{
	GLuint vshader = compile_shader(GL_VERTEX_SHADER, 1, &vshader_default_src);
	GLuint fshader = 0;
	if (strcmp(g_cfg.shader, "zfast-crt") == 0)
		fshader = compile_shader(GL_FRAGMENT_SHADER, 1, &fshader_zfastcrt_src);
	else if (strcmp(g_cfg.shader, "zfast-lcd") == 0)
		fshader = compile_shader(GL_FRAGMENT_SHADER, 1, &fshader_zfastlcd_src);
	else
		fshader = compile_shader(GL_FRAGMENT_SHADER, 1, &fshader_default_src);
	GLuint program = glCreateProgram();

	assert(program);

	glAttachShader(program, vshader);
	glAttachShader(program, fshader);
	glLinkProgram(program);

	glDeleteShader(vshader);
	glDeleteShader(fshader);

	glValidateProgram(program);

	GLint status;
	glGetProgramiv(program, GL_LINK_STATUS, &status);

	if (status == GL_FALSE)
	{
		char buffer[4096];
		glGetProgramInfoLog(program, sizeof(buffer), NULL, buffer);
		die("Failed to link shader program: %s", buffer);
	}

	shader.program    = program;
	shader.i_pos      = glGetAttribLocation(program,  "i_pos");
	shader.i_coord    = glGetAttribLocation(program,  "i_coord");
	shader.u_tex      = glGetUniformLocation(program, "u_tex");
	shader.u_tex_size = glGetUniformLocation(program, "u_tex_size");
	shader.u_mvp      = glGetUniformLocation(program, "u_mvp");

	glGenVertexArrays(1, &shader.vao);
	glGenBuffers(1, &shader.vbo);

	glUseProgram(shader.program);

	glUniform1i(shader.u_tex, 0);

	float m[4][4];
	if (video.hw.bottom_left_origin)
		ortho2d(m, -1, 1, 1, -1);
	else
		ortho2d(m, -1, 1, -1, 1);

	glUniformMatrix4fv(shader.u_mvp, 1, GL_FALSE, (float*)m);

	glUseProgram(0);
}

void video_set_rotation(unsigned rot)
{
	video.rot = rot % 4;
}

void create_window(int width, int height)
{
	static int gl_ready;

	platform_create_window(width, height, g_cfg.title, g_cfg.fullscreen,
		g_cfg.hide_cursor, video.hw.context_type, video.hw.version_major, video.hw.version_minor);
	if (gl_ready)
		return;

	if (!gladLoadGLLoader((GLADloadproc)platform_get_proc_address))
		die("Failed to initialize OpenGL functions");
	if (!platform_gl_entry_points_ok())
		die("Failed to initialize OpenGL functions");
	if (platform_use_glsl_shaders())
		init_shaders();

	/* Interval 1 waits on a vsync the console has not started yet, so the
	 * first swap never returns and the panel stays black. */
	platform_set_swap_interval(0);

	if (platform_gl_enable_texture_2d())
		glEnable(GL_TEXTURE_2D);
	gl_ready = 1;
	glClearColor(0.08f, 0.09f, 0.12f, 1.f);
	glClear(GL_COLOR_BUFFER_BIT);
	platform_swap_buffers();
	platform_debug("window");
}

void video_should_close(int v)
{
	if (!platform_window_ready())
		return;
	platform_set_should_close(v != 0);
}

static GLenum tex_internal_format(void)
{
	if (platform_gles()) {
		/* WebGL2 prefers sized formats; RGB+UNSIGNED_SHORT_5_6_5 with unsized
		 * RGB can fail and leave a black framebuffer after Genesis sets RGB565. */
		if (video.pixfmt == GL_UNSIGNED_SHORT_5_6_5)
			return GL_RGB565;
		if (video.pixfmt == GL_UNSIGNED_SHORT_5_5_5_1)
			return GL_RGB5_A1;
		return video.pixtype == GL_RGB ? GL_RGB : GL_RGBA;
	}
	/* Core profile has no RGB565 texture. Mesa on the console rejects it and
	 * the sampled frame is black. Ryujinx accepts the format. */
	return GL_RGBA8;
}

static int software_rgba_upload(void)
{
	return !platform_gl_packed_uploads() &&
		(video.pixfmt == GL_UNSIGNED_SHORT_5_6_5 ||
		 video.pixfmt == GL_UNSIGNED_SHORT_5_5_5_1);
}

static unsigned char *expand_to_rgba(const void *data, unsigned width,
	unsigned height, size_t pitch)
{
	static unsigned char *dst;
	static size_t dst_cap;
	size_t need = (size_t)width * height * 4u;
	const unsigned char *src = data;
	unsigned y, x;
	int is565 = video.pixfmt == GL_UNSIGNED_SHORT_5_6_5;

	if (!width || !height || pitch < (size_t)width * 2u)
		return NULL;
	if (need > dst_cap) {
		free(dst);
		dst = malloc(need);
		dst_cap = dst ? need : 0;
	}
	if (!dst)
		return NULL;
	for (y = 0; y < height; y++) {
		const unsigned char *row = src + (size_t)y * pitch;
		unsigned char *out = dst + (size_t)y * width * 4u;

#if defined(__aarch64__)
		if (is565) {
			const uint16_t *pix = (const uint16_t *)row;
			unsigned n = 0;

			for (; n + 8 <= width; n += 8) {
				uint16x8_t p = vld1q_u16(pix + n);
				uint16x8_t r5 = vshrq_n_u16(p, 11);
				uint16x8_t g6 = vandq_u16(vshrq_n_u16(p, 5), vdupq_n_u16(63));
				uint16x8_t b5 = vandq_u16(p, vdupq_n_u16(31));
				uint8x8x4_t px;

				px.val[0] = vmovn_u16(vorrq_u16(vshlq_n_u16(r5, 3), vshrq_n_u16(r5, 2)));
				px.val[1] = vmovn_u16(vorrq_u16(vshlq_n_u16(g6, 2), vshrq_n_u16(g6, 4)));
				px.val[2] = vmovn_u16(vorrq_u16(vshlq_n_u16(b5, 3), vshrq_n_u16(b5, 2)));
				px.val[3] = vdup_n_u8(255);
				vst4_u8(out + n * 4u, px);
			}
			x = n;
		} else {
			x = 0;
		}
#else
		x = 0;
#endif
		out += x * 4u;
		for (; x < width; x++) {
			unsigned p = (unsigned)row[x * 2u] | ((unsigned)row[x * 2u + 1] << 8);
			unsigned r, g, b;

			if (is565) {
				r = (p >> 11) & 31u;
				g = (p >> 5) & 63u;
				b = p & 31u;
				out[0] = (unsigned char)((r << 3) | (r >> 2));
				out[1] = (unsigned char)((g << 2) | (g >> 4));
				out[2] = (unsigned char)((b << 3) | (b >> 2));
			} else {
				r = (p >> 10) & 31u;
				g = (p >> 5) & 31u;
				b = p & 31u;
				out[0] = (unsigned char)((r << 3) | (r >> 2));
				out[1] = (unsigned char)((g << 3) | (g >> 2));
				out[2] = (unsigned char)((b << 3) | (b >> 2));
			}
			out[3] = 255;
			out += 4;
		}
	}
	return dst;
}

static void init_framebuffer(int width, int height)
{
	glGenFramebuffers(1, &video.fbo_id);
	glBindFramebuffer(GL_FRAMEBUFFER, video.fbo_id);

	glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, video.tex_id, 0);

	if (video.hw.depth && video.hw.stencil)
	{
		glGenRenderbuffers(1, &video.rbo_id);
		glBindRenderbuffer(GL_RENDERBUFFER, video.rbo_id);
		glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, width, height);

		glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, video.rbo_id);
	}
	else if (video.hw.depth)
	{
		glGenRenderbuffers(1, &video.rbo_id);
		glBindRenderbuffer(GL_RENDERBUFFER, video.rbo_id);
		glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, width, height);

		glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, video.rbo_id);
	}

	if (video.hw.depth || video.hw.stencil)
		glBindRenderbuffer(GL_RENDERBUFFER, 0);

	assert(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);

	glClearColor(0, 0, 0, 1);
	glClear(GL_COLOR_BUFFER_BIT);

	glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

uintptr_t video_get_current_framebuffer()
{
	return video.fbo_id;
}

void video_set_hw(struct retro_hw_render_callback hw)
{
	video.hw = hw;
}

static void noop(void) {}

void video_configure(const struct retro_game_geometry *geom)
{
	video.hw.version_major   = 2;
	video.hw.version_minor   = 1;
	video.hw.context_type    = RETRO_HW_CONTEXT_OPENGL;
	/* Keep the CPU frame. The core's context_reset switches the session to
	 * the GPU rasterizer, which tears sprites on this GL and leaves the
	 * panel black when that rasterizer has nowhere to draw. */
	if (platform_use_glsl_shaders()) {
		video.hw.context_reset   = noop;
		video.hw.context_destroy = noop;
	} else {
		video.hw.context_reset   = NULL;
		video.hw.context_destroy = NULL;
	}

	create_window(g_cfg.window_width, g_cfg.window_height);

	video.tex_id = 0;

	if (!video.pixfmt)
	{
		if (platform_gles()) {
			video.pixfmt = GL_UNSIGNED_SHORT_5_6_5;
			video.pixtype = GL_RGB;
		} else {
			video.pixfmt = GL_UNSIGNED_SHORT_5_5_5_1;
			video.pixtype = GL_BGRA;
		}
		video.bpp = 2;
	}

	glGenTextures(1, &video.tex_id);

	if (!video.tex_id)
		die("Failed to create the video texture");

	glBindTexture(GL_TEXTURE_2D, video.tex_id);

	int filter = GL_NEAREST;
	if (strcmp(g_cfg.filter, "linear") == 0)
		filter = GL_LINEAR;

	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filter);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filter);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

	if (software_rgba_upload())
		glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, geom->max_width, geom->max_height, 0,
			GL_RGBA, GL_UNSIGNED_BYTE, NULL);
	else
		glTexImage2D(GL_TEXTURE_2D, 0, tex_internal_format(), geom->max_width, geom->max_height, 0,
			video.pixtype, video.pixfmt, NULL);
	video.gl_w = geom->max_width;
	video.gl_h = geom->max_height;
	if (platform_use_fbo())
		init_framebuffer(geom->max_width, geom->max_height);

	video.tex_w = geom->max_width;
	video.tex_h = geom->max_height;
	video.clip_w = geom->base_width;
	video.clip_h = geom->base_height;
	video.pitch = geom->base_width * video.bpp;
	video.aspect_ratio = g_cfg.aspect_ratio ? g_cfg.aspect_ratio : geom->aspect_ratio;
	if (!video.clip_w)
		video.clip_w = video.tex_w;
	if (!video.clip_h)
		video.clip_h = video.tex_h;

	core_ratio_viewport();
	if (video.hw.context_reset)
		video.hw.context_reset();
}

void video_set_geometry(const struct retro_game_geometry *geom)
{
	video.tex_w = geom->max_width;
	video.tex_h = geom->max_height;
	video.clip_w = geom->base_width;
	video.clip_h = geom->base_height;
	video.aspect_ratio = g_cfg.aspect_ratio ? g_cfg.aspect_ratio : geom->aspect_ratio;

	if (!video.clip_w)
		video.clip_w = video.tex_w;
	if (!video.clip_h)
		video.clip_h = video.tex_h;

	printf("Set geom %dx%d\n", video.clip_w, video.clip_h);
}

bool video_set_pixel_format(unsigned format)
{
	if (video.tex_id)
		die("Tried to change pixel format after initialization.");

	switch (format) {
		case RETRO_PIXEL_FORMAT_0RGB1555:
			video.pixfmt = GL_UNSIGNED_SHORT_5_5_5_1;
			video.pixtype = platform_gles() ? GL_RGBA : GL_BGRA;
			video.bpp = sizeof(uint16_t);
			break;
		case RETRO_PIXEL_FORMAT_XRGB8888:
			if (platform_gles()) {
				video.pixfmt = GL_UNSIGNED_BYTE;
				video.pixtype = GL_RGBA;
			} else {
				video.pixfmt = GL_UNSIGNED_INT_8_8_8_8_REV;
				video.pixtype = GL_BGRA;
			}
			video.bpp = sizeof(uint32_t);
			break;
		case RETRO_PIXEL_FORMAT_RGB565:
			video.pixfmt  = GL_UNSIGNED_SHORT_5_6_5;
			video.pixtype = GL_RGB;
			video.bpp = sizeof(uint16_t);
			break;
		default:
			die("Unknown pixel type %u", format);
	}

	return true;
}

void video_refresh(const void *data, unsigned width, unsigned height, size_t pitch)
{
	video.clip_h = height;
	video.clip_w = width;
	video.pitch = pitch;
	if (!video.clip_w)
		video.clip_w = video.tex_w;
	if (!video.clip_h)
		video.clip_h = video.tex_h;

	core_ratio_viewport();

	if (platform_use_fbo())
		glBindFramebuffer(GL_FRAMEBUFFER, 0);
	glBindTexture(GL_TEXTURE_2D, video.tex_id);
	if (platform_unpack_row_length())
		glPixelStorei(GL_UNPACK_ROW_LENGTH, video.pitch / video.bpp);

	if (shader.program) {
		glUseProgram(shader.program);
		glUniform2f(shader.u_tex_size, width, height);
	}

	if (data && data != RETRO_HW_FRAME_BUFFER_VALID) {
		const void *pixels = data;
		GLenum internal = tex_internal_format();
		GLenum format = video.pixtype;
		GLenum type = video.pixfmt;
		static unsigned char *tight;
		static size_t tight_sz;
		unsigned row_bytes = width * (unsigned)video.bpp;

		if (software_rgba_upload()) {
			pixels = expand_to_rgba(data, width, height, pitch);
			internal = GL_RGBA8;
			format = GL_RGBA;
			type = GL_UNSIGNED_BYTE;
			if (platform_unpack_row_length())
				glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
		} else if (!platform_unpack_row_length() && pitch != row_bytes) {
			size_t need = (size_t)row_bytes * height;
			unsigned y;

			if (need > tight_sz) {
				free(tight);
				tight = malloc(need);
				tight_sz = need;
			}
			if (tight) {
				const unsigned char *src = data;
				for (y = 0; y < height; y++)
					memcpy(tight + (size_t)y * row_bytes, src + (size_t)y * pitch, row_bytes);
				pixels = tight;
			} else {
				pixels = NULL;
			}
		}
		if (pixels) {
			/* glTexImage2D reallocates the texture. After the first frame of
			 * this size, replace the pixels in place. */
			if (video.gl_w == (GLint)width && video.gl_h == (GLint)height)
				glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, (int)width, (int)height,
					format, type, pixels);
			else {
				glTexImage2D(GL_TEXTURE_2D, 0, internal, (int)width, (int)height, 0,
					format, type, pixels);
				video.gl_w = (GLint)width;
				video.gl_h = (GLint)height;
			}
		}
	}

	if (shader.program)
		glUseProgram(0);
}

void video_render()
{
	glClearColor(0, 0, 0, 1);
	glClear(GL_COLOR_BUFFER_BIT);

	int fbw = 0, fbh = 0;
	platform_get_framebuffer_size(&fbw, &fbh);
	glViewport(0, 0, fbw, fbh);

	core_ratio_viewport();

	glBindTexture(GL_TEXTURE_2D, video.tex_id);

	if (shader.program) {
		glUseProgram(shader.program);
		glActiveTexture(GL_TEXTURE0);
		glBindVertexArray(shader.vao);
		glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
		glBindVertexArray(0);
		glUseProgram(0);
	} else {
		platform_draw_immediate_quad(video.quad);
	}
}

void video_deinit()
{
	if (video.fbo_id)
		glDeleteFramebuffers(1, &video.fbo_id);

	if (video.tex_id)
		glDeleteTextures(1, &video.tex_id);

	if (shader.vao)
		glDeleteVertexArrays(1, &shader.vao);

	if (shader.vbo)
		glDeleteBuffers(1, &shader.vbo);

	if (shader.program)
		glDeleteProgram(shader.program);

	platform_destroy_window();
}
