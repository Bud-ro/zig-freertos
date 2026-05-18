//! Representative cross-compile demos for the freertos_kernel
//! package. Each step builds the shared `src/main.zig` against a
//! different FreeRTOS port. The exhaustive port matrix lives in the
//! parent package's `validate-package` step; this directory ships
//! the highlights.
//!
//! `zig build` (no args) builds all of them; `zig build cortex-m85`
//! etc. builds a single demo.
//!
//! - `cortex-m0plus` - ARMv6-M auto-detect.
//! - `cortex-m85` - Armv8.1-M Mainline; auto-detects FPU + MVE from
//!   the target's `fp_armv8d16sp` + `mve` features.
//! - `aarch64-cortex-a53` - AArch64 with stub GIC macros via
//!   `freertos_kernel.Config.extra_c_macros`.
//! - `riscv32` - RV32IMAC + CLINT; uses
//!   `freertos_kernel.Config.kernel_include_paths` for the chip-
//!   specific extensions header.
//! - `posix` - Linux x86_64-musl simulator; sets
//!   `freertos_kernel.Config.port_subdir` to
//!   `portable/ThirdParty/GCC/Posix` and lets the helper auto-flip
//!   `freertos_kernel.Config.link_libc` from `std.Target.Os.Tag`.

const std = @import("std");
const freertos_kernel = @import("freertos_kernel");

pub fn build(b: *std.Build) void {
    const optimize = b.standardOptimizeOption(.{});

    addCortexM0Plus(b, optimize);
    addCortexM85(b, optimize);
    addAArch64(b, optimize);
    addRiscV(b, optimize);
    addPosix(b, optimize);
}

fn addCortexM0Plus(b: *std.Build, optimize: std.builtin.OptimizeMode) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m0plus },
        .os_tag = .freestanding,
        .abi = .eabi,
    });
    const fk = freertos_kernel.addFreertosKernelModule(b, target, optimize, .{
        .cpu_clock_hz = 32_000_000,
        .heap_size_bytes = 4096,
    });
    addExampleExe(b, "cortex-m0plus", target, optimize, fk, .freestanding);
}

fn addCortexM85(b: *std.Build, optimize: std.builtin.OptimizeMode) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        // M85 carries FP-Armv8 + MVE features; the helper auto-detects
        // `enable_fpu` and `enable_mve` from these.
        .cpu_features_add = std.Target.arm.featureSet(&.{ .fp_armv8d16sp, .mve }),
        .os_tag = .freestanding,
        .abi = .eabi,
    });
    const fk = freertos_kernel.addFreertosKernelModule(b, target, optimize, .{
        .cpu_clock_hz = 480_000_000,
        .heap_size_bytes = 16 * 1024,
    });
    addExampleExe(b, "cortex-m85", target, optimize, fk, .freestanding);
}

fn addAArch64(b: *std.Build, optimize: std.builtin.OptimizeMode) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .aarch64,
        .cpu_model = .{ .explicit = &std.Target.aarch64.cpu.cortex_a53 },
        .os_tag = .freestanding,
        .abi = .none,
    });
    const fk = freertos_kernel.addFreertosKernelModule(b, target, optimize, .{
        .cpu_clock_hz = 1_200_000_000,
        .heap_size_bytes = 64 * 1024,
    });
    // Real silicon supplies these from its SoC's GIC layout; the
    // stubs here just satisfy the port's compile-time checks.
    fk.addCMacro("configINTERRUPT_CONTROLLER_BASE_ADDRESS", "0xF8F00000");
    fk.addCMacro("configINTERRUPT_CONTROLLER_CPU_INTERFACE_OFFSET", "0x100");
    fk.addCMacro("configUNIQUE_INTERRUPT_PRIORITIES", "32");
    fk.addCMacro("configMAX_API_CALL_INTERRUPT_PRIORITY", "18");
    fk.addCMacro("configSETUP_TICK_INTERRUPT()", "");
    addExampleExe(b, "aarch64-cortex-a53", target, optimize, fk, .freestanding);
}

fn addRiscV(b: *std.Build, optimize: std.builtin.OptimizeMode) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .riscv32,
        .cpu_model = .{ .explicit = &std.Target.riscv.cpu.generic_rv32 },
        .cpu_features_add = std.Target.riscv.featureSet(&.{ .m, .a, .c }),
        .os_tag = .freestanding,
        .abi = .none,
    });
    const fk = freertos_kernel.addFreertosKernelModule(b, target, optimize, .{
        .cpu_clock_hz = 25_000_000,
        .heap_size_bytes = 8192,
    });
    // CLINT register stubs (real silicon points these at the chip's
    // memory-mapped mtime / mtimecmp) + the matching chip-extensions
    // header on the assembler include path.
    fk.addCMacro("configMTIME_BASE_ADDRESS", "0");
    fk.addCMacro("configMTIMECMP_BASE_ADDRESS", "0");
    fk.addCMacro("configISR_STACK_SIZE_WORDS", "128");
    fk.addIncludePath(freertos_kernel.kernelRoot(b)
        .path(b, "portable/GCC/RISC-V/chip_specific_extensions/RV32I_CLINT_no_extensions"));
    addExampleExe(b, "riscv32", target, optimize, fk, .freestanding);
}

fn addPosix(b: *std.Build, optimize: std.builtin.OptimizeMode) void {
    // musl headers translate cleanly through Zig's `@cImport`; glibc
    // would hit a `(unsigned long)-1` translation overflow.
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .abi = .musl,
    });
    const fk = freertos_kernel.addFreertosKernelModule(b, target, optimize, .{
        .cpu_clock_hz = 1_000_000_000,
        .heap_size_bytes = 1024 * 1024,
        .port_subdir = "portable/ThirdParty/GCC/Posix",
        .port_sources = &.{ "port.c", "utils/wait_for_event.c" },
    });
    // Posix port pulls glibc extensions (clock_gettime, robust mutexes).
    fk.addCMacro("_GNU_SOURCE", "1");
    addExampleExe(b, "posix", target, optimize, fk, .hosted);
}

// -------------------------------------------------------------------------
// Per-target boilerplate: build src/main.zig as an executable, wire the
// kernel module in, drop the ELF in zig-out/<name>/, register an alias.
// -------------------------------------------------------------------------
const EntryKind = enum { freestanding, hosted };

fn addExampleExe(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    fk: *std.Build.Module,
    entry_kind: EntryKind,
) void {
    const exe = b.addExecutable(.{
        .name = b.fmt("freertos_example_{s}", .{name}),
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    exe.root_module.addImport("freertos_kernel", fk);
    switch (entry_kind) {
        .freestanding => exe.entry = .{ .symbol_name = "_start" },
        .hosted => {},
    }

    const install = b.addInstallArtifact(exe, .{
        .dest_dir = .{ .override = .{ .custom = name } },
    });
    b.getInstallStep().dependOn(&install.step);

    const step = b.step(name, b.fmt("Build the FreeRTOS example for {s}", .{name}));
    step.dependOn(&install.step);
}
