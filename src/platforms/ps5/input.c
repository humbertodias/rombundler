#include "config.h"
#include "input.h"
#include "platform.h"
#include "sce.h"

extern config g_cfg;

static int pad = -1;
static const Ps5PadData neutral = {.left_x = 128, .left_y = 128, .right_x = 128, .right_y = 128};
static Ps5PadData state = {.left_x = 128, .left_y = 128, .right_x = 128, .right_y = 128};

enum {
	PAD_OPTIONS = 0x08,
	PAD_TOUCH = 0x00100000
};

static const uint32_t button_mask[] = {
	[RETRO_DEVICE_ID_JOYPAD_B] = 0x4000, /* Cross */
	[RETRO_DEVICE_ID_JOYPAD_Y] = 0x8000, /* Square */
	[RETRO_DEVICE_ID_JOYPAD_SELECT] = PAD_TOUCH,
	[RETRO_DEVICE_ID_JOYPAD_START] = PAD_OPTIONS,
	[RETRO_DEVICE_ID_JOYPAD_UP] = 0x10,
	[RETRO_DEVICE_ID_JOYPAD_DOWN] = 0x40,
	[RETRO_DEVICE_ID_JOYPAD_LEFT] = 0x80,
	[RETRO_DEVICE_ID_JOYPAD_RIGHT] = 0x20,
	[RETRO_DEVICE_ID_JOYPAD_A] = 0x2000, /* Circle */
	[RETRO_DEVICE_ID_JOYPAD_X] = 0x1000, /* Triangle */
	[RETRO_DEVICE_ID_JOYPAD_L] = 0x400,
	[RETRO_DEVICE_ID_JOYPAD_R] = 0x800,
	[RETRO_DEVICE_ID_JOYPAD_L2] = 0x100,
	[RETRO_DEVICE_ID_JOYPAD_R2] = 0x200,
	[RETRO_DEVICE_ID_JOYPAD_L3] = 0x02,
	[RETRO_DEVICE_ID_JOYPAD_R3] = 0x04,
};

void platform_poll(void)
{
	static bool initialized;
	if (!initialized) {
		int user = PS5_SYSTEM_USER;
		initialized = true;
		sceUserServiceGetInitialUser(&user);
		scePadInit();
		pad = scePadOpen(user, 0, 0, NULL);
		if (pad < 0)
			platform_debug("Could not open DualSense");
	}
}

void platform_deinit(void)
{
	if (pad >= 0)
		scePadClose(pad);
}

void input_poll(void)
{
	if (pad < 0 || scePadReadState(pad, &state) != 0) {
		state = neutral;
		return;
	}
	if ((state.buttons & (PAD_OPTIONS | PAD_TOUCH)) == (PAD_OPTIONS | PAD_TOUCH))
		platform_set_should_close(true);
}

void input_set_keyboard_callback(retro_keyboard_event_t callback)
{
	(void)callback;
}

static int16_t analog(uint8_t value)
{
	int offset = (int)value - 128;
	return offset < 0 ? offset * 256 : offset * 32767 / 127;
}

int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id)
{
	if (port != 0)
		return 0;
	if (device == RETRO_DEVICE_ANALOG && id <= RETRO_DEVICE_ID_ANALOG_Y) {
		if (index == RETRO_DEVICE_INDEX_ANALOG_LEFT)
			return analog(id == RETRO_DEVICE_ID_ANALOG_X ? state.left_x : state.left_y);
		if (index == RETRO_DEVICE_INDEX_ANALOG_RIGHT)
			return analog(id == RETRO_DEVICE_ID_ANALOG_X ? state.right_x : state.right_y);
	}
	if (device != RETRO_DEVICE_JOYPAD || id >= sizeof(button_mask) / sizeof(*button_mask))
		return 0;
	if (state.buttons & button_mask[id])
		return 1;
	if (!g_cfg.map_analog_to_dpad)
		return 0;
	switch (id) {
	case RETRO_DEVICE_ID_JOYPAD_LEFT: return state.left_x < 64;
	case RETRO_DEVICE_ID_JOYPAD_RIGHT: return state.left_x > 191;
	case RETRO_DEVICE_ID_JOYPAD_UP: return state.left_y < 64;
	case RETRO_DEVICE_ID_JOYPAD_DOWN: return state.left_y > 191;
	default: return 0;
	}
}
