//! FreeRTOS-Kernel packaged with the Zig build system.
//!
//! Public API: `addFreertosKernelModule` returns a `std.Build.Module`
//! you can `addImport("freertos_kernel", mod)` from your executable.
//! The port is auto-resolved from `std.Target.Cpu.Model.name` +
//! `Config`'s variant flags against the catalog in `Ports.all_ports`;
//! override `Config.port_subdir` / `Config.port_root` /
//! `Config.port_sources` to reach a port the auto-resolver doesn't
//! know about.
//!
//! `example/build.zig` runs a handful of representative cross-
//! compiles (Cortex-M, AArch64, RISC-V, Posix simulator).

const std = @import("std");
const ports = @import("src/ports.zig");

/// Re-export of the `src/ports.zig` module so callers can iterate
/// `Ports.all_ports` or pattern-match on `Ports.Support` directly.
pub const Ports = ports;

/// FreeRTOS heap implementation. See
/// <https://www.freertos.org/Documentation/02-Kernel/02-Kernel-features/09-Memory-management/01-Memory-management>
/// for the trade-offs.
pub const Heap = enum {
    heap_1,
    heap_2,
    heap_3,
    heap_4,
    heap_5,
    /// No heap. Application must use `xTaskCreateStatic` etc. and
    /// provide `vApplicationGetIdleTaskMemory` (and the timer
    /// equivalent when `Config.use_timers` is on).
    static,
};

/// Configuration. Every field has a sensible default; override only
/// what the project needs. Each field maps to a `-D` macro on the
/// kernel C build.
pub const Config = struct {
    // ===== Port selection / variants =====

    /// Build the MPU variant of the port. Cortex-M3/M4 specific (on
    /// Cortex-M23-M85 the MPU is part of the standard port).
    enable_mpu: bool = false,
    /// `configENABLE_FPU`. Only the ARMv8-M ports (Cortex-M23 / M33
    /// / M35P / M52 / M55 / M85) read this macro - it gates lazy
    /// FPU-context stacking on the secure side. ARMv6-M / ARMv7-M
    /// ports ignore it (FPU support there comes from picking the
    /// `_F` port variant, e.g. `ARM_CM4F`). Cortex-A / Cortex-R /
    /// AArch64 use `configUSE_TASK_FPU_SUPPORT` instead, and RISC-V
    /// uses its `chip_specific_extensions` header; neither is
    /// covered by this flag.
    ///
    /// `null` = auto-detect from `target.cpu.features` (any `vfp*` /
    /// `fp_armv8*` flips on). The detector only fires for `arm` /
    /// `armeb` / `thumb` / `thumbeb` archs; other archs always
    /// resolve to `false`.
    enable_fpu: ?bool = null,
    /// `configENABLE_MVE`. `null` = auto-detect from `.mve` /
    /// `.mve_fp` target features. Cortex-M55 / M85 only.
    enable_mve: ?bool = null,
    /// TrustZone-paired secure-firmware variant. M23 / M33 / M35P /
    /// M52 / M55 / M85 only. False picks the NTZ ("no TrustZone")
    /// single-image variant.
    enable_trustzone: bool = false,
    /// Cortex-M7 r0p1 errata-fixed port. Other M7 revisions use the
    /// M4F port per upstream guidance.
    cortex_m7_r0p1: bool = false,
    /// AArch64 System Register Emulation variant.
    aarch64_sre: bool = false,

    /// Port subdir under `port_root`. `null` = derive from
    /// `target.cpu.model.name` + the variant flags above.
    port_subdir: ?[]const u8 = null,
    /// Root `port_subdir` resolves against. `null` = upstream kernel.
    /// Pass `partnerPortsRoot(b)` / `communityPortsRoot(b)` for the
    /// submodule trees, or any other `LazyPath` for vendor ports the
    /// caller fetches separately.
    port_root: ?std.Build.LazyPath = null,
    /// Per-port source list, relative to `port_subdir`. `null` =
    /// catalog default.
    port_sources: ?[]const []const u8 = null,
    /// Extras beyond the per-port defaults (e.g. `mpu_wrappers_v2_asm.c`
    /// when `enable_mpu` is on for the MPU ports). Relative to
    /// `port_subdir`.
    extra_sources: []const []const u8 = &.{},

    /// Link libc into the kernel module. `null` = auto from os.tag
    /// (`true` for hosted, `false` for freestanding).
    link_libc: ?bool = null,

    // ===== Frequencies / sizes =====

    /// `configCPU_CLOCK_HZ`.
    cpu_clock_hz: u32 = 32_000_000,
    tick_rate_hz: u32 = 1000,
    max_priorities: u32 = 5,
    minimal_stack_size: u16 = 96,
    max_task_name_len: u8 = 8,
    queue_registry_size: u32 = 0,

    // ===== Heap =====

    heap: Heap = .heap_4,
    /// Heap size in bytes. Ignored by `.heap_3` and `.static`.
    heap_size_bytes: u32 = 4096,
    application_allocated_heap: bool = false,

    // ===== Allocation policy =====
    //
    // Default: derived from `heap` (.static -> (false, true);
    // otherwise (true, false)). Set both true for static-allocation
    // apps that still want the timer task to `pvPortMalloc`. The
    // build helper panics if both end up false.

    /// `null` = derive from `heap`.
    support_dynamic_allocation: ?bool = null,
    /// `null` = derive from `heap`.
    support_static_allocation: ?bool = null,

    // ===== Feature toggles =====

    use_preemption: bool = true,
    use_time_slicing: bool = true,
    use_port_optimised_task_selection: bool = false,
    use_tickless_idle: bool = false,
    idle_should_yield: bool = true,
    use_idle_hook: bool = false,
    use_tick_hook: bool = false,
    use_malloc_failed_hook: bool = false,
    use_daemon_task_startup_hook: bool = false,
    use_task_notifications: bool = true,
    use_mutexes: bool = true,
    use_recursive_mutexes: bool = true,
    use_counting_semaphores: bool = true,
    use_queue_sets: bool = true,
    use_timers: bool = true,
    use_trace_facility: bool = false,
    use_stats_formatting_functions: bool = false,
    use_16_bit_ticks: bool = false,

    // ===== Timer service task =====
    //
    // `null` -> priority = max_priorities - 1, stack depth =
    // minimal_stack_size.

    timer_task_priority: ?u32 = null,
    timer_queue_length: u32 = 4,
    timer_task_stack_depth: ?u16 = null,

    // ===== Cortex-M3+ NVIC priority knobs =====
    //
    // Referenced by the M3/M4/M7/M23-M85 ports; harmless on ARMv6-M
    // (M0/M0+/M1, no configurable priority). Adjust `prio_bits` to
    // match the chip's NVIC implementation.

    prio_bits: u8 = 4,
    library_lowest_interrupt_priority: u8 = 0xF,
    library_max_syscall_interrupt_priority: u8 = 5,

    // ===== Runtime checks =====

    /// 0 = off, 1 = method 1 (lightweight), 2 = method 2 (canary).
    check_for_stack_overflow: u8 = 0,
    generate_run_time_stats: bool = false,

    // ===== INCLUDE_* knobs =====

    include_vTaskPrioritySet: bool = true,
    include_uxTaskPriorityGet: bool = true,
    include_vTaskDelete: bool = true,
    include_vTaskSuspend: bool = true,
    include_vTaskDelayUntil: bool = true,
    include_vTaskDelay: bool = true,
    include_xTaskGetSchedulerState: bool = true,
    include_xTaskGetCurrentTaskHandle: bool = true,
    include_uxTaskGetStackHighWaterMark: bool = true,
    include_xTaskGetIdleTaskHandle: bool = false,
    include_eTaskGetState: bool = false,
    include_xQueueGetMutexHolder: bool = false,
    include_xSemaphoreGetMutexHolder: bool = false,
    include_xTimerPendFunctionCall: bool = true,
    include_xTaskAbortDelay: bool = false,
};

/// Build a `freertos_kernel` module for the caller's target. The
/// port is auto-resolved from `target.cpu.model` + `cfg`'s variant
/// flags; `Config.port_subdir` / `Config.port_root` override.
pub fn addFreertosKernelModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    cfg: Config,
) *std.Build.Module {
    const kernel_dep = subDep(b, "freertos_kernel_upstream");

    const link_libc = cfg.link_libc orelse (target.result.os.tag != .freestanding);

    const mod = b.addModule("freertos_kernel", .{
        .root_source_file = pkgPath(b, "src/root.zig"),
        .target = target,
        .optimize = optimize,
        // Freestanding: use the libc shims in `freestanding-shims/`.
        // Hosted (Posix simulator etc.): pull in the real libc.
        .link_libc = link_libc,
    });

    // ===== Allocation policy =====
    const heap_is_static = cfg.heap == .static;
    const dynamic_on = cfg.support_dynamic_allocation orelse !heap_is_static;
    const static_on = cfg.support_static_allocation orelse heap_is_static;
    if (!dynamic_on and !static_on) {
        @panic("freertos_kernel: support_dynamic_allocation and support_static_allocation cannot both be false");
    }

    // ===== Numeric macros =====
    mod.addCMacro("configCPU_CLOCK_HZ", b.fmt("{d}", .{cfg.cpu_clock_hz}));
    mod.addCMacro("configTICK_RATE_HZ", b.fmt("{d}", .{cfg.tick_rate_hz}));
    mod.addCMacro("configMAX_PRIORITIES", b.fmt("{d}", .{cfg.max_priorities}));
    mod.addCMacro("configMINIMAL_STACK_SIZE", b.fmt("{d}", .{cfg.minimal_stack_size}));
    mod.addCMacro("configMAX_TASK_NAME_LEN", b.fmt("{d}", .{cfg.max_task_name_len}));
    mod.addCMacro("configQUEUE_REGISTRY_SIZE", b.fmt("{d}", .{cfg.queue_registry_size}));
    mod.addCMacro("configTOTAL_HEAP_SIZE", b.fmt("{d}", .{cfg.heap_size_bytes}));
    mod.addCMacro("configTIMER_TASK_PRIORITY", b.fmt("{d}", .{cfg.timer_task_priority orelse cfg.max_priorities - 1}));
    mod.addCMacro("configTIMER_QUEUE_LENGTH", b.fmt("{d}", .{cfg.timer_queue_length}));
    mod.addCMacro("configTIMER_TASK_STACK_DEPTH", b.fmt("{d}", .{cfg.timer_task_stack_depth orelse cfg.minimal_stack_size}));
    mod.addCMacro("configCHECK_FOR_STACK_OVERFLOW", b.fmt("{d}", .{cfg.check_for_stack_overflow}));

    // Cortex-M NVIC priorities. Pre-shifted to concrete numeric
    // values so the kernel's `(prio << (8 - PRIO_BITS))` macro
    // doesn't need a header to live in.
    const shift: u8 = if (cfg.prio_bits >= 8) 0 else (8 - cfg.prio_bits);
    const kernel_prio = @as(u32, cfg.library_lowest_interrupt_priority) << @intCast(shift);
    const max_syscall_prio = @as(u32, cfg.library_max_syscall_interrupt_priority) << @intCast(shift);
    mod.addCMacro("configPRIO_BITS", b.fmt("{d}", .{cfg.prio_bits}));
    mod.addCMacro("configLIBRARY_LOWEST_INTERRUPT_PRIORITY", b.fmt("{d}", .{cfg.library_lowest_interrupt_priority}));
    mod.addCMacro("configLIBRARY_MAX_SYSCALL_INTERRUPT_PRIORITY", b.fmt("{d}", .{cfg.library_max_syscall_interrupt_priority}));
    mod.addCMacro("configKERNEL_INTERRUPT_PRIORITY", b.fmt("{d}", .{kernel_prio}));
    mod.addCMacro("configMAX_SYSCALL_INTERRUPT_PRIORITY", b.fmt("{d}", .{max_syscall_prio}));

    // ===== Bool macros =====
    addBool(mod, "configSUPPORT_DYNAMIC_ALLOCATION", dynamic_on);
    addBool(mod, "configSUPPORT_STATIC_ALLOCATION", static_on);
    addBool(mod, "configAPPLICATION_ALLOCATED_HEAP", cfg.application_allocated_heap);
    addBool(mod, "configUSE_PREEMPTION", cfg.use_preemption);
    addBool(mod, "configUSE_TIME_SLICING", cfg.use_time_slicing);
    addBool(mod, "configUSE_PORT_OPTIMISED_TASK_SELECTION", cfg.use_port_optimised_task_selection);
    addBool(mod, "configUSE_TICKLESS_IDLE", cfg.use_tickless_idle);
    addBool(mod, "configIDLE_SHOULD_YIELD", cfg.idle_should_yield);
    addBool(mod, "configUSE_IDLE_HOOK", cfg.use_idle_hook);
    addBool(mod, "configUSE_TICK_HOOK", cfg.use_tick_hook);
    addBool(mod, "configUSE_MALLOC_FAILED_HOOK", cfg.use_malloc_failed_hook);
    addBool(mod, "configUSE_DAEMON_TASK_STARTUP_HOOK", cfg.use_daemon_task_startup_hook);
    addBool(mod, "configUSE_TASK_NOTIFICATIONS", cfg.use_task_notifications);
    addBool(mod, "configUSE_MUTEXES", cfg.use_mutexes);
    addBool(mod, "configUSE_RECURSIVE_MUTEXES", cfg.use_recursive_mutexes);
    addBool(mod, "configUSE_COUNTING_SEMAPHORES", cfg.use_counting_semaphores);
    addBool(mod, "configUSE_QUEUE_SETS", cfg.use_queue_sets);
    addBool(mod, "configUSE_TIMERS", cfg.use_timers);
    addBool(mod, "configUSE_TRACE_FACILITY", cfg.use_trace_facility);
    addBool(mod, "configUSE_STATS_FORMATTING_FUNCTIONS", cfg.use_stats_formatting_functions);
    addBool(mod, "configUSE_16_BIT_TICKS", cfg.use_16_bit_ticks);
    addBool(mod, "configGENERATE_RUN_TIME_STATS", cfg.generate_run_time_stats);
    addBool(mod, "configENABLE_MPU", cfg.enable_mpu);
    addBool(mod, "configENABLE_FPU", cfg.enable_fpu orelse detectFpu(target.result));
    addBool(mod, "configENABLE_MVE", cfg.enable_mve orelse detectMve(target.result));
    addBool(mod, "configENABLE_TRUSTZONE", cfg.enable_trustzone);
    addBool(mod, "INCLUDE_vTaskPrioritySet", cfg.include_vTaskPrioritySet);
    addBool(mod, "INCLUDE_uxTaskPriorityGet", cfg.include_uxTaskPriorityGet);
    addBool(mod, "INCLUDE_vTaskDelete", cfg.include_vTaskDelete);
    addBool(mod, "INCLUDE_vTaskSuspend", cfg.include_vTaskSuspend);
    addBool(mod, "INCLUDE_vTaskDelayUntil", cfg.include_vTaskDelayUntil);
    addBool(mod, "INCLUDE_vTaskDelay", cfg.include_vTaskDelay);
    addBool(mod, "INCLUDE_xTaskGetSchedulerState", cfg.include_xTaskGetSchedulerState);
    addBool(mod, "INCLUDE_xTaskGetCurrentTaskHandle", cfg.include_xTaskGetCurrentTaskHandle);
    addBool(mod, "INCLUDE_uxTaskGetStackHighWaterMark", cfg.include_uxTaskGetStackHighWaterMark);
    addBool(mod, "INCLUDE_xTaskGetIdleTaskHandle", cfg.include_xTaskGetIdleTaskHandle);
    addBool(mod, "INCLUDE_eTaskGetState", cfg.include_eTaskGetState);
    addBool(mod, "INCLUDE_xQueueGetMutexHolder", cfg.include_xQueueGetMutexHolder);
    addBool(mod, "INCLUDE_xSemaphoreGetMutexHolder", cfg.include_xSemaphoreGetMutexHolder);
    addBool(mod, "INCLUDE_xTimerPendFunctionCall", cfg.include_xTimerPendFunctionCall);
    addBool(mod, "INCLUDE_xTaskAbortDelay", cfg.include_xTaskAbortDelay);

    // ===== Port resolution =====
    // Catalog (src/ports.zig) drives the auto-mapping. Skip the
    // lookup when subdir + source list are both overridden - the
    // caller has told us everything we need (e.g. Posix simulator).
    const need_auto = cfg.port_subdir == null or cfg.port_sources == null;
    const auto: ?ports.Port = if (need_auto)
        ports.lookupForTarget(target.result, .{
            .enable_mpu = cfg.enable_mpu,
            .enable_trustzone = cfg.enable_trustzone,
            .cortex_m7_r0p1 = cfg.cortex_m7_r0p1,
            .aarch64_sre = cfg.aarch64_sre,
        })
    else
        null;
    if (need_auto and auto == null and cfg.port_subdir == null) {
        unknownCpu(target.result);
    }
    const port_subdir = cfg.port_subdir orelse auto.?.subdir;
    const port_sources = cfg.port_sources orelse auto.?.sources;

    const c_flags = [_][]const u8{
        "-std=c11",
        "-ffunction-sections",
        "-fdata-sections",
        "-Wno-unused-parameter",
    };

    // Kernel core sources - always under the upstream kernel root.
    var core_files: std.ArrayList([]const u8) = .empty;
    core_files.appendSlice(b.allocator, &.{
        "tasks.c",
        "list.c",
        "queue.c",
        "timers.c",
        "event_groups.c",
        "stream_buffer.c",
    }) catch @panic("OOM");
    if (heapFile(cfg.heap)) |hf| {
        core_files.append(b.allocator, hf) catch @panic("OOM");
    }
    mod.addCSourceFiles(.{
        .root = kernel_dep.path(""),
        .files = core_files.items,
        .flags = &c_flags,
    });

    // Port sources are rooted under `cfg.port_root` if set, otherwise
    // under whichever tree the catalog entry points at (upstream
    // kernel / partner submodule / community submodule).
    const port_root: std.Build.LazyPath = blk: {
        if (cfg.port_root) |r| break :blk r;
        if (auto) |a| break :blk switch (a.root) {
            .kernel => kernel_dep.path(""),
            .partner => partnerPortsRoot(b),
            .community => communityPortsRoot(b),
        };
        break :blk kernel_dep.path("");
    };
    var port_files: std.ArrayList([]const u8) = .empty;
    for (port_sources) |src| {
        port_files.append(b.allocator, b.fmt("{s}/{s}", .{ port_subdir, src })) catch @panic("OOM");
    }
    for (cfg.extra_sources) |src| {
        port_files.append(b.allocator, b.fmt("{s}/{s}", .{ port_subdir, src })) catch @panic("OOM");
    }
    mod.addCSourceFiles(.{
        .root = port_root,
        .files = port_files.items,
        .flags = &c_flags,
    });

    // Our yield-from-ISR glue. The body is one line expanding the
    // port's `portYIELD_FROM_ISR(x)` macro - translate-c can't carry
    // the macro through @cImport directly, so the binding picks up
    // the declaration from `port_glue.h` and links against this .c.
    mod.addCSourceFile(.{
        .file = pkgPath(b, "src/port_glue.c"),
        .flags = &c_flags,
    });

    mod.addIncludePath(kernel_dep.path("include"));
    mod.addIncludePath(port_root.path(b, port_subdir));
    mod.addIncludePath(pkgPath(b, "src")); // port_glue.h
    // Stub FreeRTOSConfig.h - kernel `#include`s it unconditionally.
    mod.addIncludePath(pkgPath(b, "config"));
    // Freestanding builds get the libc shims; hosted gets real libc.
    if (!link_libc) mod.addIncludePath(pkgPath(b, "freestanding-shims"));

    return mod;
}

/// Package-maintainer `zig build` (only fires when this `build.zig`
/// is the root of the build). Exposes `validate-package`:
///
///   - cross-compile every `Ports.Support.auto` / `Ports.Support.manual`
///     entry in `Ports.all_ports` as a static lib;
///   - run the comptime drift tests against `Ports.all_ports`;
///   - scan the upstream + submodule trees for ports the catalog
///     doesn't reference.
///
/// Consumer projects never reach this code path - they call
/// `addFreertosKernelModule` from their own `build.zig` instead.
pub fn build(b: *std.Build) void {
    const optimize = b.standardOptimizeOption(.{});
    const validate = b.step("validate-package", "Cross-compile every supported port + run drift checks");
    @import("validate_package.zig").run(b, optimize, validate);
}

/// containing `portable/`, `include/`, `tasks.c`, ...). Useful when
/// you need to add an extra include path under the kernel - e.g.
/// the RISC-V port's `chip_specific_extensions/<chip>` header:
///
/// ```zig
/// const fk = freertos_kernel.addFreertosKernelModule(b, t, o, cfg);
/// fk.addIncludePath(freertos_kernel.kernelRoot(b)
///     .path(b, "portable/GCC/RISC-V/chip_specific_extensions/RV32I_CLINT_no_extensions"));
/// ```
pub fn kernelRoot(b: *std.Build) std.Build.LazyPath {
    return subDep(b, "freertos_kernel_upstream").path("");
}

/// Root of the
/// [FreeRTOS-Kernel-Partner-Supported-Ports](https://github.com/FreeRTOS/FreeRTOS-Kernel-Partner-Supported-Ports)
/// submodule. Pair with `Config.port_root` + a `Config.port_subdir`
/// like `"GCC/AVR_AVRDx"` to build against it.
pub fn partnerPortsRoot(b: *std.Build) std.Build.LazyPath {
    return subDep(b, "freertos_partner_ports").path("");
}

/// Root of the
/// [FreeRTOS-Kernel-Community-Supported-Ports](https://github.com/FreeRTOS/FreeRTOS-Kernel-Community-Supported-Ports)
/// submodule.
pub fn communityPortsRoot(b: *std.Build) std.Build.LazyPath {
    return subDep(b, "freertos_community_ports").path("");
}

/// True when `b` is our root builder (running `zig build` from
/// inside `freertos_kernel/`), false when we're a consumer's dep.
/// Detected by looking for our upstream-kernel dep name in
/// `std.Build.available_deps` - only present in our own
/// `build.zig.zon`.
fn isOurOwnBuild(b: *std.Build) bool {
    for (b.available_deps) |d| {
        if (std.mem.eql(u8, d[0], "freertos_kernel_upstream")) return true;
    }
    return false;
}

/// `std.Build.LazyPath` rooted at this package, working whether `b`
/// is our own builder or a consumer's.
fn pkgPath(b: *std.Build, sub: []const u8) std.Build.LazyPath {
    return if (isOurOwnBuild(b))
        b.path(sub)
    else
        b.dependencyFromBuildZig(@This(), .{}).path(sub);
}

/// One of our sub-deps (`freertos_kernel_upstream` /
/// `freertos_partner_ports` / `freertos_community_ports`), from
/// either build mode.
fn subDep(b: *std.Build, name: []const u8) *std.Build.Dependency {
    return if (isOurOwnBuild(b))
        b.dependency(name, .{})
    else
        b.dependencyFromBuildZig(@This(), .{}).builder.dependency(name, .{});
}

fn unknownCpu(target: std.Target) noreturn {
    std.debug.panic(
        "freertos_kernel: no FreeRTOS port known for cpu={s} arch={s}. " ++
            "See Ports.all_ports for the full catalog; set " ++
            "Config.port_subdir / Config.port_root to override.",
        .{ target.cpu.model.name, @tagName(target.cpu.arch) },
    );
}

fn heapFile(heap: Heap) ?[]const u8 {
    return switch (heap) {
        .heap_1 => "portable/MemMang/heap_1.c",
        .heap_2 => "portable/MemMang/heap_2.c",
        .heap_3 => "portable/MemMang/heap_3.c",
        .heap_4 => "portable/MemMang/heap_4.c",
        .heap_5 => "portable/MemMang/heap_5.c",
        .static => null,
    };
}

fn addBool(mod: *std.Build.Module, name: []const u8, value: bool) void {
    mod.addCMacro(name, if (value) "1" else "0");
}

/// Auto-detect default for `Config.enable_fpu`. True when the
/// target carries any ARM VFP / FP-Armv8 feature. `configENABLE_FPU`
/// is only meaningful on the ARMv8-M ports (M23-M85) - see the
/// `Config.enable_fpu` doc for the full story. Returns false for
/// every non-ARM arch unconditionally; expanding to other arches
/// would target a different kernel macro and so wants a separate
/// detector + Config field.
fn detectFpu(target: std.Target) bool {
    return switch (target.cpu.arch) {
        .arm, .armeb, .thumb, .thumbeb => std.Target.arm.featureSetHasAny(target.cpu.features, .{
            .vfp2,          .vfp2sp,     .vfp3,     .vfp3d16,
            .vfp3d16sp,     .vfp3sp,     .vfp4,     .vfp4d16,
            .vfp4d16sp,     .vfp4sp,     .fp_armv8, .fp_armv8d16,
            .fp_armv8d16sp, .fp_armv8sp,
        }),
        else => false,
    };
}

/// Auto-detect default for `Config.enable_mve` - true when the
/// target carries `.mve` / `.mve_fp`.
fn detectMve(target: std.Target) bool {
    return switch (target.cpu.arch) {
        .arm, .armeb, .thumb, .thumbeb => std.Target.arm.featureSetHasAny(target.cpu.features, .{
            .mve, .mve_fp,
        }),
        else => false,
    };
}
