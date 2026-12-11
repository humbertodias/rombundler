#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

#include "platform.h"
#include "sce.h"

#define SHARED_LOG_DIR "/data/rombundler"
#define TITLE_LOG_DIR "/download0"

FILE *__stdinp;
FILE *__stdoutp;
FILE *__stderrp;

static volatile sig_atomic_t log_fd = -1;

static void write_log(const char *text, size_t length)
{
	if (log_fd >= 0)
		write(log_fd, text, length);
}

void platform_debug(const char *msg)
{
	if (!msg)
		return;
	sceKernelDebugOutText(0, msg);
	sceKernelDebugOutText(0, "\n");

	char line[4096];
	int length = snprintf(line, sizeof(line), "%.4094s\n", msg);
	if (length > 0)
		write_log(line, (size_t)length);
}

void platform_fatal(const char *msg)
{
	platform_debug(msg);
	FILE *file = fopen(TITLE_LOG_DIR "/rombundler-error.log", "w");
	if (file) {
		fputs(msg, file);
		fputc('\n', file);
		fclose(file);
	}
	exit(EXIT_FAILURE);
}

static void log_signal(int signum)
{
	const char *message;
	size_t length;

#define SIGNAL_MESSAGE(name) \
	case name: message = "Fatal signal " #name "\n"; length = sizeof("Fatal signal " #name "\n") - 1; break

	switch (signum) {
	SIGNAL_MESSAGE(SIGABRT);
	SIGNAL_MESSAGE(SIGBUS);
	SIGNAL_MESSAGE(SIGFPE);
	SIGNAL_MESSAGE(SIGILL);
	SIGNAL_MESSAGE(SIGSEGV);
	default:
		return;
	}

#undef SIGNAL_MESSAGE

	write_log(message, length);
	/* SA_RESETHAND restores the default action before this handler runs. */
	kill(getpid(), signum);
}

_Noreturn void __wrap_exit(int status)
{
	char line[40];
	snprintf(line, sizeof(line), "Exiting with status %d", status);
	platform_debug(line);
	fflush(NULL);
	sceSystemServiceLoadExec("exit", NULL);
	for (;;)
		sceKernelUsleep(1000000);
}

_Noreturn void __wrap__exit(int status) __attribute__((alias("__wrap_exit")));
_Noreturn void __wrap__Exit(int status) __attribute__((alias("__wrap_exit")));

__attribute__((constructor))
static void initialize_diagnostics(void)
{
	const char *path = SHARED_LOG_DIR "/rombundler.log";
	const int flags = O_WRONLY | O_CREAT | O_TRUNC | O_APPEND;

	sceKernelDebugOutText(0, "ROMBundler native startup\n");
	mkdir(SHARED_LOG_DIR, 0777);
	log_fd = open(path, flags, 0666);
	if (log_fd < 0) {
		path = TITLE_LOG_DIR "/rombundler.log";
		log_fd = open(path, flags, 0666);
	}
	platform_debug(log_fd >= 0 ? path : "ROMBundler could not open a startup log");

	struct sigaction action = {0};
	action.sa_handler = log_signal;
	action.sa_flags = SA_RESETHAND;
	sigemptyset(&action.sa_mask);
	const int signals[] = {SIGABRT, SIGBUS, SIGFPE, SIGILL, SIGSEGV};
	for (size_t i = 0; i < sizeof(signals) / sizeof(*signals); i++)
		sigaction(signals[i], &action, NULL);

	FILE *stream = log_fd >= 0 ? fopen(path, "a") : NULL;
	if (stream)
		setvbuf(stream, NULL, _IOLBF, 0);
	else
		stream = fopen("/dev/null", "w");
	__stdinp = fopen("/dev/null", "r");
	__stdoutp = stream;
	__stderrp = stream;
	platform_debug("ROMBundler native startup");
}
