const std = @import("std");

pub fn addLibrary(
    b: *std.Build,
    root: std.Build.LazyPath,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.Optimize,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    mod.addIncludePath(root.path(b, "libloragw/inc"));
    mod.addIncludePath(root.path(b, "libtools/inc"));
    mod.addCSourceFiles(.{
        .root = root.path(b, "libloragw/src"),
        .files = &.{
            "loragw_ad5338r.c",
            "loragw_aux.c",
            "loragw_cal.c",
            "loragw_com.c",
            "loragw_debug.c",
            "loragw_gps.c",
            "loragw_hal.c",
            "loragw_i2c.c",
            "loragw_lbt.c",
            "loragw_mcu.c",
            "loragw_reg.c",
            "loragw_spi.c",
            "loragw_stts751.c",
            "loragw_sx1250.c",
            "loragw_sx125x.c",
            "loragw_sx1261.c",
            "loragw_sx1302.c",
            "loragw_sx1302_rx.c",
            "loragw_sx1302_timestamp.c",
            "loragw_usb.c",
            "sx1250_com.c",
            "sx1250_spi.c",
            "sx1250_usb.c",
            "sx125x_com.c",
            "sx125x_spi.c",
            "sx1261_com.c",
            "sx1261_spi.c",
            "sx1261_usb.c",
        },
        .flags = &.{ "-D_GNU_SOURCE", "-Wno-unused-parameter" },
    });
    mod.addCSourceFiles(.{
        .root = root.path(b, "libtools/src"),
        .files = &.{
            "base64.c",
            "parson.c",
            "tinymt32.c",
        },
        .flags = &.{ "-D_GNU_SOURCE", "-Wno-unused-parameter" },
    });

    return b.addLibrary(.{
        .name = "loragw",
        .linkage = .static,
        .root_module = mod,
    });
}
