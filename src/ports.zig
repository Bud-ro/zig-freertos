//! Exhaustive catalog of every FreeRTOS port the package knows
//! about. Single source of truth for `addFreertosKernelModule`'s
//! auto-resolver and the `validate-package` build matrix.
//!
//! Each `Port` carries a `Support` tag:
//!
//! - `Support.auto` - `addFreertosKernelModule` routes here when
//!   `std.Target.Cpu.Model.name` + `LookupKnobs` match.
//! - `Support.manual` - buildable, but no CPU model uniquely picks
//!   it; the caller passes `Config.port_subdir` / `Config.port_root`
//!   explicitly.
//! - `Support.no_zig_codegen` - Zig can't emit code for this ISA.
//!   `ZigCodegenCheck.zig_arch_field` names the `std.Target.Cpu.Arch`
//!   field that *would* exist once Zig adds support; the drift test
//!   in `validate.zig` compile-errors when that field appears.
//! - `Support.needs_sdk` - port compiles only with a vendor SDK we
//!   don't ship (Pico SDK, avr-libc, Xilinx standalone BSP, ESP-IDF,
//!   ...).
//! - `Support.blocked` - port would build in principle but is
//!   blocked by a known toolchain bug (e.g. legacy FPU mnemonics vs
//!   Clang's integrated assembler).
//!
//! `validate-package` cross-compiles `Support.auto` and
//! `Support.manual` ports as static libs and skips the rest; those
//! catalog entries are documentation + drift-test targets only.

const std = @import("std");

/// Where a port's sources live.
pub const PortRoot = enum {
    /// Upstream FreeRTOS-Kernel (`build.zig.zon` dep `freertos_kernel_upstream`).
    kernel,
    /// `FreeRTOS-Kernel-Partner-Supported-Ports` submodule.
    partner,
    /// `FreeRTOS-Kernel-Community-Supported-Ports` submodule.
    community,
};

/// `Config` flag names that `AutoMatch.variants` predicates can
/// constrain on.
pub const Variant = enum {
    enable_mpu,
    enable_trustzone,
    cortex_m7_r0p1,
    aarch64_sre,
};

/// `Support.auto` entries fire only when each predicate matches the
/// corresponding `LookupKnobs` field.
pub const VariantPredicate = struct {
    flag: Variant,
    required: bool,
};

pub const AutoMatch = struct {
    arch: std.Target.Cpu.Arch,
    /// CPU model names. The rule matches if `std.Target.Cpu.Model.name`
    /// equals one of them.
    cpu_models: []const []const u8,
    /// All predicates must hold. Empty = no variant constraint.
    variants: []const VariantPredicate = &.{},
};

pub const ManualHint = struct {
    /// Zig arch the port codegens for. Used by `validate-package`
    /// to pick a representative target.
    arch: std.Target.Cpu.Arch,
    /// CPU model name (looked up as `std.Target.<arch>.cpu.<this>`).
    /// `null` falls back to a per-arch default in `build.zig`.
    cpu_model: ?[]const u8 = null,
};

pub const ZigCodegenCheck = struct {
    /// `std.Target.Cpu.Arch` field that would exist once Zig adds
    /// codegen for this ISA. The drift test in `validate.zig`
    /// compile-errors when `@hasField` on this name turns true.
    zig_arch_field: []const u8,
};

pub const NeedsSdk = struct {
    /// Human-readable SDK / BSP name (Pico SDK, avr-libc, Xilinx
    /// standalone, ESP-IDF, ...).
    sdk: []const u8,
    /// Architecture this port targets, for documentation.
    arch: std.Target.Cpu.Arch,
};

pub const Support = union(enum) {
    auto: AutoMatch,
    manual: ManualHint,
    no_zig_codegen: ZigCodegenCheck,
    needs_sdk: NeedsSdk,
    blocked: []const u8,
};

pub const Port = struct {
    /// Display name (e.g. `ARM_CM0`, `GCC/AVR_AVRDx`).
    name: []const u8,
    root: PortRoot,
    /// Path under the chosen root.
    subdir: []const u8,
    /// Source files relative to `subdir`.
    sources: []const []const u8,
    support: Support,
};

/// Knobs passed to `lookupForTarget` to disambiguate `Support.auto`
/// entries (NTZ vs TrustZone-paired, M7 r0p1 vs default, etc.).
pub const LookupKnobs = struct {
    enable_mpu: bool = false,
    enable_trustzone: bool = false,
    cortex_m7_r0p1: bool = false,
    aarch64_sre: bool = false,
};

/// Resolve the auto-mapped `Port` for a target + `LookupKnobs`.
/// `null` means no rule matched; the caller falls back to its
/// explicit `Config.port_subdir` override.
pub fn lookupForTarget(target: std.Target, knobs: LookupKnobs) ?Port {
    for (all_ports) |p| {
        const a = switch (p.support) {
            .auto => |x| x,
            else => continue,
        };
        if (a.arch != target.cpu.arch) continue;
        var name_match = false;
        for (a.cpu_models) |m| {
            if (std.mem.eql(u8, m, target.cpu.model.name)) {
                name_match = true;
                break;
            }
        }
        if (!name_match) continue;
        var variants_ok = true;
        for (a.variants) |vp| {
            const value = switch (vp.flag) {
                .enable_mpu => knobs.enable_mpu,
                .enable_trustzone => knobs.enable_trustzone,
                .cortex_m7_r0p1 => knobs.cortex_m7_r0p1,
                .aarch64_sre => knobs.aarch64_sre,
            };
            if (value != vp.required) {
                variants_ok = false;
                break;
            }
        }
        if (variants_ok) return p;
    }
    return null;
}

const v = struct {
    /// Convenience constructor for `VariantPredicate` values used in
    /// the catalog table below.
    fn pred(flag: Variant, required: bool) VariantPredicate {
        return .{ .flag = flag, .required = required };
    }
};

// =========================================================================
// Exhaustive table
// =========================================================================

pub const all_ports: []const Port = &.{
    // ========================================================
    // Upstream kernel: ARMv6-M / ARMv7-M / ARMv7E-M
    // ========================================================
    .{
        .name = "ARM_CM0",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM0",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{ "cortex_m0", "cortex_m0plus", "cortex_m1" },
        } },
    },
    .{
        .name = "ARM_CM3",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM3",
        .sources = &.{"port.c"},
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m3"},
            .variants = &.{v.pred(.enable_mpu, false)},
        } },
    },
    .{
        .name = "ARM_CM3_MPU",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM3_MPU",
        .sources = &.{ "port.c", "mpu_wrappers_v2_asm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m3"},
            .variants = &.{v.pred(.enable_mpu, true)},
        } },
    },
    .{
        .name = "ARM_CM4F",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM4F",
        .sources = &.{"port.c"},
        .support = .{
            .auto = .{
                .arch = .thumb,
                // M4F port; non-r0p1 M7 also lives here per upstream ReadMe.
                .cpu_models = &.{ "cortex_m4", "cortex_m7" },
                .variants = &.{
                    v.pred(.enable_mpu, false),
                    v.pred(.cortex_m7_r0p1, false),
                },
            },
        },
    },
    .{
        .name = "ARM_CM4_MPU",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM4_MPU",
        .sources = &.{ "port.c", "mpu_wrappers_v2_asm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m4"},
            .variants = &.{v.pred(.enable_mpu, true)},
        } },
    },
    .{
        .name = "ARM_CM7/r0p1",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM7/r0p1",
        .sources = &.{"port.c"},
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m7"},
            .variants = &.{v.pred(.cortex_m7_r0p1, true)},
        } },
    },

    // ========================================================
    // Upstream kernel: ARMv8-M (paired-secure + NTZ variants)
    // ========================================================
    .{
        .name = "ARM_CM23_NTZ",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM23_NTZ/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m23"},
            .variants = &.{v.pred(.enable_trustzone, false)},
        } },
    },
    .{
        .name = "ARM_CM23",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM23/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m23"},
            .variants = &.{v.pred(.enable_trustzone, true)},
        } },
    },
    .{
        .name = "ARM_CM33_NTZ",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM33_NTZ/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m33"},
            .variants = &.{v.pred(.enable_trustzone, false)},
        } },
    },
    .{
        .name = "ARM_CM33",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM33/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m33"},
            .variants = &.{v.pred(.enable_trustzone, true)},
        } },
    },
    .{
        .name = "ARM_CM35P_NTZ",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM35P_NTZ/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m35p"},
            .variants = &.{v.pred(.enable_trustzone, false)},
        } },
    },
    .{
        .name = "ARM_CM35P",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM35P/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m35p"},
            .variants = &.{v.pred(.enable_trustzone, true)},
        } },
    },
    .{
        .name = "ARM_CM52_NTZ",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM52_NTZ/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m52"},
            .variants = &.{v.pred(.enable_trustzone, false)},
        } },
    },
    .{
        .name = "ARM_CM52",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM52/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m52"},
            .variants = &.{v.pred(.enable_trustzone, true)},
        } },
    },
    .{
        .name = "ARM_CM55_NTZ",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM55_NTZ/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m55"},
            .variants = &.{v.pred(.enable_trustzone, false)},
        } },
    },
    .{
        .name = "ARM_CM55",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM55/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m55"},
            .variants = &.{v.pred(.enable_trustzone, true)},
        } },
    },
    .{
        .name = "ARM_CM85_NTZ",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM85_NTZ/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m85"},
            .variants = &.{v.pred(.enable_trustzone, false)},
        } },
    },
    .{
        .name = "ARM_CM85",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CM85/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .auto = .{
            .arch = .thumb,
            .cpu_models = &.{"cortex_m85"},
            .variants = &.{v.pred(.enable_trustzone, true)},
        } },
    },
    // No Zig CPU model maps to STAR-MC3 (we have only `star_mc1`).
    .{
        .name = "ARM_STAR_MC3_NTZ",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_STAR_MC3_NTZ/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .manual = .{ .arch = .thumb } },
    },
    .{
        .name = "ARM_STAR_MC3",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_STAR_MC3/non_secure",
        .sources = &.{ "port.c", "portasm.c" },
        .support = .{ .manual = .{ .arch = .thumb } },
    },

    // ========================================================
    // Upstream kernel: ARM Cortex-A / R / AArch64
    // ========================================================
    .{
        .name = "ARM_CA9",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CA9",
        .sources = &.{ "port.c", "portASM.S" },
        // portASM.S uses legacy FMRXNE / VPUSHNE mnemonics that
        // Clang's integrated assembler rejects regardless of -mfpu.
        .support = .{ .blocked = "portASM.S uses legacy FMRXNE/VPUSHNE FPU mnemonics that Clang's integrated assembler refuses; needs an external GCC arm-none-eabi build" },
    },
    .{
        .name = "ARM_CR5",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CR5",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{ .auto = .{
            .arch = .arm,
            .cpu_models = &.{"cortex_r5"},
        } },
    },
    .{
        .name = "ARM_CR82",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CR82",
        .sources = &.{ "port.c", "portASM.S", "mpu_wrappers_v2_asm.c" },
        // Zig has no `cortex_r82` CPU model yet.
        .support = .{ .manual = .{ .arch = .arm } },
    },
    .{
        .name = "ARM_CRx_MPU",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CRx_MPU",
        .sources = &.{ "port.c", "portASM.S", "mpu_wrappers_v2_asm.S" },
        .support = .{ .manual = .{ .arch = .arm } },
    },
    .{
        .name = "ARM_CRx_No_GIC",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CRx_No_GIC",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{ .manual = .{ .arch = .arm } },
    },
    .{
        .name = "ARM_AARCH64",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_AARCH64",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{
            .auto = .{
                .arch = .aarch64,
                // Every AArch64 Cortex-A model + `generic` routes
                // through this single port - the kernel doesn't
                // differentiate between A53 and A78. Add new CPU
                // names here when Zig grows them.
                .cpu_models = &.{
                    "cortex_a34",  "cortex_a35",  "cortex_a53",   "cortex_a55",
                    "cortex_a57",  "cortex_a65",  "cortex_a65ae", "cortex_a72",
                    "cortex_a73",  "cortex_a75",  "cortex_a76",   "cortex_a76ae",
                    "cortex_a77",  "cortex_a78",  "cortex_a78ae", "cortex_a78c",
                    "cortex_a510", "cortex_a710", "cortex_a720",  "cortex_a715",
                    "cortex_a725", "generic",     "cortex_r82",
                },
                .variants = &.{v.pred(.aarch64_sre, false)},
            },
        },
    },
    .{
        .name = "ARM_AARCH64_SRE",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_AARCH64_SRE",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{ .auto = .{
            .arch = .aarch64,
            .cpu_models = &.{
                "cortex_a34",  "cortex_a35",  "cortex_a53",   "cortex_a55",
                "cortex_a57",  "cortex_a65",  "cortex_a65ae", "cortex_a72",
                "cortex_a73",  "cortex_a75",  "cortex_a76",   "cortex_a76ae",
                "cortex_a77",  "cortex_a78",  "cortex_a78ae", "cortex_a78c",
                "cortex_a510", "cortex_a710", "cortex_a720",  "cortex_a715",
                "cortex_a725", "generic",     "cortex_r82",
            },
            .variants = &.{v.pred(.aarch64_sre, true)},
        } },
    },
    .{
        .name = "ARM_CA53_64_BIT",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CA53_64_BIT",
        .sources = &.{},
        .support = .{ .blocked = "empty in V11.3.0; use Partner-Supported-Ports/TI or Community-Supported-Ports/GCC/CORTEX_A53_64-bit_UltraScale_MPSoC" },
    },
    .{
        .name = "ARM_CA53_64_BIT_SRE",
        .root = .kernel,
        .subdir = "portable/GCC/ARM_CA53_64_BIT_SRE",
        .sources = &.{},
        .support = .{ .blocked = "empty in V11.3.0; use partner / community submodule equivalents" },
    },

    // ========================================================
    // Upstream kernel: classic ARM7 (ARMv4T)
    // ========================================================
    .{
        .name = "ARM7_LPC2000",
        .root = .kernel,
        .subdir = "portable/GCC/ARM7_LPC2000",
        .sources = &.{ "port.c", "portISR.c" },
        .support = .{ .manual = .{ .arch = .arm, .cpu_model = "arm7tdmi" } },
    },
    .{
        .name = "ARM7_LPC23xx",
        .root = .kernel,
        .subdir = "portable/GCC/ARM7_LPC23xx",
        .sources = &.{ "port.c", "portISR.c" },
        .support = .{ .manual = .{ .arch = .arm, .cpu_model = "arm7tdmi" } },
    },
    .{
        .name = "ARM7_AT91FR40008",
        .root = .kernel,
        .subdir = "portable/GCC/ARM7_AT91FR40008",
        .sources = &.{ "port.c", "portISR.c" },
        .support = .{ .manual = .{ .arch = .arm, .cpu_model = "arm7tdmi" } },
    },
    .{
        .name = "ARM7_AT91SAM7S",
        .root = .kernel,
        .subdir = "portable/GCC/ARM7_AT91SAM7S",
        .sources = &.{ "port.c", "portISR.c", "lib_AT91SAM7X256.c" },
        .support = .{ .manual = .{ .arch = .arm, .cpu_model = "arm7tdmi" } },
    },
    .{
        .name = "STR75x",
        .root = .kernel,
        .subdir = "portable/GCC/STR75x",
        .sources = &.{ "port.c", "portISR.c" },
        .support = .{ .manual = .{ .arch = .arm, .cpu_model = "arm7tdmi" } },
    },

    // ========================================================
    // Upstream kernel: RISC-V
    // ========================================================
    .{
        .name = "RISC-V",
        .root = .kernel,
        .subdir = "portable/GCC/RISC-V",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{
            .auto = .{
                .arch = .riscv32,
                // Match any RV32 model.
                .cpu_models = &.{ "generic_rv32", "baseline_rv32", "sifive_e20", "sifive_e21", "sifive_e24", "sifive_e31", "sifive_e34", "sifive_e76" },
            },
        },
    },

    // ========================================================
    // Upstream kernel: 16/32-bit ISAs with Zig codegen
    // ========================================================
    .{
        .name = "MSP430F449",
        .root = .kernel,
        .subdir = "portable/GCC/MSP430F449",
        .sources = &.{"port.c"},
        .support = .{ .manual = .{ .arch = .msp430 } },
    },
    .{
        .name = "IA32_flat",
        .root = .kernel,
        .subdir = "portable/GCC/IA32_flat",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{ .manual = .{ .arch = .x86, .cpu_model = "i386" } },
    },
    .{
        .name = "MicroBlazeV9",
        .root = .kernel,
        .subdir = "portable/GCC/MicroBlazeV9",
        .sources = &.{ "port.c", "port_exceptions.c", "portasm.S" },
        .support = .{
            .needs_sdk = .{
                .sdk = "Xilinx standalone BSP (xil_io, microblaze_*)",
                .arch = .arm, // Zig has no microblaze; emit C bundle only.
            },
        },
    },
    .{
        .name = "MicroBlazeV8",
        .root = .kernel,
        .subdir = "portable/GCC/MicroBlazeV8",
        .sources = &.{ "port.c", "port_exceptions.c", "portasm.S" },
        .support = .{ .needs_sdk = .{ .sdk = "Xilinx standalone BSP", .arch = .arm } },
    },
    .{
        .name = "MicroBlaze",
        .root = .kernel,
        .subdir = "portable/GCC/MicroBlaze",
        .sources = &.{ "port.c", "portasm.s" },
        .support = .{ .needs_sdk = .{ .sdk = "Xilinx standalone BSP", .arch = .arm } },
    },
    .{
        .name = "PPC440_Xilinx",
        .root = .kernel,
        .subdir = "portable/GCC/PPC440_Xilinx",
        .sources = &.{ "port.c", "portasm.S" },
        .support = .{ .needs_sdk = .{ .sdk = "Xilinx standalone BSP", .arch = .powerpc } },
    },
    .{
        .name = "PPC405_Xilinx",
        .root = .kernel,
        .subdir = "portable/GCC/PPC405_Xilinx",
        .sources = &.{ "port.c", "portasm.S" },
        .support = .{ .needs_sdk = .{ .sdk = "Xilinx standalone BSP", .arch = .powerpc } },
    },
    .{
        .name = "ATMega323",
        .root = .kernel,
        .subdir = "portable/GCC/ATMega323",
        .sources = &.{"port.c"},
        .support = .{ .needs_sdk = .{ .sdk = "avr-libc", .arch = .avr } },
    },

    // ========================================================
    // Upstream kernel: ISAs Zig doesn't codegen for
    // ========================================================
    .{
        .name = "AVR32_UC3",
        .root = .kernel,
        .subdir = "portable/GCC/AVR32_UC3",
        .sources = &.{ "port.c", "exception.S" },
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "avr32" } },
    },
    .{
        .name = "ColdFire_V2",
        .root = .kernel,
        .subdir = "portable/GCC/ColdFire_V2",
        .sources = &.{ "port.c", "portasm.S" },
        // Zig has `m68k` arch; ColdFire is an m68k-compatible ISA.
        .support = .{ .manual = .{ .arch = .m68k } },
    },
    .{
        .name = "MCF5235",
        .root = .kernel,
        .subdir = "portable/GCC/MCF5235",
        .sources = &.{},
        .support = .{ .blocked = "empty in V11.3.0 - use ColdFire_V2 instead" },
    },
    .{
        .name = "H8S2329",
        .root = .kernel,
        .subdir = "portable/GCC/H8S2329",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "h8" } },
    },
    .{
        .name = "HCS12",
        .root = .kernel,
        .subdir = "portable/GCC/HCS12",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "m68hc12" } },
    },
    .{
        .name = "NiosII",
        .root = .kernel,
        .subdir = "portable/GCC/NiosII",
        .sources = &.{ "port.c", "port_asm.S" },
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "nios2" } },
    },
    .{
        .name = "CORTUS_APS3",
        .root = .kernel,
        .subdir = "portable/GCC/CORTUS_APS3",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "cortus" } },
    },
    .{
        .name = "TriCore_1782",
        .root = .kernel,
        .subdir = "portable/GCC/TriCore_1782",
        .sources = &.{ "port.c", "porttrap.c" },
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "tricore" } },
    },
    .{
        .name = "RL78",
        .root = .kernel,
        .subdir = "portable/GCC/RL78",
        .sources = &.{ "port.c", "portasm.S" },
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rl78" } },
    },
    .{
        .name = "RX100",
        .root = .kernel,
        .subdir = "portable/GCC/RX100",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rx" } },
    },
    .{
        .name = "RX200",
        .root = .kernel,
        .subdir = "portable/GCC/RX200",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rx" } },
    },
    .{
        .name = "RX600",
        .root = .kernel,
        .subdir = "portable/GCC/RX600",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rx" } },
    },
    .{
        .name = "RX600v2",
        .root = .kernel,
        .subdir = "portable/GCC/RX600v2",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rx" } },
    },
    .{
        .name = "RX700v3_DPFPU",
        .root = .kernel,
        .subdir = "portable/GCC/RX700v3_DPFPU",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rx" } },
    },

    // ========================================================
    // Upstream kernel: ThirdParty/GCC
    // ========================================================
    .{
        .name = "Posix",
        .root = .kernel,
        .subdir = "portable/ThirdParty/GCC/Posix",
        .sources = &.{ "port.c", "utils/wait_for_event.c" },
        // Posix simulator: any x86_64 / aarch64 / arm Linux host
        // would work, but it isn't a natural fit for `target.cpu`
        // matching since the choice depends on os_tag. Treat as
        // manual; the example wires it up explicitly.
        .support = .{ .manual = .{ .arch = .x86_64 } },
    },
    .{
        .name = "RP2040 (ThirdParty SMP)",
        .root = .kernel,
        .subdir = "portable/ThirdParty/GCC/RP2040",
        .sources = &.{"port.c"},
        .support = .{ .needs_sdk = .{ .sdk = "Raspberry Pi Pico SDK", .arch = .thumb } },
    },
    .{
        .name = "ATmega (ThirdParty)",
        .root = .kernel,
        .subdir = "portable/ThirdParty/GCC/ATmega",
        .sources = &.{"port.c"},
        .support = .{ .needs_sdk = .{ .sdk = "avr-libc", .arch = .avr } },
    },
    .{
        .name = "Xtensa_ESP32",
        .root = .kernel,
        .subdir = "portable/ThirdParty/GCC/Xtensa_ESP32",
        .sources = &.{
            "port.c",                   "port_common.c",    "port_systick.c",             "FreeRTOS-openocd.c",
            "xtensa_context.S",         "xtensa_init.c",    "xtensa_loadstore_handler.S", "xtensa_overlay_os_hook.c",
            "xtensa_vector_defaults.S", "xtensa_vectors.S", "portasm.S",
        },
        .support = .{ .needs_sdk = .{ .sdk = "ESP-IDF", .arch = .xtensa } },
    },
    .{
        .name = "ARM_TFM",
        .root = .kernel,
        .subdir = "portable/ThirdParty/GCC/ARM_TFM",
        .sources = &.{"os_wrapper_freertos.c"},
        .support = .{ .needs_sdk = .{ .sdk = "Trusted Firmware-M", .arch = .thumb } },
    },
    .{
        .name = "ARC_EM_HS",
        .root = .kernel,
        .subdir = "portable/ThirdParty/GCC/ARC_EM_HS",
        .sources = &.{ "port.c", "arc_freertos_exceptions.c", "arc_support.s", "freertos_tls.c" },
        // Zig has the `arc` arch tag, but the FreeRTOS port also pulls
        // in Synopsys EMSDK headers, so it's still manual in practice.
        .support = .{ .manual = .{ .arch = .arc } },
    },
    .{
        .name = "ARC_v1",
        .root = .kernel,
        .subdir = "portable/ThirdParty/GCC/ARC_v1",
        .sources = &.{ "port.c", "arc_freertos_exceptions.c", "arc_support.s" },
        .support = .{ .manual = .{ .arch = .arc } },
    },
    // portable/ThirdParty/GCC/RISC-V is a README-only stub pointing
    // at partner / community ports; no entry needed.

    // ========================================================
    // Partner-Supported-Ports submodule
    // ========================================================
    .{
        .name = "GCC/AVR_AVRDx",
        .root = .partner,
        .subdir = "GCC/AVR_AVRDx",
        .sources = &.{"port.c"},
        .support = .{ .needs_sdk = .{ .sdk = "avr-libc", .arch = .avr } },
    },
    .{
        .name = "GCC/AVR_Mega0",
        .root = .partner,
        .subdir = "GCC/AVR_Mega0",
        .sources = &.{"port.c"},
        .support = .{ .needs_sdk = .{ .sdk = "avr-libc", .arch = .avr } },
    },
    .{
        .name = "TI/CORTEX_A53_64-BIT_TI_AM64_SMP",
        .root = .partner,
        .subdir = "TI/CORTEX_A53_64-BIT_TI_AM64_SMP",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{ .needs_sdk = .{ .sdk = "TI Processor SDK (AM64)", .arch = .aarch64 } },
    },
    .{
        .name = "Cadence/Xtensa",
        .root = .partner,
        .subdir = "Cadence/Xtensa",
        .sources = &.{
            "port.c",           "asm-offsets.c",         "portasm.S",             "portclib.c",
            "mpu.S",            "portmpu.c",             "xtensa_context.S",      "xtensa_coproc_handler.S",
            "xtensa_intr.c",    "xtensa_intr_asm.S",     "xtensa_intr_wrapper.c", "xtensa_overlay_os_hook.c",
            "xtensa_vectors.S", "xtensa_vectors_xea3.S",
        },
        .support = .{ .needs_sdk = .{ .sdk = "Cadence Xtensa Tools", .arch = .xtensa } },
    },
    .{
        .name = "CCRH/U2x",
        .root = .partner,
        .subdir = "CCRH/U2x",
        .sources = &.{ "port.c", "portasm.s" },
        // RH850 family - Renesas CCRH toolchain only.
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rh850" } },
    },
    .{
        .name = "CCS/C2000_C29x_F29H85x",
        .root = .partner,
        .subdir = "CCS/C2000_C29x_F29H85x",
        .sources = &.{ "port.c", "portasm.S" },
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "tic2000" } },
    },
    .{
        .name = "GHS/U2x",
        .root = .partner,
        .subdir = "GHS/U2x",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rh850" } },
    },
    .{
        .name = "Tasking/AURIX_TC3xx",
        .root = .partner,
        .subdir = "Tasking/AURIX_TC3xx",
        .sources = &.{"port.c"},
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "tricore" } },
    },

    // ========================================================
    // Community-Supported-Ports submodule
    // ========================================================
    .{
        .name = "GCC/CORTEX_A9_Zynq7000",
        .root = .community,
        .subdir = "GCC/CORTEX_A9_Zynq7000",
        .sources = &.{ "port.c", "portASM.S", "portZynq7000.c", "port_asm_vectors.S", "smpPortZynq7000.S" },
        .support = .{ .needs_sdk = .{ .sdk = "Xilinx standalone BSP", .arch = .arm } },
    },
    .{
        .name = "GCC/CORTEX_A53_64-bit_UltraScale_MPSoC",
        .root = .community,
        .subdir = "GCC/CORTEX_A53_64-bit_UltraScale_MPSoC",
        .sources = &.{ "port.c", "portASM.S", "portZynqUltrascale.c", "port_asm_vectors.S" },
        .support = .{ .needs_sdk = .{ .sdk = "Xilinx standalone BSP", .arch = .aarch64 } },
    },
    .{
        .name = "GCC/RISC-V_RV32_SMP_QEMU_VIRT",
        .root = .community,
        .subdir = "GCC/RISC-V_RV32_SMP_QEMU_VIRT",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{ .manual = .{ .arch = .riscv32 } },
    },
    .{
        .name = "RISC-V_RV32_MPU",
        .root = .community,
        .subdir = "RISC-V_RV32_MPU",
        .sources = &.{ "port.c", "portASM.S", "mpu_wrappers_v2_asm.c" },
        .support = .{ .manual = .{ .arch = .riscv32 } },
    },
    .{
        .name = "GCC/RISC-V_XUANTIE_C908",
        .root = .community,
        .subdir = "GCC/RISC-V_XUANTIE_C908",
        .sources = &.{ "port.c", "cpu_task_sw.S" },
        .support = .{ .manual = .{ .arch = .riscv64 } },
    },
    .{
        .name = "GCC/RP2350_RISC-V",
        .root = .community,
        .subdir = "GCC/RP2350_RISC-V",
        .sources = &.{ "port.c", "portASM.S" },
        .support = .{ .needs_sdk = .{ .sdk = "Raspberry Pi Pico SDK", .arch = .riscv32 } },
    },
    .{
        .name = "GCC/RP2350_ARM_NTZ",
        .root = .community,
        .subdir = "GCC/RP2350_ARM_NTZ/non_secure",
        .sources = &.{ "port.c", "portasm.c", "mpu_wrappers_v2_asm.c" },
        .support = .{ .needs_sdk = .{ .sdk = "Raspberry Pi Pico SDK", .arch = .thumb } },
    },
    .{
        .name = "GCC/MSP430FR5969",
        .root = .community,
        .subdir = "GCC/MSP430FR5969",
        .sources = &.{"port.c"},
        .support = .{ .manual = .{ .arch = .msp430 } },
    },
    .{
        .name = "GCC/TriCore_38xa",
        .root = .community,
        .subdir = "GCC/TriCore_38xa",
        .sources = &.{ "port.c", "porttrap.c" },
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "tricore" } },
    },
    .{
        .name = "CCRH/RH850_F1KM_S4",
        .root = .community,
        .subdir = "CCRH/RH850_F1KM_S4",
        .sources = &.{ "port.c", "portasm.s" },
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "rh850" } },
    },
    .{
        .name = "CCS/C2000_C28x",
        .root = .community,
        .subdir = "CCS/C2000_C28x",
        .sources = &.{ "port.c", "portasm.asm" },
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "tic2000" } },
    },
    .{
        .name = "Z88DK/Z180",
        .root = .community,
        .subdir = "Z88DK/Z180",
        .sources = &.{"port.c"},
        // Zilog Z180 (Z80-derivative). Zig has no `z80` arch.
        .support = .{ .no_zig_codegen = .{ .zig_arch_field = "z80" } },
    },
};
