#include <errno.h>
#include <pthread.h>
#include <stdlib.h>

/* SDL's properties and environment use read/write locks. The native HAMOOPI
 * title uses a recursive mutex for those tables because the native write lock
 * can stall during nested property updates. Serialize both kinds of access. */
int __wrap_pthread_rwlock_init(pthread_rwlock_t *lock, const pthread_rwlockattr_t *attr)
{
	(void)attr;
	pthread_mutexattr_t mutex_attr;
	int result = pthread_mutexattr_init(&mutex_attr);
	if (result != 0)
		return result;

	pthread_mutex_t mutex;
	result = pthread_mutexattr_settype(&mutex_attr, PTHREAD_MUTEX_RECURSIVE);
	if (result == 0)
		result = pthread_mutex_init(&mutex, &mutex_attr);
	pthread_mutexattr_destroy(&mutex_attr);
	if (result == 0)
		*lock = (pthread_rwlock_t)mutex;
	return result;
}

int __wrap_pthread_rwlock_destroy(pthread_rwlock_t *lock)
{
	pthread_mutex_t mutex = (pthread_mutex_t)*lock;
	int result = pthread_mutex_destroy(&mutex);
	if (result == 0)
		*lock = NULL;
	return result;
}

int __wrap_pthread_rwlock_wrlock(pthread_rwlock_t *lock)
{
	pthread_mutex_t mutex = (pthread_mutex_t)*lock;
	return pthread_mutex_lock(&mutex);
}

int __wrap_pthread_rwlock_rdlock(pthread_rwlock_t *lock)
{
	return __wrap_pthread_rwlock_wrlock(lock);
}

int __wrap_pthread_rwlock_trywrlock(pthread_rwlock_t *lock)
{
	pthread_mutex_t mutex = (pthread_mutex_t)*lock;
	return pthread_mutex_trylock(&mutex);
}

int __wrap_pthread_rwlock_tryrdlock(pthread_rwlock_t *lock)
{
	return __wrap_pthread_rwlock_trywrlock(lock);
}

int __wrap_pthread_rwlock_unlock(pthread_rwlock_t *lock)
{
	pthread_mutex_t mutex = (pthread_mutex_t)*lock;
	return pthread_mutex_unlock(&mutex);
}

/* The native process has no environment. SDL maintains its own table. */
char *getenv(const char *name)
{
	(void)name;
	return NULL;
}
