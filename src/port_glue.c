/*
 * Single-function C glue between Zig and FreeRTOS's
 * `portYIELD_FROM_ISR` macro. The macro is port-specific inline
 * assembly / register writes - translate-c can't carry it through
 * `@cImport`, so we expose it as a real callable symbol whose body
 * is whatever the upstream port's macro expands to.
 */
#include "port_glue.h"
#include "task.h"

void freertos_kernel_yield_from_isr(BaseType_t xHigherPriorityTaskWoken)
{
    portYIELD_FROM_ISR(xHigherPriorityTaskWoken);
}
