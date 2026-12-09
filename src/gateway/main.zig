const std = @import("std");
const c = @import("c");
pub const lorawan = @import("lorawan.zig");
pub const fieldbus = @import("fieldbus.zig");
pub const bacnet = @import("bacnet.zig");
pub const ota = @import("ota.zig");

pub fn main() !void {
    const zver = std.mem.span(c.zlibVersion());
    const lgw_ver = std.mem.span(c.lgw_version_info());
    std.debug.print("znix-gateway §56 GModG starting: zlib={s} modbus={s} sx1302={s}\n", .{
        zver,
        c.LIBMODBUS_VERSION_STRING,
        lgw_ver,
    });

    var conc = lorawan.Concentrator.init(.mock);
    try conc.start();
    defer conc.stop();

    var ring = bacnet.TelemetryRing{};
    while (true) {
        if (try conc.pollTelemetry()) |telemetry| {
            const decision = fieldbus.evaluateAnpassen(telemetry, .{});
            const rec = bacnet.TelemetryRecord{
                .telemetry = telemetry,
                .decision = decision,
            };
            ring.push(rec);

            var json_buf: [512]u8 = undefined;
            const json = try bacnet.formatRestJson(rec, &json_buf);
            std.debug.print("telemetry: {s}\n", .{json});
        }
        const ts = std.os.linux.timespec{ .sec = 5, .nsec = 0 };
        _ = std.os.linux.nanosleep(&ts, null);
    }
}

test {
    _ = lorawan;
    _ = fieldbus;
    _ = bacnet;
    _ = ota;
}
