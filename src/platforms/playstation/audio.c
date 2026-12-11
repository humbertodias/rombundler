#include <pthread.h>
#include <stdatomic.h>
#include <string.h>

#include "audio.h"
#include "platform.h"
#ifdef ROMBUNDLER_PS4
#include <orbis/AudioOut.h>
#include <orbis/libkernel.h>
#else
#include "../ps5/sce.h"
#endif

enum {
	AUDIO_RATE = 48000,
	AUDIO_FRAMES = 256,
	AUDIO_QUEUE_FRAMES = 4096,
	AUDIO_PREROLL = 3 * AUDIO_FRAMES,
	AUDIO_S16_STEREO = 1
};

typedef struct {
	int16_t left, right;
} stereo_sample;

static int port = -1;
static pthread_t audio_thread;
static bool thread_started;
static atomic_bool running;
static atomic_uint read_frame, write_frame;
static atomic_uint underruns, dropped_frames;
static stereo_sample queue[AUDIO_QUEUE_FRAMES];
static unsigned sample_rate;
static unsigned phase;
static stereo_sample previous;
static bool have_previous;

static void *audio_worker(void *unused)
{
	(void)unused;
	_Alignas(64) stereo_sample samples[AUDIO_FRAMES];
	bool primed = false;

	while (atomic_load_explicit(&running, memory_order_acquire)) {
		unsigned read = atomic_load_explicit(&read_frame, memory_order_relaxed);
		unsigned available = atomic_load_explicit(&write_frame, memory_order_acquire) - read;
		if (!primed && available >= AUDIO_PREROLL)
			primed = true;

		unsigned count = primed ? available : 0;
		if (count > AUDIO_FRAMES)
			count = AUDIO_FRAMES;
		if (count) {
			unsigned offset = read % AUDIO_QUEUE_FRAMES;
			unsigned first = AUDIO_QUEUE_FRAMES - offset;
			if (first > count)
				first = count;
			memcpy(samples, queue + offset, first * sizeof(*samples));
			memcpy(samples + first, queue, (count - first) * sizeof(*samples));
			atomic_store_explicit(&read_frame, read + count, memory_order_release);
		}
		if (count < AUDIO_FRAMES) {
			memset(samples + count, 0, (AUDIO_FRAMES - count) * sizeof(*samples));
			if (primed)
				atomic_fetch_add_explicit(&underruns, 1, memory_order_relaxed);
		}

		/* AudioOut may wait for the device. Keep that wait off the game thread. */
		if (sceAudioOutOutput(port, samples) < 0) {
			platform_debug("AudioOut output failed");
			atomic_store_explicit(&running, false, memory_order_release);
			break;
		}
	}
	return NULL;
}

void rb_audio_init(int frequency)
{
	if (frequency <= 0)
		return;

	int result = sceAudioOutInit();
	if (result != 0 && (uint32_t)result != 0x8026000e) {
		platform_debug("Could not initialize AudioOut");
		return;
	}

#ifdef ROMBUNDLER_PS4
	port = sceAudioOutOpen(ORBIS_USER_SERVICE_USER_ID_SYSTEM, ORBIS_AUDIO_OUT_PORT_TYPE_MAIN,
		0, AUDIO_FRAMES, AUDIO_RATE, ORBIS_AUDIO_OUT_PARAM_FORMAT_S16_STEREO);
#else
	port = sceAudioOutOpen(PS5_SYSTEM_USER, 0, 0, AUDIO_FRAMES, AUDIO_RATE, AUDIO_S16_STEREO);
#endif
	if (port < 0) {
		platform_debug("Could not open AudioOut");
		return;
	}

	sample_rate = (unsigned)frequency;
	phase = 0;
	have_previous = false;
	atomic_store_explicit(&read_frame, 0, memory_order_relaxed);
	atomic_store_explicit(&write_frame, 0, memory_order_relaxed);
	atomic_store_explicit(&underruns, 0, memory_order_relaxed);
	atomic_store_explicit(&dropped_frames, 0, memory_order_relaxed);
	atomic_store_explicit(&running, true, memory_order_release);
#ifdef ROMBUNDLER_PS4
	int32_t volume[] = {32768, 32768};
	sceAudioOutSetVolume(port, 3, volume);
	result = scePthreadCreate(&audio_thread, NULL, audio_worker, NULL, "rombundler-audio");
#else
	result = pthread_create(&audio_thread, NULL, audio_worker, NULL);
#endif
	if (result != 0) {
		platform_debug("Could not start the AudioOut thread");
		rb_audio_deinit();
		return;
	}
	thread_started = true;

	char message[80];
	snprintf(message, sizeof(message), "AudioOut worker: %u Hz core, %u Hz device",
		sample_rate, AUDIO_RATE);
	platform_debug(message);
}

void rb_audio_deinit(void)
{
	atomic_store_explicit(&running, false, memory_order_release);
	if (thread_started) {
#ifdef ROMBUNDLER_PS4
		scePthreadJoin(audio_thread, NULL);
#else
		pthread_join(audio_thread, NULL);
#endif
		thread_started = false;
	}
	if (port >= 0)
		sceAudioOutClose(port);
	port = -1;
}

void playstation_audio_stats(unsigned *underrun_count, unsigned *dropped_count)
{
	*underrun_count = atomic_load_explicit(&underruns, memory_order_relaxed);
	*dropped_count = atomic_load_explicit(&dropped_frames, memory_order_relaxed);
}

static int16_t interpolate(int16_t before, int16_t after, int32_t fraction)
{
	return (int16_t)((before * (AUDIO_RATE - fraction) + after * fraction) / AUDIO_RATE);
}

static void queue_sample(unsigned *write, unsigned read, stereo_sample sample, unsigned *dropped)
{
	if (*write - read == AUDIO_QUEUE_FRAMES) {
		++*dropped;
		return;
	}
	queue[*write % AUDIO_QUEUE_FRAMES] = sample;
	++*write;
}

void rb_audio_sample(int16_t left, int16_t right)
{
	const int16_t data[] = {left, right};
	rb_audio_sample_batch(data, 1);
}

size_t rb_audio_sample_batch(const int16_t *data, size_t frames)
{
	if (!atomic_load_explicit(&running, memory_order_acquire))
		return frames;

	unsigned write = atomic_load_explicit(&write_frame, memory_order_relaxed);
	unsigned read = atomic_load_explicit(&read_frame, memory_order_acquire);
	unsigned dropped = 0;

	for (size_t i = 0; i < frames; i++) {
		stereo_sample current = {data[i * 2], data[i * 2 + 1]};
		if (sample_rate == AUDIO_RATE) {
			queue_sample(&write, read, current, &dropped);
		} else if (!have_previous) {
			previous = current;
			have_previous = true;
		} else {
			while (phase < AUDIO_RATE) {
				stereo_sample output = {
					interpolate(previous.left, current.left, (int32_t)phase),
					interpolate(previous.right, current.right, (int32_t)phase)
				};
				queue_sample(&write, read, output, &dropped);
				phase += sample_rate;
			}
			phase -= AUDIO_RATE;
			previous = current;
		}
	}

	atomic_store_explicit(&write_frame, write, memory_order_release);
	if (dropped)
		atomic_fetch_add_explicit(&dropped_frames, dropped, memory_order_relaxed);
	return frames;
}
