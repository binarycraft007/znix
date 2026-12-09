const std = @import("std");

pub fn addLibrary(
    b: *std.Build,
    root: std.Build.LazyPath,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.Optimize,
) *std.Build.Step.Compile {
    const src = root.path(b, "src");
    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    mod.addIncludePath(src);
    mod.addCSourceFiles(.{
        .root = src,
        .files = &.{
            "modbus.c",
            "modbus-data.c",
            "modbus-rtu.c",
            "modbus-tcp.c",
        },
        .flags = &.{ "-DHAVE_CONFIG_H", "-DHAVE_NETINET_IP_H=1", "-D_GNU_SOURCE" },
    });

    return b.addLibrary(.{
        .name = "modbus",
        .linkage = .static,
        .root_module = mod,
    });
}
