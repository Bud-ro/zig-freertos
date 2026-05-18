/*
 * Declarations for the C glue between Zig and FreeRTOS's
 * `portYIELD_FROM_ISR` macro. Body lives in `port_glue.c`.
 *
 * `portYIELD_FROM_ISR(x)` expands to port-specific inline assembly
 * that translate-c can't carry through `@cImport`. A real C function
 * is the simplest portable bridge: each port's C compiler expands
 * the macro for us, and the binding calls it as
 * `c.freertos_kernel_yield_from_isr`. We pick up whatever the
 * upstream port author intends - if they ever change yield semantics
 * (TrustZone gates, SMP, ...) this wrapper rides along automatically.
 *
 * Critical-section primitives aren't glued; the binding calls
 * `c.vPortEnterCritical()` / `c.vPortExitCritical()` directly (every
 * targeted port declares them as real `extern` C functions).
 */
#ifndef ZIG_FREERTOS_KERNEL_PORT_GLUE_H
#define ZIG_FREERTOS_KERNEL_PORT_GLUE_H

#include "FreeRTOS.h"

void freertos_kernel_yield_from_isr(BaseType_t xHigherPriorityTaskWoken);

#endif /* ZIG_FREERTOS_KERNEL_PORT_GLUE_H */
