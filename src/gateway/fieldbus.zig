const std = @import("std");
const c = @import("c");
const lorawan = @import("lorawan.zig");

/// § 56 GModG target benchmarks (Anforderungswerte)
pub const TargetBenchmarks = struct {
    target_temp_c_x100: i16 = 2100, // 21.00 °C
    max_co2_ppm: u16 = 1000,
    max_energy_delta_wh: u32 = 500,
    hysteresis_c_x100: i16 = 50, // 0.50 °C
};

/// § 56 GModG plant-room control output (Anpassen)
pub const ControlDecision = struct {
    hvac_setpoint_c_x100: i16,
    ventilation_boost: bool,
    lighting_dim_pct: u8,
    efficiency_anomaly: bool,
};

pub fn evaluateAnpassen(
    telemetry: lorawan.SensorTelemetry,
    bench: TargetBenchmarks,
) ControlDecision {
    var setpoint = bench.target_temp_c_x100;
    if (telemetry.temperature_c_x100 > bench.target_temp_c_x100 + bench.hysteresis_c_x100) {
        // Reduce heating setpoint when room is already above target
        setpoint = bench.target_temp_c_x100 - 100;
    } else if (telemetry.temperature_c_x100 < bench.target_temp_c_x100 - bench.hysteresis_c_x100) {
        setpoint = bench.target_temp_c_x100 + 100;
    }

    const vent_boost = telemetry.co2_ppm > bench.max_co2_ppm;
    const anomaly = vent_boost or (telemetry.temperature_c_x100 > bench.target_temp_c_x100 + 400);

    return .{
        .hvac_setpoint_c_x100 = setpoint,
        .ventilation_boost = vent_boost,
        .lighting_dim_pct = if (telemetry.lighting_zone_on) 80 else 0,
        .efficiency_anomaly = anomaly,
    };
}

pub const ModbusClient = struct {
    ctx: ?*c.modbus_t = null,

    pub fn initRtu(device: [*:0]const u8, baud: c_int) !ModbusClient {
        const ctx = c.modbus_new_rtu(device, baud, 'N', 8, 1) orelse return error.ModbusAllocFailed;
        return .{ .ctx = ctx };
    }

    pub fn deinit(self: *ModbusClient) void {
        if (self.ctx) |ctx| {
            c.modbus_close(ctx);
            c.modbus_free(ctx);
            self.ctx = null;
        }
    }

    pub fn writeSetpoint(self: *ModbusClient, reg_addr: c_int, setpoint_x100: i16) !void {
        const ctx = self.ctx orelse return error.NotConnected;
        const val: u16 = @bitCast(setpoint_x100);
        if (c.modbus_write_register(ctx, reg_addr, val) != 1) {
            return error.ModbusWriteFailed;
        }
    }
};

test "evaluateAnpassen detects CO2 anomaly and triggers ventilation boost" {
    const t = lorawan.SensorTelemetry{
        .dev_eui = @splat(0),
        .temperature_c_x100 = 2120,
        .humidity_x100 = 4500,
        .co2_ppm = 1400,
        .energy_wh = 5000,
        .lighting_zone_on = true,
        .rssi_dbm = -70,
    };
    const dec = evaluateAnpassen(t, .{});
    try std.testing.expect(dec.ventilation_boost);
    try std.testing.expect(dec.efficiency_anomaly);
    try std.testing.expectEqual(@as(u8, 80), dec.lighting_dim_pct);
}

test "evaluateAnpassen lowers setpoint when room exceeds target + hysteresis" {
    const t = lorawan.SensorTelemetry{
        .dev_eui = @splat(0),
        .temperature_c_x100 = 2300,
        .humidity_x100 = 4500,
        .co2_ppm = 600,
        .energy_wh = 5000,
        .lighting_zone_on = false,
        .rssi_dbm = -70,
    };
    const dec = evaluateAnpassen(t, .{});
    try std.testing.expectEqual(@as(i16, 2000), dec.hvac_setpoint_c_x100);
    try std.testing.expect(!dec.ventilation_boost);
    try std.testing.expect(!dec.efficiency_anomaly);
}
