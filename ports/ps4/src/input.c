#include <orbis/Pad.h>
#include <orbis/UserService.h>

#include "config.h"
#include "input.h"
#include "platform.h"

extern config g_cfg;
void scePadGetBluetoothAddress(int32_t handle, uint64_t *address);

enum { PAD_PORTS = ORBIS_USER_SERVICE_MAX_LOGIN_USERS, SCAN_INTERVAL = 30 };

static struct {
	int32_t user;
	int handle, index;
	uint64_t address;
	OrbisPadData state;
} pads[PAD_PORTS];

static bool initialized;
static unsigned scan_frames;

static bool user_is_logged_in(int32_t user, const OrbisUserServiceLoginUserIdList *users)
{
	for (unsigned i = 0; i < PAD_PORTS; i++) {
		if (users->userId[i] == user)
			return true;
	}
	return false;
}

static void close_pad(unsigned port)
{
	scePadClose(pads[port].handle);
	pads[port].handle = -1;
	pads[port].state.connected = false;
}

static bool same_sample(const OrbisPadData *a, const OrbisPadData *b)
{
	return a->buttons == b->buttons &&
		a->leftStick.x == b->leftStick.x && a->leftStick.y == b->leftStick.y &&
		a->rightStick.x == b->rightStick.x && a->rightStick.y == b->rightStick.y &&
		a->analogButtons.l2 == b->analogButtons.l2 &&
		a->analogButtons.r2 == b->analogButtons.r2;
}

static bool duplicate_pad(int32_t user, int index, uint64_t address, const OrbisPadData *sample)
{
	for (unsigned i = 0; i < PAD_PORTS; i++) {
		if (pads[i].handle < 0)
			continue;
		if (address && address == pads[i].address)
			return true;
		/* Some controllers expose the same state on multiple indices. */
		if (!address && index > 0 && user == pads[i].user) {
			OrbisPadData current = {0};
			if (!scePadReadState(pads[i].handle, &current) && current.connected &&
				same_sample(sample, &current))
				return true;
		}
	}
	return false;
}

static void discover_pad(int32_t user, int index)
{
	if (user == ORBIS_USER_SERVICE_USER_ID_INVALID || user == ORBIS_USER_SERVICE_USER_ID_SYSTEM)
		return;

	unsigned slot = PAD_PORTS;
	for (unsigned i = 0; i < PAD_PORTS; i++) {
		if (pads[i].handle >= 0 && pads[i].user == user && pads[i].index == index)
			return;
		if (pads[i].handle < 0 && slot == PAD_PORTS)
			slot = i;
	}
	if (slot == PAD_PORTS)
		return;

	int handle = scePadOpen(user, ORBIS_PAD_PORT_TYPE_STANDARD, index, NULL);
	if (handle < 0)
		return;
	for (unsigned i = 0; i < PAD_PORTS; i++) {
		if (pads[i].handle == handle)
			return;
	}

	OrbisPadData sample = {0};
	if (scePadReadState(handle, &sample) != 0 || !sample.connected) {
		scePadClose(handle);
		return;
	}
	uint64_t address = 0;
	scePadGetBluetoothAddress(handle, &address);
	if (duplicate_pad(user, index, address, &sample)) {
		scePadClose(handle);
		return;
	}
	pads[slot].user = user;
	pads[slot].index = index;
	pads[slot].handle = handle;
	pads[slot].address = address;
	pads[slot].state = sample;
	char line[48];
	snprintf(line, sizeof(line), "DualShock connected on port %u", slot + 1);
	platform_debug(line);
}

void platform_poll(void)
{
	if (scan_frames) {
		--scan_frames;
		return;
	}
	scan_frames = SCAN_INTERVAL - 1;
	if (!initialized) {
		if (scePadInit() != 0) {
			platform_debug("Could not initialize DualShock input");
			return;
		}
		for (unsigned i = 0; i < PAD_PORTS; i++)
			pads[i].handle = -1;
		initialized = true;
	}

	OrbisUserServiceLoginUserIdList users;
	for (unsigned i = 0; i < PAD_PORTS; i++)
		users.userId[i] = ORBIS_USER_SERVICE_USER_ID_INVALID;
	if (sceUserServiceGetLoginUserIdList(&users) != 0)
		return;

	for (unsigned i = 0; i < PAD_PORTS; i++) {
		if (pads[i].handle >= 0 && !user_is_logged_in(pads[i].user, &users))
			close_pad(i);
	}

	int32_t initial = ORBIS_USER_SERVICE_USER_ID_INVALID;
	sceUserServiceGetInitialUser(&initial);
	for (int index = 0; index < PAD_PORTS; index++) {
		if (user_is_logged_in(initial, &users))
			discover_pad(initial, index);
		for (unsigned i = 0; i < PAD_PORTS; i++) {
			if (users.userId[i] != initial)
				discover_pad(users.userId[i], index);
		}
	}
}

void platform_deinit(void)
{
	if (!initialized)
		return;
	for (unsigned i = 0; i < PAD_PORTS; i++) {
		if (pads[i].handle >= 0)
			close_pad(i);
	}
	initialized = false;
	scan_frames = 0;
}

void input_poll(void)
{
	if (!initialized)
		return;
	for (unsigned i = 0; i < PAD_PORTS; i++) {
		if (pads[i].handle >= 0 && scePadReadState(pads[i].handle, &pads[i].state) != 0)
			pads[i].state.connected = false;
	}
	const unsigned exit_buttons = ORBIS_PAD_BUTTON_OPTIONS | ORBIS_PAD_BUTTON_TOUCH_PAD;
	if (pads[0].state.connected && (pads[0].state.buttons & exit_buttons) == exit_buttons)
		platform_set_should_close(true);
}

static const uint32_t button_mask[] = {
	[RETRO_DEVICE_ID_JOYPAD_B] = 0x4000, /* Cross */
	[RETRO_DEVICE_ID_JOYPAD_Y] = 0x8000, /* Square */
	[RETRO_DEVICE_ID_JOYPAD_SELECT] = ORBIS_PAD_BUTTON_TOUCH_PAD,
	[RETRO_DEVICE_ID_JOYPAD_START] = ORBIS_PAD_BUTTON_OPTIONS,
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

void input_set_keyboard_callback(retro_keyboard_event_t callback)
{
	(void)callback;
}

static int16_t stick_axis(uint8_t value)
{
	int offset = (int)value - 128;
	return offset < 0 ? offset * 256 : offset * 32767 / 127;
}

int16_t input_state(unsigned port, unsigned device, unsigned index, unsigned id)
{
	if (port >= PAD_PORTS || !pads[port].state.connected)
		return 0;
	const OrbisPadData *state = &pads[port].state;
	if (device == RETRO_DEVICE_ANALOG && id <= RETRO_DEVICE_ID_ANALOG_Y) {
		if (index == RETRO_DEVICE_INDEX_ANALOG_LEFT)
			return stick_axis(id == RETRO_DEVICE_ID_ANALOG_X ? state->leftStick.x : state->leftStick.y);
		if (index == RETRO_DEVICE_INDEX_ANALOG_RIGHT)
			return stick_axis(id == RETRO_DEVICE_ID_ANALOG_X ? state->rightStick.x : state->rightStick.y);
	}
	if (device != RETRO_DEVICE_JOYPAD || id >= sizeof(button_mask) / sizeof(*button_mask))
		return 0;
	if (state->buttons & button_mask[id])
		return 1;
	if (!g_cfg.map_analog_to_dpad)
		return 0;
	switch (id) {
	case RETRO_DEVICE_ID_JOYPAD_LEFT: return state->leftStick.x < 64;
	case RETRO_DEVICE_ID_JOYPAD_RIGHT: return state->leftStick.x > 191;
	case RETRO_DEVICE_ID_JOYPAD_UP: return state->leftStick.y < 64;
	case RETRO_DEVICE_ID_JOYPAD_DOWN: return state->leftStick.y > 191;
	default: return 0;
	}
}
