const std = @import("std");
const lorawan = @import("lorawan.zig");
const fieldbus = @import("fieldbus.zig");

pub const TelemetryRecord = struct {
    telemetry: lorawan.SensorTelemetry,
    decision: fieldbus.ControlDecision,
};

/// Fixed-capacity rolling ring buffer for offline § 56 GModG telemetry retention.
pub const TelemetryRing = struct {
    items: [64]TelemetryRecord = undefined,
    head: usize = 0,
    count: usize = 0,

    pub fn push(self: *TelemetryRing, rec: TelemetryRecord) void {
        self.items[self.head] = rec;
        self.head = (self.head + 1) % self.items.len;
        if (self.count < self.items.len) {
            self.count += 1;
        }
    }

    pub fn latest(self: *const TelemetryRing) ?TelemetryRecord {
        if (self.count == 0) return null;
        const idx = if (self.head == 0) self.items.len - 1 else self.head - 1;
        return self.items[idx];
    }
};

/// Expose § 56 Abs. 6 vendor-independent REST/JSON metrics payload.
pub fn formatRestJson(rec: TelemetryRecord, buf: []u8) ![]const u8 {
    return std.fmt.bufPrint(
        buf,
        "{{\"temperature_c_x100\":{d},\"humidity_x100\":{d},\"co2_ppm\":{d},\"energy_wh\":{d},\"hvac_setpoint_c_x100\":{d},\"ventilation_boost\":{},\"efficiency_anomaly\":{}}}",
        .{
            rec.telemetry.temperature_c_x100,
            rec.telemetry.humidity_x100,
            rec.telemetry.co2_ppm,
            rec.telemetry.energy_wh,
            rec.decision.hvac_setpoint_c_x100,
            rec.decision.ventilation_boost,
            rec.decision.efficiency_anomaly,
        },
    );
}

/// Expose vendor-independent Modbus TCP holding register map (40001..40008).
pub fn formatModbusHoldingRegs(rec: TelemetryRecord) [8]u16 {
    return .{
        @bitCast(rec.telemetry.temperature_c_x100),
        rec.telemetry.humidity_x100,
        rec.telemetry.co2_ppm,
        @intCast(rec.telemetry.energy_wh & 0xffff),
        @intCast((rec.telemetry.energy_wh >> 16) & 0xffff),
        @bitCast(rec.decision.hvac_setpoint_c_x100),
        if (rec.decision.ventilation_boost) 1 else 0,
        if (rec.decision.efficiency_anomaly) 1 else 0,
    };
}

/// Handle BACnet/IP BVLC Unicast/Broadcast Who-Is (0x81 0x0b / 0x81 0x0a) -> I-Am skeleton.
pub fn handleBacnetWhoIs(rx: []const u8, tx_buf: []u8, device_instance: u32) ?[]const u8 {
    if (rx.len < 6 or rx[0] != 0x81) return null;
    if (rx[1] != 0x0a and rx[1] != 0x0b) return null;
    if (tx_buf.len < 16) return null;

    // BVLC Original-Broadcast-NPDU + NPDU + APDU Unconfirmed I-Am
    tx_buf[0] = 0x81;
    tx_buf[1] = 0x0b;
    std.mem.writeInt(u16, tx_buf[2..4], 16, .big);
    tx_buf[4] = 0x01; // NPDU version 1
    tx_buf[5] = 0x00; // NPDU control
    tx_buf[6] = 0x10; // Unconfirmed-Request-PDU
    tx_buf[7] = 0x00; // Service: I-Am
    tx_buf[8] = 0xc4; // Object Identifier tag (4 bytes)
    std.mem.writeInt(u32, tx_buf[9..13], (8 << 22) | (device_instance & 0x3fffff), .big);
    tx_buf[13] = 0x22; // Max APDU length (unsigned, 2 bytes)
    std.mem.writeInt(u16, tx_buf[14..16], 1476, .big);
    return tx_buf[0..16];
}

test "TelemetryRing wraps around and returns latest" {
    var ring = TelemetryRing{};
    var i: u16 = 0;
    while (i < 70) : (i += 1) {
        ring.push(.{
            .telemetry = .{
                .dev_eui = @splat(0),
                .temperature_c_x100 = 2000 + @as(i16, @intCast(i)),
                .humidity_x100 = 5000,
                .co2_ppm = 600,
                .energy_wh = i,
                .lighting_zone_on = false,
                .rssi_dbm = -70,
            },
            .decision = .{
                .hvac_setpoint_c_x100 = 2100,
                .ventilation_boost = false,
                .lighting_dim_pct = 0,
                .efficiency_anomaly = false,
            },
        });
    }
    try std.testing.expectEqual(@as(usize, 64), ring.count);
    try std.testing.expectEqual(@as(i16, 2069), ring.latest().?.telemetry.temperature_c_x100);
}

test "formatRestJson and formatModbusHoldingRegs produce valid outputs" {
    const rec = TelemetryRecord{
        .telemetry = .{
            .dev_eui = @splat(0),
            .temperature_c_x100 = 2150,
            .humidity_x100 = 4800,
            .co2_ppm = 850,
            .energy_wh = 0x00010002,
            .lighting_zone_on = true,
            .rssi_dbm = -68,
        },
        .decision = .{
            .hvac_setpoint_c_x100 = 2100,
            .ventilation_boost = false,
            .lighting_dim_pct = 80,
            .efficiency_anomaly = false,
        },
    };
    var buf: [256]u8 = undefined;
    const json = try formatRestJson(rec, &buf);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"co2_ppm\":850") != null);

    const regs = formatModbusHoldingRegs(rec);
    try std.testing.expectEqual(@as(u16, 2150), regs[0]);
    try std.testing.expectEqual(@as(u16, 0x0002), regs[3]);
    try std.testing.expectEqual(@as(u16, 0x0001), regs[4]);
}

test "handleBacnetWhoIs responds with I-Am frame" {
    const who_is = [_]u8{ 0x81, 0x0b, 0x00, 0x0c, 0x01, 0x20, 0xff, 0xff, 0x00, 0xff, 0x10, 0x08 };
    var tx: [32]u8 = undefined;
    const resp = handleBacnetWhoIs(&who_is, &tx, 56001);
    try std.testing.expect(resp != null);
    try std.testing.expectEqual(@as(u8, 0x81), resp.?[0]);
    try std.testing.expectEqual(@as(u8, 0x00), resp.?[7]);
}
