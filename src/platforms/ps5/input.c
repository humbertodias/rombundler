#include "config.h"
#include "input.h"
#include "platform.h"
#include "sce.h"

extern config g_cfg;

static const Ps5PadData neutral = {.left_x = 128, .left_y = 128, .right_x = 128, .right_y = 128};
static struct {
	int user, handle;
	Ps5PadData state;
} pads[PS5_MAX_LOGIN_USERS];
static bool initialized;
static unsigned frames_until_scan;

enum {
	PAD_SCAN_INTERVAL = 30,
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

static bool user_is_logged_in(int user, const int users[PS5_MAX_LOGIN_USERS])
{
	for (unsigned i = 0; i < PS5_MAX_LOGIN_USERS; i++) {
		if (users[i] == user)
			return true;
	}
	return false;
}

static void close_pad(unsigned port)
{
	if (pads[port].handle >= 0)
		scePadClose(pads[port].handle);
	pads[port].user = PS5_INVALID_USER;
	pads[port].handle = -1;
	pads[port].state = neutral;
}

static void open_pad(int user)
{
	if (user == PS5_INVALID_USER || user == PS5_SYSTEM_USER)
		return;

	unsigned port = PS5_MAX_LOGIN_USERS;
	for (unsigned i = 0; i < PS5_MAX_LOGIN_USERS; i++) {
		if (pads[i].user == user) {
			port = i;
			break;
		}
		if (pads[i].user == PS5_INVALID_USER && port == PS5_MAX_LOGIN_USERS)
			port = i;
	}
	if (port == PS5_MAX_LOGIN_USERS || pads[port].handle >= 0)
		return;
	pads[port].user = user;
	pads[port].handle = scePadOpen(user, 0, 0, NULL);
}

void platform_poll(void)
{
	if (frames_until_scan) {
		--frames_until_scan;
		return;
	}
	frames_until_scan = PAD_SCAN_INTERVAL - 1;

	if (!initialized) {
		if (scePadInit() != 0) {
			platform_debug("Could not initialize DualSense input");
			return;
		}
		for (unsigned port = 0; port < PS5_MAX_LOGIN_USERS; port++) {
			pads[port].user = PS5_INVALID_USER;
			pads[port].handle = -1;
			pads[port].state = neutral;
		}
		initialized = true;
	}

	int users[PS5_MAX_LOGIN_USERS];
	if (sceUserServiceGetLoginUserIdList(users) != 0)
		return;

	for (unsigned port = 0; port < PS5_MAX_LOGIN_USERS; port++) {
		if (pads[port].user != PS5_INVALID_USER && !user_is_logged_in(pads[port].user, users))
			close_pad(port);
	}

	/* Prefer the launching user on first assignment. Keep existing ports on list reorder. */
	int initial;
	if (sceUserServiceGetInitialUser(&initial) == 0 && user_is_logged_in(initial, users))
		open_pad(initial);
	for (unsigned i = 0; i < PS5_MAX_LOGIN_USERS; i++)
		open_pad(users[i]);
}

void platform_deinit(void)
{
	if (!initialized)
		return;
	for (unsigned port = 0; port < PS5_MAX_LOGIN_USERS; port++)
		close_pad(port);
	initialized = false;
	frames_until_scan = 0;
}

void input_poll(void)
{
	if (!initialized)
		return;

	for (unsigned port = 0; port < PS5_MAX_LOGIN_USERS; port++) {
		if (pads[port].handle < 0)
			continue;

		Ps5PadData sample = {0};
		if (scePadReadState(pads[port].handle, &sample) != 0 || !sample.connected) {
			pads[port].state = neutral;
			continue;
		}
		if (!pads[port].state.connected) {
			char line[48];
			snprintf(line, sizeof(line), "DualSense connected on port %u", port + 1);
			platform_debug(line);
		}
		pads[port].state = sample;
	}
	if ((pads[0].state.buttons & (PAD_OPTIONS | PAD_TOUCH)) == (PAD_OPTIONS | PAD_TOUCH))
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
	if (port >= PS5_MAX_LOGIN_USERS || !pads[port].state.connected)
		return 0;
	const Ps5PadData *state = &pads[port].state;
	if (device == RETRO_DEVICE_ANALOG && id <= RETRO_DEVICE_ID_ANALOG_Y) {
		if (index == RETRO_DEVICE_INDEX_ANALOG_LEFT)
			return analog(id == RETRO_DEVICE_ID_ANALOG_X ? state->left_x : state->left_y);
		if (index == RETRO_DEVICE_INDEX_ANALOG_RIGHT)
			return analog(id == RETRO_DEVICE_ID_ANALOG_X ? state->right_x : state->right_y);
	}
	if (device != RETRO_DEVICE_JOYPAD || id >= sizeof(button_mask) / sizeof(*button_mask))
		return 0;
	if (state->buttons & button_mask[id])
		return 1;
	if (!g_cfg.map_analog_to_dpad)
		return 0;
	switch (id) {
	case RETRO_DEVICE_ID_JOYPAD_LEFT: return state->left_x < 64;
	case RETRO_DEVICE_ID_JOYPAD_RIGHT: return state->left_x > 191;
	case RETRO_DEVICE_ID_JOYPAD_UP: return state->left_y < 64;
	case RETRO_DEVICE_ID_JOYPAD_DOWN: return state->left_y > 191;
	default: return 0;
	}
}
