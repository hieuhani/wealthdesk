//! Small helpers: Vietnam-local dates, JWT expiry decoding.

const std = @import("std");

/// Asia/Ho_Chi_Minh has no DST: fixed UTC+7.
pub const vn_offset_secs: i64 = 7 * 3600;

pub fn nowUnix(io: std.Io) i64 {
    const ns = std.Io.Clock.now(.real, io).nanoseconds;
    return @intCast(@divFloor(ns, std.time.ns_per_s));
}

/// Formats the Vietnam-local date `days_back` days before `unix_secs` as YYYY-MM-DD.
pub fn vnDate(buf: *[10]u8, unix_secs: i64, days_back: u32) []const u8 {
    const local = unix_secs + vn_offset_secs;
    const day_index: i64 = @divFloor(local, std.time.s_per_day) - @as(i64, days_back);
    const ed = std.time.epoch.EpochDay{ .day = @intCast(day_index) };
    const yd = ed.calculateYearDay();
    const md = yd.calculateMonthDay();
    _ = std.fmt.bufPrint(buf, "{d:0>4}-{d:0>2}-{d:0>2}", .{
        yd.year,
        md.month.numeric(),
        @as(u8, md.day_index) + 1,
    }) catch unreachable;
    return buf;
}

/// Accepts YYYY-MM-DD only.
pub fn isIsoDate(s: []const u8) bool {
    if (s.len != 10 or s[4] != '-' or s[7] != '-') return false;
    for (s, 0..) |c, i| {
        if (i == 4 or i == 7) continue;
        if (!std.ascii.isDigit(c)) return false;
    }
    const month = std.fmt.parseInt(u8, s[5..7], 10) catch return false;
    const day = std.fmt.parseInt(u8, s[8..10], 10) catch return false;
    return month >= 1 and month <= 12 and day >= 1 and day <= 31;
}

/// Reads the `exp` claim (unix seconds) from a JWT without verifying it.
/// Returns null if the token is malformed or has no numeric `exp`.
pub fn jwtExp(gpa: std.mem.Allocator, token: []const u8) ?i64 {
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
    const exp = parsed.value.object.get("exp") orelse return null;
    return switch (exp) {
        .integer => |i| i,
        .float => |f| @intFromFloat(f),
        else => null,
    };
}

test "vnDate crosses the UTC day boundary at 17:00 UTC" {
    var buf: [10]u8 = undefined;
    // 2026-11-20 16:59:59 UTC -> 23:59:59 in Hanoi, still the 20th.
    try std.testing.expectEqualStrings("2026-11-20", vnDate(&buf, 1795193999, 0));
    // One second later it is the 21st in Hanoi.
    try std.testing.expectEqualStrings("2026-11-21", vnDate(&buf, 1795194000, 0));
    try std.testing.expectEqualStrings("2026-10-22", vnDate(&buf, 1795194000, 30));
}

test "isIsoDate" {
    try std.testing.expect(isIsoDate("2026-11-21"));
    try std.testing.expect(!isIsoDate("21/11/2026"));
    try std.testing.expect(!isIsoDate("2026-13-01"));
    try std.testing.expect(!isIsoDate("2026-1-01"));
}

test "jwtExp" {
    const a = std.testing.allocator;
    // header {"alg":"none"} . payload {"sub":"x","exp":1795200000} . (no signature)
    const token = "eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4IiwiZXhwIjoxNzk1MjAwMDAwfQ.";
    try std.testing.expectEqual(@as(?i64, 1795200000), jwtExp(a, token));
    try std.testing.expectEqual(@as(?i64, null), jwtExp(a, "not-a-jwt"));
}
