#include "audio.h"
#include "platform.h"
#include "sce.h"

enum {
	AUDIO_RATE = 48000,
	AUDIO_FRAMES = 256,
	AUDIO_S16_STEREO = 1
};

static int port = -1;
static unsigned sample_rate;
static unsigned phase;
static unsigned pending;
static _Alignas(64) int16_t samples[AUDIO_FRAMES * 2];

void rb_audio_init(int frequency)
{
	if (frequency <= 0)
		return;

	int result = sceAudioOutInit();
	if (result != 0 && (uint32_t)result != 0x8026000e) {
		platform_debug("Could not initialize AudioOut");
		return;
	}

	sample_rate = (unsigned)frequency;
	phase = pending = 0;
	port = sceAudioOutOpen(PS5_SYSTEM_USER, 0, 0, AUDIO_FRAMES, AUDIO_RATE, AUDIO_S16_STEREO);
	if (port < 0)
		platform_debug("Could not open AudioOut");
}

void rb_audio_deinit(void)
{
	if (port >= 0)
		sceAudioOutClose(port);
	port = -1;
}

void rb_audio_sample(int16_t left, int16_t right)
{
	if (port < 0)
		return;

	phase += AUDIO_RATE;
	while (phase >= sample_rate) {
		phase -= sample_rate;
		samples[pending * 2] = left;
		samples[pending * 2 + 1] = right;
		if (++pending == AUDIO_FRAMES) {
			pending = 0;
			if (sceAudioOutOutput(port, samples) < 0) {
				platform_debug("AudioOut output failed");
				rb_audio_deinit();
				return;
			}
		}
	}
}

size_t rb_audio_sample_batch(const int16_t *data, size_t frames)
{
	for (size_t i = 0; i < frames; i++)
		rb_audio_sample(data[i * 2], data[i * 2 + 1]);
	return frames;
}
