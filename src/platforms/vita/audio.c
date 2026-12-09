#include <pthread.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>

#include <psp2/audioout.h>
#include <psp2/kernel/threadmgr.h>

#include "audio.h"

/* The speaker wants a block that is a multiple of 64. The core delivers
 * 44100 Hz. Playing that block from the game thread made sceAudioOutOutput
 * wait out the whole grain, so the music dragged behind the picture, and the
 * old resampler kept only the first slice of each chunk, which is the noise. */
#define OUT_FRAMES 256
#define IN_CAP 8192

static struct {
	int rate;
	int out_rate;
	int port;
	int16_t in[IN_CAP * 2];
	size_t in_read;
	size_t in_frames;
	uint32_t acc;
	int16_t out[OUT_FRAMES * 2] __attribute__((aligned(64)));
	bool ready;
} vita_audio;

static pthread_mutex_t audio_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t audio_cv = PTHREAD_COND_INITIALIZER;
static pthread_t audio_thr;
static int audio_started;
static int audio_stop;
static int audio_failed;

static size_t frames_needed(void)
{
	uint64_t num;
	size_t need;

	num = (uint64_t)vita_audio.acc +
		(uint64_t)OUT_FRAMES * (uint64_t)vita_audio.rate;
	need = (size_t)(num / (uint64_t)vita_audio.out_rate);
	return need ? need : 1;
}

/* One output block. Every input frame is consumed in order; a 44100 stream
 * opened at 48000 repeats a sample now and then instead of skipping a run. */
static void consume_block(void)
{
	size_t idx = vita_audio.in_read;
	uint32_t acc = vita_audio.acc;
	size_t i;

	for (i = 0; i < OUT_FRAMES; i++) {
		vita_audio.out[i * 2] = vita_audio.in[idx * 2];
		vita_audio.out[i * 2 + 1] = vita_audio.in[idx * 2 + 1];
		acc += (uint32_t)vita_audio.rate;
		while (acc >= (uint32_t)vita_audio.out_rate && vita_audio.in_frames) {
			acc -= (uint32_t)vita_audio.out_rate;
			if (++idx >= IN_CAP)
				idx = 0;
			vita_audio.in_frames--;
		}
	}
	vita_audio.in_read = idx;
	vita_audio.acc = acc;
}

static int open_port(int rate)
{
	int port = sceAudioOutOpenPort(SCE_AUDIO_OUT_PORT_TYPE_MAIN, OUT_FRAMES,
		rate, SCE_AUDIO_OUT_MODE_STEREO);

	if (port >= 0) {
		vita_audio.out_rate = rate;
		return port;
	}
	port = sceAudioOutOpenPort(SCE_AUDIO_OUT_PORT_TYPE_MAIN, OUT_FRAMES,
		48000, SCE_AUDIO_OUT_MODE_STEREO);
	if (port >= 0)
		vita_audio.out_rate = 48000;
	return port;
}

static void *audio_main(void *arg)
{
	int vols[2];
	int port;

	(void)arg;
	sceKernelChangeThreadPriority(0, 60);
	port = open_port(vita_audio.rate > 0 ? vita_audio.rate : 44100);
	pthread_mutex_lock(&audio_mu);
	if (port < 0) {
		audio_failed = 1;
		pthread_cond_broadcast(&audio_cv);
		pthread_mutex_unlock(&audio_mu);
		return NULL;
	}
	vita_audio.port = port;
	vols[0] = SCE_AUDIO_VOLUME_0DB;
	vols[1] = SCE_AUDIO_VOLUME_0DB;
	sceAudioOutSetVolume(port,
		SCE_AUDIO_VOLUME_FLAG_L_CH | SCE_AUDIO_VOLUME_FLAG_R_CH, vols);
	vita_audio.ready = true;
	pthread_cond_broadcast(&audio_cv);
	for (;;) {
		while (!audio_stop && vita_audio.in_frames < frames_needed())
			pthread_cond_wait(&audio_cv, &audio_mu);
		if (audio_stop && vita_audio.in_frames < frames_needed())
			break;
		consume_block();
		pthread_mutex_unlock(&audio_mu);
		sceAudioOutOutput(port, vita_audio.out);
		pthread_mutex_lock(&audio_mu);
	}
	vita_audio.ready = false;
	pthread_mutex_unlock(&audio_mu);
	sceAudioOutReleasePort(port);
	return NULL;
}

void rb_audio_init(int rate)
{
	pthread_attr_t attr;

	memset(&vita_audio, 0, sizeof(vita_audio));
	vita_audio.rate = rate > 0 ? rate : 44100;
	vita_audio.out_rate = 48000;
	audio_stop = 0;
	audio_failed = 0;
	pthread_attr_init(&attr);
	pthread_attr_setstacksize(&attr, 128 * 1024);
	if (pthread_create(&audio_thr, &attr, audio_main, NULL) != 0) {
		pthread_attr_destroy(&attr);
		return;
	}
	pthread_attr_destroy(&attr);
	audio_started = 1;
	pthread_mutex_lock(&audio_mu);
	while (!vita_audio.ready && !audio_failed)
		pthread_cond_wait(&audio_cv, &audio_mu);
	pthread_mutex_unlock(&audio_mu);
}

static size_t audio_write(const int16_t *samples, size_t frames)
{
	if (!vita_audio.ready || !samples || !frames)
		return frames;

	pthread_mutex_lock(&audio_mu);
	while (frames) {
		size_t space = IN_CAP - vita_audio.in_frames;
		size_t at;
		size_t n;
		size_t first;

		if (!space)
			break;
		n = frames < space ? frames : space;
		at = vita_audio.in_read + vita_audio.in_frames;
		if (at >= IN_CAP)
			at -= IN_CAP;
		first = n;
		if (at + first > IN_CAP)
			first = IN_CAP - at;
		memcpy(vita_audio.in + at * 2, samples, first * 4);
		if (n > first)
			memcpy(vita_audio.in, samples + first * 2, (n - first) * 4);
		vita_audio.in_frames += n;
		samples += n * 2;
		frames -= n;
	}
	pthread_cond_signal(&audio_cv);
	pthread_mutex_unlock(&audio_mu);
	return frames ? 0 : 1;
}

void rb_audio_deinit(void)
{
	if (!audio_started)
		return;
	pthread_mutex_lock(&audio_mu);
	audio_stop = 1;
	pthread_cond_signal(&audio_cv);
	pthread_mutex_unlock(&audio_mu);
	pthread_join(audio_thr, NULL);
	audio_started = 0;
	memset(&vita_audio, 0, sizeof(vita_audio));
}

void rb_audio_sample(int16_t left, int16_t right)
{
	int16_t buf[2] = { left, right };

	audio_write(buf, 1);
}

size_t rb_audio_sample_batch(const int16_t *data, size_t frames)
{
	audio_write(data, frames);
	return frames;
}
