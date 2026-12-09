#include <errno.h>
#include <unistd.h>

/* SDL's POSIX process backend can be linked into cores on PS5. The native
 * title cannot launch child processes through that backend. */
pid_t vfork(void)
{
	errno = ENOSYS;
	return -1;
}

pid_t setsid(void)
{
	errno = ENOSYS;
	return -1;
}

/* A libretro core receives input from the frontend. Report the standalone
 * SDL driver's optional keyboard and IME services as unavailable. */
int sceKeyboardInit(void)
{
	return -1;
}

int sceKeyboardOpen(int user, int type, int index, void *options)
{
	(void)user;
	(void)type;
	(void)index;
	(void)options;
	return -1;
}

int sceKeyboardReadState(int handle, void *state)
{
	(void)handle;
	(void)state;
	return -1;
}

int sceKeyboardClose(int handle)
{
	(void)handle;
	return 0;
}

int sceImeDialogInit(const void *params, void *reserved)
{
	(void)params;
	(void)reserved;
	return -1;
}

int sceImeDialogGetResult(void *result)
{
	(void)result;
	return -1;
}

int sceImeDialogGetStatus(void)
{
	return 0;
}

int sceImeDialogTerm(void)
{
	return 0;
}
