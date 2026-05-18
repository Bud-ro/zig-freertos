/*
 * Shim <stdlib.h> for FreeRTOS on freestanding targets. The kernel
 * only needs `size_t` / `NULL` from here (heap_*.c provides its own
 * malloc/free), so re-exporting <stddef.h> is enough to avoid
 * pulling in newlib / musl.
 */
#ifndef ZIGLABS_FREERTOS_SHIM_STDLIB_H
#define ZIGLABS_FREERTOS_SHIM_STDLIB_H

#include <stddef.h>

#endif
