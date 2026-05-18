//! Drift tests for `ports.all_ports`. Run by `validate-package`;
//! not reached by consumer builds.
//!
//! - A `ports.Support.no_zig_codegen` port whose
//!   `ports.ZigCodegenCheck.zig_arch_field` is now a real
//!   `std.Target.Cpu.Arch` value - upgrade the entry to
//!   `ports.Support.auto` or `ports.Support.manual`.
//! - Two `ports.Support.auto` entries claiming the same
//!   `(arch, cpu_model, variant)` tuple (lookup would be
//!   order-dependent).
//! - An `auto` / `manual` entry that names a CPU model
//!   `std.Target.<arch>.cpu` doesn't actually have.

const std = @import("std");
const ports = @import("ports.zig");

test "no .no_zig_codegen port is silently buildable on this Zig" {
    comptime {
        @setEvalBranchQuota(20000);
        for (ports.all_ports) |p| switch (p.support) {
            .no_zig_codegen => |c| {
                if (@hasField(std.Target.Cpu.Arch, c.zig_arch_field)) {
                    @compileError("freertos_kernel: port '" ++ p.name ++
                        "' is marked .no_zig_codegen with zig_arch_field='" ++
                        c.zig_arch_field ++ "', but std.Target.Cpu.Arch now " ++
                        "has that field. Upgrade the entry in src/ports.zig " ++
                        "to .auto / .manual (matching whichever Zig CPU model " ++
                        "covers the chip).");
                }
            },
            else => {},
        };
    }
}

test "no two .auto entries collide on (arch, cpu_model, variant)" {
    comptime {
        @setEvalBranchQuota(200000);
        for (ports.all_ports, 0..) |p, pi| {
            const ap = switch (p.support) {
                .auto => |x| x,
                else => continue,
            };
            for (ports.all_ports[pi + 1 ..]) |q| {
                const aq = switch (q.support) {
                    .auto => |x| x,
                    else => continue,
                };
                if (ap.arch != aq.arch) continue;
                for (ap.cpu_models) |m_p| for (aq.cpu_models) |m_q| {
                    if (!std.mem.eql(u8, m_p, m_q)) continue;
                    if (!variantsCompatible(ap.variants, aq.variants)) continue;
                    @compileError("freertos_kernel: ports '" ++ p.name ++
                        "' and '" ++ q.name ++ "' both auto-match cpu_model='" ++
                        m_p ++ "' with the same variant predicates. " ++
                        "The first wins by table order, which is fragile - " ++
                        "split with a variant predicate or pick one canonical " ++
                        "port for this CPU.");
                };
            }
        }
    }
}

test "every .auto / .manual port names a real Zig arch + CPU model" {
    comptime {
        @setEvalBranchQuota(20000);
        for (ports.all_ports) |p| switch (p.support) {
            .auto => |a| {
                if (!@hasField(std.Target.Cpu.Arch, archFieldName(a.arch))) {
                    @compileError("port '" ++ p.name ++ "' references " ++
                        "std.Target.Cpu.Arch." ++ archFieldName(a.arch) ++
                        " which no longer exists.");
                }
                for (a.cpu_models) |m| {
                    if (!cpuModelExists(a.arch, m)) {
                        @compileError("port '" ++ p.name ++ "' lists cpu_model='" ++
                            m ++ "' which std.Target." ++ archFieldName(a.arch) ++
                            ".cpu doesn't have. Update src/ports.zig.");
                    }
                }
            },
            .manual => |m| {
                if (!@hasField(std.Target.Cpu.Arch, archFieldName(m.arch))) {
                    @compileError("port '" ++ p.name ++ "' references " ++
                        "std.Target.Cpu.Arch." ++ archFieldName(m.arch) ++
                        " which no longer exists.");
                }
                if (m.cpu_model) |name| {
                    if (!cpuModelExists(m.arch, name)) {
                        @compileError("port '" ++ p.name ++ "' lists cpu_model='" ++
                            name ++ "' which std.Target." ++ archFieldName(m.arch) ++
                            ".cpu doesn't have.");
                    }
                }
            },
            else => {},
        };
    }
}

/// Two `ports.VariantPredicate` lists are compatible iff a flag
/// present in both has the same `required` value. A flag in only
/// one list narrows that entry and is fine.
fn variantsCompatible(
    comptime a: []const ports.VariantPredicate,
    comptime b: []const ports.VariantPredicate,
) bool {
    for (a) |va| for (b) |vb| {
        if (va.flag == vb.flag and va.required != vb.required) return false;
    };
    return true;
}

/// `std.Target.Cpu.Arch` tag → `std.Target.<arch>` namespace field.
/// Current Zig reuses the tag name (arm, thumb, aarch64, ...).
fn archFieldName(arch: std.Target.Cpu.Arch) []const u8 {
    return @tagName(arch);
}

/// True when `std.Target.<arch>.cpu` declares `name`. Archs we
/// don't handle here default to "ok" (lookup never fails).
fn cpuModelExists(arch: std.Target.Cpu.Arch, comptime name: []const u8) bool {
    return switch (arch) {
        .arm, .armeb, .thumb, .thumbeb => @hasDecl(std.Target.arm.cpu, name),
        .aarch64, .aarch64_be => @hasDecl(std.Target.aarch64.cpu, name),
        .riscv32, .riscv64 => @hasDecl(std.Target.riscv.cpu, name),
        .x86, .x86_64 => @hasDecl(std.Target.x86.cpu, name),
        .avr => @hasDecl(std.Target.avr.cpu, name),
        .msp430 => @hasDecl(std.Target.msp430.cpu, name),
        .powerpc, .powerpcle, .powerpc64, .powerpc64le => @hasDecl(std.Target.powerpc.cpu, name),
        .xtensa => @hasDecl(std.Target.xtensa.cpu, name),
        else => true, // unchecked archs default to "ok"
    };
}
