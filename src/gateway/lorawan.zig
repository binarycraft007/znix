const std = @import("std");
const c = @import("c");

pub const SensorTelemetry = struct {
    dev_eui: [8]u8,
    temperature_c_x100: i16,
    humidity_x100: u16,
    co2_ppm: u16,
    energy_wh: u32,
    lighting_zone_on: bool,
    rssi_dbm: i16,
};

pub const DecodeError = error{
    PayloadTooShort,
};

/// Decode a compact 11-byte LoRaWAN § 56 GModG building sensor payload:
/// [0..2]: temperature_c_x100 (i16 LE)
/// [2..4]: humidity_x100 (u16 LE)
/// [4..6]: co2_ppm (u16 LE)
/// [6..10]: energy_wh (u32 LE)
/// [10]: flags (bit 0 = lighting_zone_on)
pub fn decodePayload(payload: []const u8, dev_eui: [8]u8, rssi_dbm: i16) DecodeError!SensorTelemetry {
    if (payload.len < 11) return error.PayloadTooShort;
    return .{
        .dev_eui = dev_eui,
        .temperature_c_x100 = std.mem.readInt(i16, payload[0..2], .little),
        .humidity_x100 = std.mem.readInt(u16, payload[2..4], .little),
        .co2_ppm = std.mem.readInt(u16, payload[4..6], .little),
        .energy_wh = std.mem.readInt(u32, payload[6..10], .little),
        .lighting_zone_on = (payload[10] & 0x01) != 0,
        .rssi_dbm = rssi_dbm,
    };
}

pub const Mode = enum {
    hardware,
    mock,
};

pub const Concentrator = struct {
    mode: Mode,
    started: bool = false,
    mock_tick: u32 = 0,

    pub fn init(mode: Mode) Concentrator {
        return .{ .mode = mode };
    }

    pub fn start(self: *Concentrator) !void {
        if (self.mode == .mock) {
            self.started = true;
            return;
        }
        var board_conf = std.mem.zeroes(c.struct_lgw_conf_board_s);
        board_conf.lorawan_public = true;
        board_conf.clksrc = 0;
        board_conf.com_type = c.LGW_COM_SPI;
        if (c.lgw_board_setconf(&board_conf) != c.LGW_HAL_SUCCESS) {
            return error.HalConfigFailed;
        }
        if (c.lgw_start() != c.LGW_HAL_SUCCESS) {
            return error.HalStartFailed;
        }
        self.started = true;
    }

    pub fn stop(self: *Concentrator) void {
        if (!self.started) return;
        if (self.mode == .hardware) {
            _ = c.lgw_stop();
        }
        self.started = false;
    }

    pub fn pollTelemetry(self: *Concentrator) !?SensorTelemetry {
        if (!self.started) return error.NotStarted;
        if (self.mode == .mock) {
            self.mock_tick +%= 1;
            var raw: [11]u8 = undefined;
            const temp: i16 = 2150 + @as(i16, @intCast(self.mock_tick % 50));
            const hum: u16 = 4800;
            const co2: u16 = if (self.mock_tick % 4 == 0) 1350 else 650;
            const energy: u32 = 12000 + self.mock_tick * 15;
            std.mem.writeInt(i16, raw[0..2], temp, .little);
            std.mem.writeInt(u16, raw[2..4], hum, .little);
            std.mem.writeInt(u16, raw[4..6], co2, .little);
            std.mem.writeInt(u32, raw[6..10], energy, .little);
            raw[10] = 0x01;
            const eui = [8]u8{ 0x70, 0xB3, 0xD5, 0x7E, 0xD0, 0x00, 0x00, 0x01 };
            return try decodePayload(&raw, eui, -72);
        }

        var pkt: c.struct_lgw_pkt_rx_s = undefined;
        const nb = c.lgw_receive(1, &pkt);
        if (nb <= 0) return null;
        if (pkt.size < 11) return null;
        const eui = [8]u8{ 0, 0, 0, 0, 0, 0, 0, 1 };
        return try decodePayload(pkt.payload[0..pkt.size], eui, @intFromFloat(pkt.rssic));
    }
};

test "decodePayload decodes valid 11-byte sensor frame" {
    var raw: [11]u8 = undefined;
    std.mem.writeInt(i16, raw[0..2], 2245, .little);
    std.mem.writeInt(u16, raw[2..4], 5120, .little);
    std.mem.writeInt(u16, raw[4..6], 780, .little);
    std.mem.writeInt(u32, raw[6..10], 98765, .little);
    raw[10] = 0x01;

    const eui = [8]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const t = try decodePayload(&raw, eui, -65);
    try std.testing.expectEqual(@as(i16, 2245), t.temperature_c_x100);
    try std.testing.expectEqual(@as(u16, 5120), t.humidity_x100);
    try std.testing.expectEqual(@as(u16, 780), t.co2_ppm);
    try std.testing.expectEqual(@as(u32, 98765), t.energy_wh);
    try std.testing.expect(t.lighting_zone_on);
}

test "decodePayload rejects truncated frame" {
    const short = [_]u8{ 1, 2, 3, 4 };
    const eui: [8]u8 = @splat(0);
    try std.testing.expectError(error.PayloadTooShort, decodePayload(&short, eui, -80));
}

test "mock concentrator produces telemetry" {
    var conc = Concentrator.init(.mock);
    try conc.start();
    defer conc.stop();

    const maybe_t = try conc.pollTelemetry();
    try std.testing.expect(maybe_t != null);
    try std.testing.expectEqual(@as(i16, -72), maybe_t.?.rssi_dbm);
}
