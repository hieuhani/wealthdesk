//! JWT helpers (decoding only; no verification).

const std = @import("std");

/// Reads the `exp` claim (unix seconds) from a JWT without verifying it.
/// Returns null if the token is malformed or has no numeric `exp`.
pub fn exp(gpa: std.mem.Allocator, token: []const u8) ?i64 {
    var it = std.mem.splitScalar(u8, token, '.');
    _ = it.next() orelse return null;
    const payload_b64 = it.next() orelse return null;
    const dec = std.base64.url_safe_no_pad.Decoder;
    // Tolerate padded payloads.
    const trimmed = std.mem.trimEnd(u8, payload_b64, "=");
    const len = dec.calcSizeForSlice(trimmed) catch return null;
    const buf = gpa.alloc(u8, len) catch return null;
    defer gpa.free(buf);
    dec.decode(buf, trimmed) catch return null;

    const parsed = std.json.parseFromSlice(std.json.Value, gpa, buf, .{}) catch return null;
    defer parsed.deinit();
    if (parsed.value != .object) return null;
    const v = parsed.value.object.get("exp") orelse return null;
    return switch (v) {
        .integer => |i| i,
        .float => |f| @intFromFloat(f),
        else => null,
    };
}

test "exp" {
    const a = std.testing.allocator;
    // header {"alg":"none"} . payload {"sub":"x","exp":1795200000} . (no signature)
    const token = "eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4IiwiZXhwIjoxNzk1MjAwMDAwfQ.";
    try std.testing.expectEqual(@as(?i64, 1795200000), exp(a, token));
    try std.testing.expectEqual(@as(?i64, null), exp(a, "not-a-jwt"));
}
