# zig-freertos

[FreeRTOS-Kernel](https://github.com/FreeRTOS/FreeRTOS-Kernel) packaged
for the Zig build system, with Zig wrappers for the full kernel API.
Drop it into your `build.zig.zon`, call one helper from `build.zig`,
and `@import("freertos_kernel")` from Zig.

Current pin: **FreeRTOS-Kernel V11.3.0**.

Board support stops at the kernel port. The package does **not** provide:
- Startup code
- Linker script
- Vector table

You must glue the port's `SVC_Handler` / `PendSV_Handler` /
`SysTick_Handler` (Cortex-M) or equivalent into your vector table at
the right offsets.

## Supported port families

Auto-resolved from `std.Target.Cpu.Model.name` + the variant flags on
`Config`. The full catalog (with per-port notes) lives in
[`src/ports.zig`](src/ports.zig).

| Family               | Coverage                                                                                              |
| -------------------- | ----------------------------------------------------------------------------------------------------- |
| ARM Cortex-M         | M0 / M0+ / M3 / M4(F) / M7 / M23 / M33 / M35P / M52 / M55 / M85 (MPU + TrustZone variants in catalog) |
| ARM Cortex-A / R     | Cortex-A9 / A53 / A72, Cortex-R5                                                                      |
| AArch64              | Generic AArch64 + System Register Emulation variant                                                   |
| RISC-V               | RV32IMAC + CLINT; chip-specific extensions via include-path override                                  |
| Posix simulator      | Linux x86_64-musl (hosted)                                                                            |
| Legacy / vendor-SDK  | Catalogued for completeness; some are `.blocked` (Clang assembler quirks) or `.needs_sdk` (vendor BSP)|

## Installation

```sh
zig fetch --save git+https://github.com/Bud-ro/zig-freertos
```

In your `build.zig`, call `addFreertosKernelModule`:

```zig
const freertos_kernel = @import("freertos_kernel");

pub fn build(b: *std.Build) void {
    const target = ...; // a ResolvedTarget with a Cortex-M / A / R /
                       // AArch64 / RISC-V CPU model
    const optimize = ...;

    const freertos_kernel_mod = freertos_kernel.addFreertosKernelModule(b, target, optimize, .{
        .cpu_clock_hz = 32_000_000,
        .tick_rate_hz = 1000,
        .heap = .heap_4,
        .heap_size_bytes = 6_144,
        // Non-specified flags use default values
    });

    const exe = b.addExecutable(.{ ... });
    exe.root_module.addImport("freertos_kernel", freertos_kernel_mod);
}
```

And you're done! The correct FreeRTOS port will be automatically
sourced and built from the `target` passed in.

Most GCC-targeted ports build cleanly with Zig's Clang. A handful are
marked `.blocked` or sit on the skip list in `validate_package.zig`
because they need extra glue (vendor BSPs, MPU region setup,
TrustZone-paired secure-firmware projects) or hit Clang assembler
quirks (`ARM_CA9`'s legacy FPU mnemonics). For ports the auto-detector
doesn't reach (Posix simulator, vendor-SDK ports, ...) set
`port_subdir`, `port_root`, and `port_sources` directly.

## Heap

`Config.heap` selects the kernel allocator and glues the matching `portable/MemMang/heap_N.c` into the build:

| `Heap` value | Notes |
| ------------ | ------------------------------------------------------------------------------------------ |
| `heap_1`     | Allocate-only, no free. Smallest.                                                          |
| `heap_2`     | First-fit, no coalescing.                                                                  |
| `heap_3`     | Forwards to standard library `malloc`.                                                     |
| `heap_4`     | First-fit + coalescing (default; most common).                                             |
| `heap_5`     | Multi-region (suitable for non-contiguous RAM).                                            |
| `static`     | No heap. Application must use `xTaskCreateStatic` + supply `vApplicationGetIdleTaskMemory` |

This sets `configSUPPORT_DYNAMIC_ALLOCATION` / `configSUPPORT_STATIC_ALLOCATION`
accordingly. Override either field on `Config` to enable both (useful when a
mostly-static app still needs the timer task to `pvPortMalloc`).

## Using the bindings

Import `freertos_kernel` and call the function you want:

```zig
const freertos = @import("freertos_kernel");

fn worker(_: ?*anyopaque) callconv(.c) void {
    while (true) {
        freertos.delayMs(100);
        // ... do work ...
    }
}

pub fn main() noreturn {
    // ... board / clock init ...
    _ = freertos.createTask(&worker, "worker", freertos.MIN_STACK_SIZE, null, 1);
    freertos.startScheduler();
}
```

Also see [`example/`](example/), which cross-compiles the same
`src/main.zig` against five ports (Cortex-M0+, Cortex-M85, AArch64,
RISC-V, Posix simulator) as a worked reference.

## Vector table requirements (Cortex-M)

The ARM_CMx ports define `SVC_Handler`, `PendSV_Handler`, and
`SysTick_Handler` under their CMSIS-standard names - no aliasing
needed. The application's vector table just needs to point those
three slots at the kernel symbols:

```zig
extern fn SVC_Handler() callconv(.c) void;
extern fn PendSV_Handler() callconv(.c) void;
extern fn SysTick_Handler() callconv(.c) void;
```

If FreeRTOS owns SysTick, any other "system tick" source in the
project (CubeMX `HAL_Tick`, lightweight cooperative timers, etc.)
needs to move to a different timer or piggyback on
`vApplicationTickHook` (set `use_tick_hook = true` and export the
function).

## Versioning

The package version in `build.zig.zon` is SemVer 2.0.0 with build
metadata: `<package>+<upstream-kernel>`. The leading triple is the
package's own version (bindings, build helper, port catalog); the
`+...` suffix records which FreeRTOS-Kernel tag is pinned. Current:
`1.0.0+11.3.0`.

Consumers fetched via `zig fetch --save` are pinned by commit hash
regardless, so the version string is informational.

## License

This package is MIT licensed (see [`LICENSE`](LICENSE)). The upstream
FreeRTOS-Kernel and partner / community port submodules are fetched
at build time and remain under their own MIT licenses
([upstream license](https://github.com/FreeRTOS/FreeRTOS-Kernel/blob/main/LICENSE.md)).

## Documentation

The best way to use these bindings is to refer to the original documentation:

- [FreeRTOS Kernel Source (GitHub)](https://github.com/FreeRTOS/FreeRTOS-Kernel)
- [FreeRTOS Kernel API Reference](https://www.freertos.org/Documentation/00-Overview)
