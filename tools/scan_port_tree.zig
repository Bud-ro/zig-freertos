//! Tree-completeness scanner for `validate-package`.
//!
//! Walks the GCC subtrees of the upstream FreeRTOS-Kernel + partner
//! / community submodules. Every directory holding a `port.c` (or
//! `.cpp` / `portasm.s|S` / `portasm.asm`) must be in
//! `ports.all_ports`, and every catalog entry's `subdir` + sources
//! must exist on disk.
//!
//! Non-GCC trees (IAR, ARMClang, Renesas, MPLAB, ...) are listed
//! informationally - they're vendor-toolchain-only, not in the
//! catalog's scope.
//!
//! Usage: `scan_port_tree <kernel_root> <partner_root> <community_root>`.
//! Exits 0 in sync, 1 with a problem list otherwise.

const std = @import("std");
const ports = @import("ports");

pub fn main(init: std.process.Init) !void {
    const alloc = init.gpa;
    const io = init.io;

    var arg_it = std.process.Args.Iterator.init(init.minimal.args);
    defer arg_it.deinit();
    _ = arg_it.next() orelse return error.MissingProgramName;
    const kernel_root = arg_it.next() orelse return error.MissingKernelRoot;
    const partner_root = arg_it.next() orelse return error.MissingPartnerRoot;
    const community_root = arg_it.next() orelse return error.MissingCommunityRoot;

    var problems: usize = 0;

    // GCC paths are what the package can cross-compile, so the
    // catalog must cover them. Non-GCC trees get listed below
    // informationally - users with vendor toolchains pull from
    // upstream directly.
    problems += try scanRoot(alloc, io, .kernel, kernel_root, "portable/GCC");
    problems += try scanRoot(alloc, io, .kernel, kernel_root, "portable/ThirdParty/GCC");
    problems += try scanRoot(alloc, io, .partner, partner_root, "GCC");
    problems += try scanRoot(alloc, io, .community, community_root, "GCC");

    listNonGccToolchains(alloc, io, kernel_root, partner_root, community_root) catch {};

    // Verify each catalog entry's subdir actually exists.
    const cwd = std.Io.Dir.cwd();
    for (ports.all_ports) |p| {
        if (p.sources.len == 0) continue; // empty / blocked
        const root_path = switch (p.root) {
            .kernel => kernel_root,
            .partner => partner_root,
            .community => community_root,
        };
        const dir_path = try std.fs.path.join(alloc, &.{ root_path, p.subdir });
        defer alloc.free(dir_path);
        cwd.access(io, dir_path, .{}) catch {
            std.debug.print(
                "missing port directory: '{s}' (catalog entry '{s}' under {s})\n",
                .{ p.subdir, p.name, @tagName(p.root) },
            );
            problems += 1;
            continue;
        };
        for (p.sources) |src| {
            const file_path = try std.fs.path.join(alloc, &.{ root_path, p.subdir, src });
            defer alloc.free(file_path);
            cwd.access(io, file_path, .{}) catch {
                std.debug.print(
                    "missing source: '{s}/{s}' (catalog entry '{s}')\n",
                    .{ p.subdir, src, p.name },
                );
                problems += 1;
            };
        }
    }

    if (problems != 0) {
        std.debug.print("\nscan_port_tree: {d} problem(s) - update src/ports.zig\n", .{problems});
        std.process.exit(1);
    }
}

const port_filenames: []const []const u8 = &.{
    "port.c",    "port.cpp",    "portasm.s", "portasm.S",
    "portASM.S", "portasm.asm",
};

fn scanRoot(
    alloc: std.mem.Allocator,
    io: std.Io,
    root: ports.PortRoot,
    root_path: []const u8,
    prefix: []const u8,
) !usize {
    var problems: usize = 0;
    const start_path = if (prefix.len == 0)
        try alloc.dupe(u8, root_path)
    else
        try std.fs.path.join(alloc, &.{ root_path, prefix });
    defer alloc.free(start_path);

    var dir = std.Io.Dir.cwd().openDir(io, start_path, .{ .iterate = true }) catch |err| {
        std.debug.print("can't open {s}: {s}\n", .{ start_path, @errorName(err) });
        return 1;
    };
    defer dir.close(io);

    var walker = try dir.walk(alloc);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (!isPortFilename(entry.basename)) continue;
        const dir_rel = std.fs.path.dirname(entry.path) orelse continue;
        const port_subdir = if (prefix.len == 0)
            try alloc.dupe(u8, dir_rel)
        else
            try std.fs.path.join(alloc, &.{ prefix, dir_rel });
        defer alloc.free(port_subdir);

        if (findPort(root, port_subdir) == null) {
            std.debug.print(
                "uncatalogued port: '{s}' under {s} (contains {s})\n",
                .{ port_subdir, @tagName(root), entry.basename },
            );
            problems += 1;
        }
    }
    return problems;
}

fn isPortFilename(name: []const u8) bool {
    for (port_filenames) |p| if (std.mem.eql(u8, name, p)) return true;
    return false;
}

/// Print the non-GCC toolchain directories the upstream + submodule
/// repos ship. Informational only - the package doesn't compile
/// those ports.
fn listNonGccToolchains(
    alloc: std.mem.Allocator,
    io: std.Io,
    kernel_root: []const u8,
    partner_root: []const u8,
    community_root: []const u8,
) !void {
    try listOne(alloc, io, "kernel/portable", try std.fs.path.join(alloc, &.{ kernel_root, "portable" }));
    try listOne(alloc, io, "partner-supported-ports", try alloc.dupe(u8, partner_root));
    try listOne(alloc, io, "community-supported-ports", try alloc.dupe(u8, community_root));
}

fn listOne(alloc: std.mem.Allocator, io: std.Io, label: []const u8, path_owned: []const u8) !void {
    defer alloc.free(path_owned);
    const cwd = std.Io.Dir.cwd();
    var dir = cwd.openDir(io, path_owned, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    std.debug.print("  non-GCC toolchains under {s}: ", .{label});
    var first = true;
    while (try it.next(io)) |e| {
        if (e.kind != .directory) continue;
        if (std.mem.eql(u8, e.name, "GCC")) continue;
        if (std.mem.eql(u8, e.name, "ThirdParty")) continue;
        if (std.mem.eql(u8, e.name, "MemMang")) continue;
        if (std.mem.eql(u8, e.name, "Common")) continue;
        if (std.mem.startsWith(u8, e.name, ".")) continue;
        if (!first) std.debug.print(", ", .{});
        std.debug.print("{s}", .{e.name});
        first = false;
    }
    if (first) std.debug.print("(none)", .{});
    std.debug.print("\n", .{});
}

fn findPort(root: ports.PortRoot, subdir: []const u8) ?ports.Port {
    for (ports.all_ports) |p| {
        if (p.root != root) continue;
        if (std.mem.eql(u8, p.subdir, subdir)) return p;
        // Nested ARMv8-M / r0p1 dirs (e.g. ARM_CM33/non_secure) get
        // walked at the leaf; treat a catalog entry on the parent as
        // covering its children too.
        if (std.mem.startsWith(u8, subdir, p.subdir) and
            subdir.len > p.subdir.len and
            subdir[p.subdir.len] == '/')
        {
            return p;
        }
    }
    return null;
}
