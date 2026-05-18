/*
 * Shim <string.h> for FreeRTOS on freestanding targets. We only need
 * declarations - the compiler lowers `memcpy` / `memset` / `memmove`
 * / `memcmp` to inline byte loops or its own intrinsics
 * (`__aeabi_mem*` on ARM, etc.).
 */
#ifndef ZIGLABS_FREERTOS_SHIM_STRING_H
#define ZIGLABS_FREERTOS_SHIM_STRING_H

#include <stddef.h>

void *memcpy(void *dest, const void *src, size_t n);
void *memmove(void *dest, const void *src, size_t n);
void *memset(void *s, int c, size_t n);
int memcmp(const void *s1, const void *s2, size_t n);

#endif
