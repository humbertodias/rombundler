#ifndef ROMBUNDLER_PS5_SCE_H
#define ROMBUNDLER_PS5_SCE_H

#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>

#define PS5_SYSTEM_USER 0xff
enum { PS5_MAX_LOGIN_USERS = 4, PS5_INVALID_USER = -1 };

#ifdef ROMBUNDLER_PS5_HAMOOPI
bool ps5_hamoopi_heap_start(void);
#endif

typedef struct {
	uint32_t buttons;
	uint8_t left_x, left_y, right_x, right_y;
	/* The PS5 Pad API places the connection flag at byte 76. */
	uint8_t reserved_before_connected[68];
	uint8_t connected;
	uint64_t reserved[21];
} Ps5PadData;

typedef struct {
	void *data;
	uint64_t reserved[3];
} Ps5VideoBuffer;

typedef struct {
	uint64_t reserved[10];
} Ps5VideoAttribute;

typedef struct {
	uint32_t resolution;
	uint32_t reserved0;
	uint64_t reserved[5];
} Ps5VideoStatus;

int sceUserServiceInitialize(void *params);
int sceUserServiceGetInitialUser(int *user);
int sceUserServiceGetLoginUserIdList(int users[PS5_MAX_LOGIN_USERS]);
int scePadInit(void);
int scePadOpen(int user, int type, int index, const void *params);
int scePadReadState(int handle, Ps5PadData *data);
int scePadClose(int handle);

int sceAudioOutInit(void);
int sceAudioOutOpen(int user, int type, int index, uint32_t frames, uint32_t rate, uint32_t format);
int sceAudioOutOutput(int handle, const void *samples);
int sceAudioOutClose(int handle);

int sceSystemServiceHideSplashScreen(void);
int sceSystemServiceLoadExec(const char *path, const char **arguments);
int sceKernelDebugOutText(int channel, const char *text);
uint64_t sceKernelGetProcessTime(void);
int sceKernelUsleep(unsigned int usec);
int sceKernelCreateEqueue(void **queue, const char *name);
int sceKernelDeleteEqueue(void *queue);
int sceKernelWaitEqueue(void *queue, void *event, int count, int *out, unsigned int *timeout);
int sceKernelAllocateMainDirectMemory(size_t size, size_t alignment, int type, intptr_t *phys);
int sceKernelMapDirectMemory(void **addr, size_t size, int prot, int flags, intptr_t phys, size_t alignment);
int sceKernelReleaseDirectMemory(intptr_t phys, size_t size);
int sceKernelMunmap(void *addr, size_t size);

int sceVideoOutOpen(int user, int bus, int index, const void *params);
int sceVideoOutClose(int handle);
int sceVideoOutGetOutputStatus(int handle, Ps5VideoStatus *status);
int sceVideoOutAddFlipEvent(void *queue, int handle, void *params);
int sceVideoOutSetFlipRate(int handle, int rate);
int sceVideoOutSubmitFlip(int handle, int buffer, unsigned mode, int64_t arg);
void sceVideoOutSetBufferAttribute2(Ps5VideoAttribute *attr, uint64_t format, uint32_t tiling,
	uint32_t width, uint32_t height, uint64_t option, uint32_t dcc_control, uint64_t dcc_clear);
int sceVideoOutRegisterBuffers2(int handle, int set, int first, Ps5VideoBuffer *buffers,
	int count, Ps5VideoAttribute *attr, int flags, void *options);
int sceVideoOutUnregisterBuffers(int handle, int first);

#endif
