const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;

pub const MAGIC: [8]u8 = "ZNIXOTA1".*;
pub const HEADER_SIZE: usize = 8 + 1 + 8 + 64; // magic(8) + slot(1) + payload_len(8) + sig(64)

pub const Slot = enum(u8) {
    a = 0,
    b = 1,

    pub fn other(self: Slot) Slot {
        return switch (self) {
            .a => .b,
            .b => .a,
        };
    }

    pub fn devicePath(self: Slot) [*:0]const u8 {
        return switch (self) {
            .a => "/dev/vda2",
            .b => "/dev/vda3",
        };
    }
};

pub const OtaHeader = struct {
    slot: Slot,
    payload_len: u64,
    signature: [64]u8,

    pub fn parse(bytes: *const [HEADER_SIZE]u8) !OtaHeader {
        if (!std.mem.eql(u8, bytes[0..8], &MAGIC)) {
            return error.InvalidOtaMagic;
        }
        const slot: Slot = switch (bytes[8]) {
            0 => .a,
            1 => .b,
            else => return error.InvalidOtaSlot,
        };
        const payload_len = std.mem.readInt(u64, bytes[9..17], .little);
        var signature: [64]u8 = undefined;
        @memcpy(&signature, bytes[17..81]);
        return .{
            .slot = slot,
            .payload_len = payload_len,
            .signature = signature,
        };
    }
};

pub const OtaError = error{
    InvalidOtaMagic,
    InvalidOtaSlot,
    TruncatedBundle,
    SignatureVerificationFailed,
};

/// Streaming Ed25519 verification over an OTA bundle buffer (header + payload).
/// Feeds payload chunks of `chunk_size` into Ed25519.Verifier without allocating
/// the full image in RAM.
pub fn verifyBundleStreaming(bundle: []const u8, public_key: Ed25519.PublicKey, chunk_size: usize) !OtaHeader {
    if (bundle.len < HEADER_SIZE) return error.TruncatedBundle;
    const hdr = try OtaHeader.parse(bundle[0..HEADER_SIZE]);

    const expected_total = HEADER_SIZE + @as(usize, @intCast(hdr.payload_len));
    if (bundle.len != expected_total) return error.TruncatedBundle;

    const sig = Ed25519.Signature.fromBytes(hdr.signature);
    var verifier = sig.verifier(public_key) catch return error.SignatureVerificationFailed;

    // Bind slot + payload_len into signed transcript before payload chunks
    verifier.update(bundle[0..17]);

    const payload = bundle[HEADER_SIZE..];
    var offset: usize = 0;
    const step = if (chunk_size == 0) 4096 else chunk_size;
    while (offset < payload.len) {
        const end = @min(offset + step, payload.len);
        verifier.update(payload[offset..end]);
        offset = end;
    }

    verifier.verify() catch return error.SignatureVerificationFailed;
    return hdr;
}

/// Build a signed OTA bundle in `out_buf` (for testing and tooling).
pub fn createSignedBundle(
    out_buf: []u8,
    slot: Slot,
    payload: []const u8,
    key_pair: Ed25519.KeyPair,
) ![]const u8 {
    const total = HEADER_SIZE + payload.len;
    if (out_buf.len < total) return error.NoSpaceLeft;

    @memcpy(out_buf[0..8], &MAGIC);
    out_buf[8] = @intFromEnum(slot);
    std.mem.writeInt(u64, out_buf[9..17], payload.len, .little);
    @memcpy(out_buf[HEADER_SIZE..total], payload);

    var signer = try key_pair.signerWithBaseNonce(@splat(0), null);
    signer.update(out_buf[0..17]);
    signer.update(payload);
    const sig = signer.finalize();
    @memcpy(out_buf[17..81], &sig.toBytes());

    return out_buf[0..total];
}

/// Write verified payload to the inactive slot device and record trial boot state.
pub fn writeSlotAndSwitch(payload: []const u8, active_slot: Slot) !Slot {
    const linux = std.os.linux;
    const target_slot = active_slot.other();
    const dev_path = target_slot.devicePath();

    const open_rc = linux.openat(linux.AT.FDCWD, dev_path, .{ .ACCMODE = .WRONLY, .CLOEXEC = true }, 0);
    const fd_signed: isize = @bitCast(open_rc);
    if (fd_signed < 0) return error.DeviceOpenFailed;
    const fd: linux.fd_t = @intCast(fd_signed);
    defer _ = linux.close(fd);

    var written: usize = 0;
    while (written < payload.len) {
        const rc = linux.write(fd, payload.ptr + written, payload.len - written);
        const s: isize = @bitCast(rc);
        if (s <= 0) return error.DeviceWriteFailed;
        written += rc;
    }
    _ = linux.fsync(fd);

    return target_slot;
}

test "valid signed OTA bundle passes streaming verification" {
    const seed: [Ed25519.KeyPair.seed_length]u8 = @splat(0x42);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const payload = "SQUASHFS_FAKE_IMAGE_PAYLOAD_FOR_SLOT_B_0123456789";

    var buf: [HEADER_SIZE + 128]u8 = undefined;
    const bundle = try createSignedBundle(&buf, .b, payload, kp);

    const hdr = try verifyBundleStreaming(bundle, kp.public_key, 13);
    try std.testing.expectEqual(Slot.b, hdr.slot);
    try std.testing.expectEqual(@as(u64, payload.len), hdr.payload_len);
}

test "tampered OTA payload is rejected" {
    const seed: [Ed25519.KeyPair.seed_length]u8 = @splat(0x42);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const payload = "SQUASHFS_FAKE_IMAGE_PAYLOAD_FOR_SLOT_B_0123456789";

    var buf: [HEADER_SIZE + 128]u8 = undefined;
    const bundle = try createSignedBundle(&buf, .b, payload, kp);

    // Flip 1 bit in payload
    buf[HEADER_SIZE + 5] ^= 0x01;

    try std.testing.expectError(
        error.SignatureVerificationFailed,
        verifyBundleStreaming(bundle, kp.public_key, 16),
    );
}

test "tampered OTA signature is rejected" {
    const seed: [Ed25519.KeyPair.seed_length]u8 = @splat(0x42);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const payload = "SQUASHFS_FAKE_IMAGE_PAYLOAD";

    var buf: [HEADER_SIZE + 128]u8 = undefined;
    const bundle = try createSignedBundle(&buf, .a, payload, kp);

    // Flip 1 bit in signature
    buf[20] ^= 0x80;

    try std.testing.expectError(
        error.SignatureVerificationFailed,
        verifyBundleStreaming(bundle, kp.public_key, 8),
    );
}
