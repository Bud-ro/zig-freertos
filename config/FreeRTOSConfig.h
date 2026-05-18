/*
 * Stub FreeRTOSConfig.h for the freertos_kernel Zig package.
 *
 * The kernel sources `#include "FreeRTOSConfig.h"` unconditionally,
 * so the file must exist on the include path. Every actual config
 * macro is emitted as `-D...` from the build helper in
 * freertos_kernel/build.zig - no defaults live here.
 *
 * If a knob you need isn't surfaced by the Config struct, add a field
 * (with a sensible default) and emit `-D...` from the helper rather
 * than re-introducing #ifndef-guarded defaults in this file.
 */

#ifndef FREERTOS_CONFIG_H
#define FREERTOS_CONFIG_H

#endif /* FREERTOS_CONFIG_H */
