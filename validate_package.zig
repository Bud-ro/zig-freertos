//! Implementation of the `validate-package` build step. Imported by
//! the package's own `build.zig`; not part of the consumer-facing
//! API. Lives in its own file so `build.zig` stays focused on the
//! public surface.
//!
//! The step:
//!
//! 1. Cross-compiles every `ports.Support.auto` / `ports.Support.manual`
//!    entry in `ports.all_ports` as a static lib (no link step).
//! 2. Runs the comptime drift tests in `src/validate.zig`.
//! 3. Walks the upstream + submodule trees for ports the catalog
//!    doesn't reference.

const std = @import("std");
const root = @import("build.zig");
const ports = @import("src/ports.zig");

/// Wire `validate-package` into the given step.
pub fn run(b: *std.Build, optimize: std.builtin.OptimizeMode, step: *std.Build.Step) void {
    addValidationMatrix(b, optimize, step);
    addDriftTests(b, step);
    addTreeScan(b, step);
}

fn addValidationMatrix(b: *std.Build, optimize: std.builtin.OptimizeMode, step: *std.Build.Step) void {
    for (ports.all_ports) |p| {
        if (shouldSkip(p.name)) |_| continue;
        validatePort(b, optimize, step, p);
    }
}

fn validatePort(
    b: *std.Build,
    optimize: std.builtin.OptimizeMode,
    step: *std.Build.Step,
    p: ports.Port,
) void {
    switch (p.support) {
        .auto => |a| {
            const tq = targetQuery(a.arch, a.cpu_models[0]) orelse return;
            const target = b.resolveTargetQuery(tq);
            // Leave Config.port_subdir/sources null so the auto-
            // lookup hits this entry; only the variant flags differ.
            const cfg = variantConfig(p);
            const fk = root.addFreertosKernelModule(b, target, optimize, cfg);
            applyStubs(b, fk, p);
            step.dependOn(&validationLib(b, fk, p.name).step);
        },
        .manual => |m| {
            const tq = targetQuery(m.arch, m.cpu_model orelse defaultCpuFor(m.arch) orelse return) orelse return;
            const target = b.resolveTargetQuery(tq);
            // Bypass the lookup - feed port_subdir / sources / root
            // straight from the catalog entry.
            var cfg = variantConfig(p);
            cfg.port_subdir = p.subdir;
            cfg.port_sources = p.sources;
            cfg.port_root = switch (p.root) {
                .kernel => null,
                .partner => root.partnerPortsRoot(b),
                .community => root.communityPortsRoot(b),
            };
            const fk = root.addFreertosKernelModule(b, target, optimize, cfg);
            applyStubs(b, fk, p);
            step.dependOn(&validationLib(b, fk, p.name).step);
        },
        // Catalog entries we can't compile in-tree: documentation +
        // drift-test targets only. Users on these ports use the
        // upstream kernel with their own toolchain.
        .no_zig_codegen, .needs_sdk, .blocked => {},
    }
}

fn validationLib(b: *std.Build, mod: *std.Build.Module, port_name: []const u8) *std.Build.Step.Compile {
    return b.addLibrary(.{
        .name = b.fmt("validate_{s}", .{sanitize(b, port_name)}),
        .linkage = .static,
        .root_module = mod,
    });
}

fn addDriftTests(b: *std.Build, step: *std.Build.Step) void {
    const t = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/validate.zig"),
            .target = b.graph.host,
        }),
    });
    step.dependOn(&b.addRunArtifact(t).step);
}

fn addTreeScan(b: *std.Build, step: *std.Build.Step) void {
    const exe = b.addExecutable(.{
        .name = "scan_port_tree",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/scan_port_tree.zig"),
            .target = b.graph.host,
        }),
    });
    exe.root_module.addImport("ports", b.createModule(.{
        .root_source_file = b.path("src/ports.zig"),
    }));
    const run_step = b.addRunArtifact(exe);
    run_step.addDirectoryArg(root.kernelRoot(b));
    run_step.addDirectoryArg(root.partnerPortsRoot(b));
    run_step.addDirectoryArg(root.communityPortsRoot(b));
    step.dependOn(&run_step.step);
}

/// Ports whose catalog entry is honest but `validate-package` can't
/// reach a clean compile without extra glue (vendor BSP, MPU region
/// setup, secure-firmware companion build, ...). The matrix skips
/// them; real callers can still build them via `Config` overrides.
const validation_skip = [_]struct {
    name: []const u8,
    reason: []const u8,
}{
    .{ .name = "ARM_CM3_MPU", .reason = "MPU asm wrappers need region-setup symbols" },
    .{ .name = "ARM_CM4_MPU", .reason = "MPU asm + FPU feature interaction; needs region setup macros" },
    .{ .name = "ARM_CM23", .reason = "TrustZone-paired build needs companion secure firmware project" },
    .{ .name = "ARM_CM33", .reason = "TrustZone-paired build needs companion secure firmware project" },
    .{ .name = "ARM_CM35P", .reason = "TrustZone-paired build needs companion secure firmware project" },
    .{ .name = "ARM_CM52", .reason = "TrustZone-paired build needs companion secure firmware project" },
    .{ .name = "ARM_CM55", .reason = "TrustZone-paired build needs companion secure firmware project" },
    .{ .name = "ARM_CM85", .reason = "TrustZone-paired build needs companion secure firmware project" },
    .{ .name = "ARM_STAR_MC3", .reason = "STAR-MC3 (Cortex-M55 derivative) needs MVE + secure config" },
    .{ .name = "ARM_STAR_MC3_NTZ", .reason = "STAR-MC3 NTZ needs MVE + extra port config" },
    .{ .name = "ARM_CR82", .reason = "Cortex-R82 port needs vendor BSP" },
    .{ .name = "ARM_CRx_MPU", .reason = "Cortex-R MPU port needs vendor BSP" },
    .{ .name = "ARM_CRx_No_GIC", .reason = "Cortex-R no-GIC port needs vendor BSP" },
    .{ .name = "ARM7_LPC2000", .reason = "Legacy ARM7 + LPC SFR symbols not stubbed" },
    .{ .name = "ARM7_LPC23xx", .reason = "Legacy ARM7 + LPC SFR symbols; __attribute__((naked)) C-body unsupported by Clang" },
    .{ .name = "ARM7_AT91FR40008", .reason = "Legacy ARM7 + AT91 SFR symbols not stubbed" },
    .{ .name = "ARM7_AT91SAM7S", .reason = "Legacy ARM7 + AT91 SFR symbols not stubbed" },
    .{ .name = "STR75x", .reason = "Legacy STR75x SFR symbols not stubbed" },
    .{ .name = "IA32_flat", .reason = "x86 freestanding port needs IDT / PIT setup" },
    .{ .name = "GCC/RISC-V_RV32_SMP_QEMU_VIRT", .reason = "SMP QEMU virt port needs CLINT/PLIC stubs" },
    .{ .name = "RISC-V_RV32_MPU", .reason = "RV32 MPU port needs region-setup symbols" },
    .{ .name = "GCC/RISC-V_XUANTIE_C908", .reason = "C908 port has chip-specific extensions not in upstream" },
};

fn shouldSkip(name: []const u8) ?[]const u8 {
    for (validation_skip) |s| if (std.mem.eql(u8, s.name, name)) return s.reason;
    return null;
}

/// Per-port `Config` variant flags so `lookupForTarget` resolves to
/// this exact catalog entry.
fn variantConfig(p: ports.Port) root.Config {
    var cfg: root.Config = .{};
    if (p.support == .auto) for (p.support.auto.variants) |vp| {
        const ref: *bool = switch (vp.flag) {
            .enable_mpu => &cfg.enable_mpu,
            .enable_trustzone => &cfg.enable_trustzone,
            .cortex_m7_r0p1 => &cfg.cortex_m7_r0p1,
            .aarch64_sre => &cfg.aarch64_sre,
        };
        ref.* = vp.required;
    };
    return cfg;
}

/// SoC-specific macros / include paths the validation matrix adds
/// to the freshly-built kernel module so Cortex-A / AArch64 / RISC-V
/// ports satisfy their compile-time `#error` checks. Real callers
/// replace these with the addresses for their actual chip.
fn applyStubs(b: *std.Build, mod: *std.Build.Module, p: ports.Port) void {
    if (std.mem.startsWith(u8, p.name, "ARM_AARCH64") or std.mem.eql(u8, p.name, "ARM_CR5")) {
        mod.addCMacro("configINTERRUPT_CONTROLLER_BASE_ADDRESS", "0xF8F00000");
        mod.addCMacro("configINTERRUPT_CONTROLLER_CPU_INTERFACE_OFFSET", "0x100");
        mod.addCMacro("configUNIQUE_INTERRUPT_PRIORITIES", "32");
        mod.addCMacro("configMAX_API_CALL_INTERRUPT_PRIORITY", "18");
        mod.addCMacro("configSETUP_TICK_INTERRUPT()", "");
    }
    if (std.mem.eql(u8, p.name, "RISC-V") or
        std.mem.startsWith(u8, p.name, "GCC/RISC-V") or
        std.mem.startsWith(u8, p.name, "RISC-V_RV32"))
    {
        mod.addCMacro("configMTIME_BASE_ADDRESS", "0");
        mod.addCMacro("configMTIMECMP_BASE_ADDRESS", "0");
        mod.addCMacro("configISR_STACK_SIZE_WORDS", "128");
        mod.addIncludePath(root.kernelRoot(b).path(b, "portable/GCC/RISC-V/chip_specific_extensions/RV32I_CLINT_no_extensions"));
    }
}

/// `std.Target.Query` for a validation build. Returns null when the
/// arch / CPU model isn't wired up here (the matrix then skips this
/// port; drift tests + tree scan still cover it).
fn targetQuery(arch: std.Target.Cpu.Arch, cpu_model: []const u8) ?std.Target.Query {
    return switch (arch) {
        .thumb => .{
            .cpu_arch = .thumb,
            .cpu_model = explicitArmCpu(cpu_model) orelse return null,
            .cpu_features_add = thumbFeatures(cpu_model),
            .os_tag = .freestanding,
            .abi = .eabi,
        },
        .arm => .{
            .cpu_arch = .arm,
            .cpu_model = explicitArmCpu(cpu_model) orelse return null,
            .os_tag = .freestanding,
            .abi = .eabi,
        },
        .aarch64 => .{
            .cpu_arch = .aarch64,
            .cpu_model = explicitAArch64Cpu(cpu_model) orelse return null,
            .os_tag = .freestanding,
            .abi = .none,
        },
        .riscv32 => .{
            .cpu_arch = .riscv32,
            .cpu_model = explicitRiscvCpu(cpu_model) orelse return null,
            .cpu_features_add = std.Target.riscv.featureSet(&.{ .m, .a, .c }),
            .os_tag = .freestanding,
            .abi = .none,
        },
        .x86 => .{ .cpu_arch = .x86, .os_tag = .freestanding, .abi = .none },
        .x86_64 => .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl },
        .msp430 => .{ .cpu_arch = .msp430, .os_tag = .freestanding, .abi = .none },
        else => null,
    };
}

fn explicitArmCpu(name: []const u8) ?std.Target.Query.CpuModel {
    inline for (@typeInfo(std.Target.arm.cpu).@"struct".decls) |d| {
        if (std.mem.eql(u8, d.name, name)) {
            return .{ .explicit = &@field(std.Target.arm.cpu, d.name) };
        }
    }
    return null;
}

fn explicitAArch64Cpu(name: []const u8) ?std.Target.Query.CpuModel {
    inline for (@typeInfo(std.Target.aarch64.cpu).@"struct".decls) |d| {
        if (std.mem.eql(u8, d.name, name)) {
            return .{ .explicit = &@field(std.Target.aarch64.cpu, d.name) };
        }
    }
    return null;
}

fn explicitRiscvCpu(name: []const u8) ?std.Target.Query.CpuModel {
    inline for (@typeInfo(std.Target.riscv.cpu).@"struct".decls) |d| {
        if (std.mem.eql(u8, d.name, name)) {
            return .{ .explicit = &@field(std.Target.riscv.cpu, d.name) };
        }
    }
    return null;
}

fn defaultCpuFor(arch: std.Target.Cpu.Arch) ?[]const u8 {
    return switch (arch) {
        .thumb => "cortex_m0plus",
        .arm => "arm7tdmi",
        .aarch64 => "cortex_a53",
        .riscv32 => "generic_rv32",
        .x86 => "i386",
        else => null,
    };
}

/// FPU / MVE features the port's asm needs the assembler to accept.
/// The `Config` auto-detector reads the same features back to set
/// `enable_fpu` / `enable_mve`.
fn thumbFeatures(cpu_model: []const u8) std.Target.Cpu.Feature.Set {
    if (std.mem.eql(u8, cpu_model, "cortex_m4") or std.mem.eql(u8, cpu_model, "cortex_m7")) {
        return std.Target.arm.featureSet(&.{.vfp4d16sp});
    }
    if (std.mem.eql(u8, cpu_model, "cortex_m55") or std.mem.eql(u8, cpu_model, "cortex_m85") or
        std.mem.eql(u8, cpu_model, "cortex_m52"))
    {
        return std.Target.arm.featureSet(&.{ .fp_armv8d16sp, .mve });
    }
    return std.Target.arm.featureSet(&.{});
}

fn sanitize(b: *std.Build, name: []const u8) []const u8 {
    const out = b.allocator.dupe(u8, name) catch @panic("OOM");
    for (out) |*c| if (c.* == '/' or c.* == ' ' or c.* == '(' or c.* == ')') {
        c.* = '_';
    };
    return out;
}
