/*
 * Direct-memory arena for the native HAMOOPI core.
 * The boundary tags and free list are adapted from BennuGD64's
 * core/bgdi/src/ps5_native_heap.c, Copyright (C) 2026, under ../docs/heap.LICENSE.
 */
#include <errno.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include "platform.h"
#include "sce.h"

#define HEAP_ALIGNMENT 32u
#define DIRECT_ALIGNMENT 0x200000u
#define CPU_READ_WRITE 3

typedef struct heap_block {
	size_t span;
	size_t previous_span;
	struct heap_block *next_free;
	struct heap_block *previous_free;
} heap_block;

typedef struct {
	heap_block *block;
	size_t size;
	size_t alignment;
} heap_allocation;

enum { HEAP_BLOCK_USED = 1 };

static uintptr_t arena;
static size_t arena_size;
static heap_block *free_blocks;
static atomic_flag arena_lock = ATOMIC_FLAG_INIT;

void *__real_malloc(size_t size);
void *__real_realloc(void *ptr, size_t size);
void __real_free(void *ptr);
int __real_posix_memalign(void **out, size_t alignment, size_t size);

static size_t block_span(const heap_block *block)
{
	return block->span & ~(size_t)HEAP_BLOCK_USED;
}

static heap_block *next_block(heap_block *block)
{
	return (heap_block *)((uint8_t *)block + block_span(block));
}

static void set_block(heap_block *block, size_t span, bool used)
{
	block->span = span | (used ? HEAP_BLOCK_USED : 0);
	next_block(block)->previous_span = span;
}

static void remove_free_block(heap_block *block)
{
	if (block->previous_free)
		block->previous_free->next_free = block->next_free;
	else
		free_blocks = block->next_free;
	if (block->next_free)
		block->next_free->previous_free = block->previous_free;
}

static void add_free_block(heap_block *block)
{
	block->previous_free = NULL;
	block->next_free = free_blocks;
	if (free_blocks)
		free_blocks->previous_free = block;
	free_blocks = block;
}

static void lock_arena(void)
{
	while (atomic_flag_test_and_set_explicit(&arena_lock, memory_order_acquire))
		;
}

static void unlock_arena(void)
{
	atomic_flag_clear_explicit(&arena_lock, memory_order_release);
}

static bool arena_owns(const void *ptr)
{
	/* Unsigned subtraction also rejects addresses below the arena. */
	return arena && (uintptr_t)ptr - arena < arena_size;
}

bool ps5_hamoopi_heap_start(void)
{
	static const size_t capacities_mib[] = {512, 256, 128};
	static const int cached_memory_types[] = {1, 0};
	if (arena)
		return true;

	for (size_t type = 0; type < sizeof(cached_memory_types) / sizeof(*cached_memory_types); type++) {
		for (size_t i = 0; i < sizeof(capacities_mib) / sizeof(*capacities_mib); i++) {
			size_t capacity = capacities_mib[i] * 1024u * 1024u;
			intptr_t physical;
			if (sceKernelAllocateMainDirectMemory(capacity, DIRECT_ALIGNMENT,
				cached_memory_types[type], &physical) != 0)
				continue;

			void *mapping = NULL;
			if (sceKernelMapDirectMemory(&mapping, capacity, CPU_READ_WRITE, 0,
				physical, DIRECT_ALIGNMENT) != 0 || !mapping) {
				sceKernelReleaseDirectMemory(physical, capacity);
				continue;
			}

			/* Leave room for a used sentinel at the end of the arena. */
			size_t span = (capacity - sizeof(heap_block)) & ~(size_t)(HEAP_ALIGNMENT - 1);
			heap_block *first = mapping;
			heap_block *end = (heap_block *)((uint8_t *)mapping + span);
			first->previous_span = 0;
			end->span = HEAP_BLOCK_USED;
			set_block(first, span, false);
			add_free_block(first);
			arena_size = capacity;
			arena = (uintptr_t)mapping;

			char message[64];
			snprintf(message, sizeof(message), "HAMOOPI direct-memory heap: %zu MiB", capacities_mib[i]);
			platform_debug(message);
			return true;
		}
	}
	return false;
}

static void *allocate_from_arena(size_t alignment, size_t size)
{
	if (!arena)
		return NULL;

	lock_arena();
	for (heap_block *block = free_blocks; block; block = block->next_free) {
		uintptr_t start = (uintptr_t)(block + 1) + sizeof(heap_allocation);
		size_t padding = -start & (alignment - 1);
		size_t offset = sizeof(heap_block) + sizeof(heap_allocation) + padding;
		size_t span = block_span(block);
		if (offset > span || size > span - offset)
			continue;

		size_t used = (offset + size + HEAP_ALIGNMENT - 1) & ~(size_t)(HEAP_ALIGNMENT - 1);
		remove_free_block(block);
		if (span - used >= sizeof(heap_block) + HEAP_ALIGNMENT) {
			set_block(block, used, true);
			heap_block *remainder = next_block(block);
			set_block(remainder, span - used, false);
			add_free_block(remainder);
		} else {
			set_block(block, span, true);
		}

		void *ptr = (uint8_t *)block + offset;
		((heap_allocation *)ptr)[-1] = (heap_allocation){block, size, alignment};
		unlock_arena();
		return ptr;
	}
	unlock_arena();
	return NULL;
}

void *__wrap_malloc(size_t size)
{
	void *ptr = allocate_from_arena(HEAP_ALIGNMENT, size ? size : 1);
	return ptr ? ptr : __real_malloc(size);
}

void *__wrap_calloc(size_t count, size_t size)
{
	if (count && size > SIZE_MAX / count) {
		errno = ENOMEM;
		return NULL;
	}
	size_t total = count * size;
	void *ptr = __wrap_malloc(total);
	if (ptr)
		memset(ptr, 0, total);
	return ptr;
}

void __wrap_free(void *ptr)
{
	if (!ptr)
		return;
	if (!arena_owns(ptr)) {
		__real_free(ptr);
		return;
	}

	lock_arena();
	heap_block *block = ((heap_allocation *)ptr)[-1].block;
	size_t span = block_span(block);
	heap_block *next = next_block(block);
	if (!(next->span & HEAP_BLOCK_USED)) {
		remove_free_block(next);
		span += block_span(next);
	}

	if (block->previous_span) {
		heap_block *previous = (heap_block *)((uint8_t *)block - block->previous_span);
		if (!(previous->span & HEAP_BLOCK_USED)) {
			remove_free_block(previous);
			span += block_span(previous);
			block = previous;
		}
	}
	set_block(block, span, false);
	add_free_block(block);
	unlock_arena();
}

int __wrap_posix_memalign(void **out, size_t alignment, size_t size)
{
	if (alignment < sizeof(void *) || (alignment & (alignment - 1)) != 0)
		return EINVAL;

	size_t arena_alignment = alignment < HEAP_ALIGNMENT ? HEAP_ALIGNMENT : alignment;
	void *ptr = allocate_from_arena(arena_alignment, size ? size : 1);
	if (!ptr)
		return __real_posix_memalign(out, alignment, size);
	*out = ptr;
	return 0;
}

void *__wrap_aligned_alloc(size_t alignment, size_t size)
{
	if (!alignment || size % alignment != 0) {
		errno = EINVAL;
		return NULL;
	}
	void *ptr = NULL;
	int result = __wrap_posix_memalign(&ptr, alignment, size);
	if (result != 0)
		errno = result;
	return ptr;
}

void *__wrap_realloc(void *ptr, size_t size)
{
	if (!ptr)
		return __wrap_malloc(size);
	if (!arena_owns(ptr))
		return __real_realloc(ptr, size);
	if (!size) {
		__wrap_free(ptr);
		return NULL;
	}

	heap_allocation *allocation = (heap_allocation *)ptr - 1;
	size_t available = block_span(allocation->block) -
		((uintptr_t)ptr - (uintptr_t)allocation->block);
	if (size <= available) {
		allocation->size = size;
		return ptr;
	}

	void *replacement = NULL;
	int result = __wrap_posix_memalign(&replacement, allocation->alignment, size);
	if (result != 0) {
		errno = result;
		return NULL;
	}
	memcpy(replacement, ptr, allocation->size);
	__wrap_free(ptr);
	return replacement;
}

char *__wrap_strdup(const char *text)
{
	size_t size = strlen(text) + 1;
	char *copy = __wrap_malloc(size);
	return copy ? memcpy(copy, text, size) : NULL;
}
