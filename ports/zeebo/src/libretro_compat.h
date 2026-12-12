#pragma once

#include <inttypes.h>

/* The Zeebo SDK's newlib omits these macros for its 64-bit long long types. */
#ifndef PRId64
#define PRId64 "lld"
#endif

#ifndef PRIu64
#define PRIu64 "llu"
#endif
