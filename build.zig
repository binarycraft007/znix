const std = @import("std");
const zlib_build = @import("build/zlib.zig");
const libmodbus_build = @import("build/libmodbus.zig");
const sx1302_build = @import("build/sx1302_hal.zig");
const dinit_build = @import("build/dinit.zig");

fn resolveOptimize(b: *std.Build) std.builtin.Optimize {
    const opt_str = b.option(
        []const u8,
        "optimize",
        "Prioritize performance, safety, or binary size (ReleaseSmall, ReleaseFast, ReleaseSafe, Debug, small, fast, safe, debug)",
    ) orelse return .small;

    if (std.mem.eql(u8, opt_str, "ReleaseSmall") or std.mem.eql(u8, opt_str, "small")) return .small;
    if (std.mem.eql(u8, opt_str, "ReleaseFast") or std.mem.eql(u8, opt_str, "fast")) return .fast;
    if (std.mem.eql(u8, opt_str, "ReleaseSafe") or std.mem.eql(u8, opt_str, "safe")) return .safe;
    if (std.mem.eql(u8, opt_str, "Debug") or std.mem.eql(u8, opt_str, "debug")) return .debug;
    @panic("invalid -Doptimize value");
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = .{
            .cpu_arch = .aarch64,
            .os_tag = .linux,
            .abi = .musl,
        },
    });
    const optimize = resolveOptimize(b);

    const boot_setup_exe = b.addExecutable(.{
        .name = "boot-setup",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/boot_setup.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const install_boot_setup = b.addInstallArtifact(boot_setup_exe, .{
        .dest_dir = .{ .override = .{ .custom = "sbin" } },
    });
    b.getInstallStep().dependOn(&install_boot_setup.step);

    const zlib_root = b.path("deps/zlib");
    const libmodbus_root = b.path("deps/libmodbus");
    const sx1302_root = b.path("deps/sx1302_hal");
    const dinit_root = b.path("deps/dinit");

    const zlib_lib = zlib_build.addLibrary(b, zlib_root, target, optimize);
    const libmodbus_lib = libmodbus_build.addLibrary(b, libmodbus_root, target, optimize);
    const sx1302_lib = sx1302_build.addLibrary(b, sx1302_root, target, optimize);

    const tc_dep = b.dependency("translate_c", .{});
    const c_deps: @import("translate_c").Translator = .init(tc_dep, .{
        .name = "c_deps",
        .c_source_file = b.path("src/gateway/c_deps.h"),
        .target = target,
        .optimize = optimize,
    });
    c_deps.addIncludePath(zlib_root);
    c_deps.addIncludePath(libmodbus_root.path(b, "src"));
    c_deps.addIncludePath(sx1302_root.path(b, "libloragw/inc"));
    c_deps.linkLibrary(zlib_lib);
    c_deps.linkLibrary(libmodbus_lib);
    c_deps.linkLibrary(sx1302_lib);

    const gateway_mod = b.createModule(.{
        .root_source_file = b.path("src/gateway/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    gateway_mod.addImport("c", c_deps.mod);

    const gateway_exe = b.addExecutable(.{
        .name = "gateway",
        .root_module = gateway_mod,
    });
    b.installArtifact(gateway_exe);

    dinit_build.installAll(b, dinit_root, b.path("build/dinit/mconfig.h.in"), target, optimize);

    // Host unit tests (`zig build test`)
    const host_target = b.graph.host;
    const host_zlib = zlib_build.addLibrary(b, zlib_root, host_target, optimize);
    const host_modbus = libmodbus_build.addLibrary(b, libmodbus_root, host_target, optimize);
    const host_sx1302 = sx1302_build.addLibrary(b, sx1302_root, host_target, optimize);

    const host_c_deps: @import("translate_c").Translator = .init(tc_dep, .{
        .name = "c_deps_host",
        .c_source_file = b.path("src/gateway/c_deps.h"),
        .target = host_target,
        .optimize = optimize,
    });
    host_c_deps.addIncludePath(zlib_root);
    host_c_deps.addIncludePath(libmodbus_root.path(b, "src"));
    host_c_deps.addIncludePath(sx1302_root.path(b, "libloragw/inc"));
    host_c_deps.linkLibrary(host_zlib);
    host_c_deps.linkLibrary(host_modbus);
    host_c_deps.linkLibrary(host_sx1302);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/gateway/main.zig"),
        .target = host_target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_mod.addImport("c", host_c_deps.mod);

    const unit_tests = b.addTest(.{
        .root_module = test_mod,
    });
    const run_unit_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run gateway unit tests");
    test_step.dependOn(&run_unit_tests.step);
}
