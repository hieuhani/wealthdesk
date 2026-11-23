//! Dates: Vietnam-local calendar days (fixed UTC+7) and RFC 1123 timestamps.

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

/// Unix seconds at 12:00 Vietnam time on an ISO date (safe anchor for day math).
pub fn isoToUnixNoon(s: []const u8) !i64 {
    const y = try std.fmt.parseInt(i64, s[0..4], 10);
    const m = try std.fmt.parseInt(i64, s[5..7], 10);
    const d = try std.fmt.parseInt(i64, s[8..10], 10);
    // Days from civil (Howard Hinnant's algorithm).
    const yy = if (m <= 2) y - 1 else y;
    const era = @divFloor(yy, 400);
    const yoe = yy - era * 400;
    const mp = @mod(m + 9, 12);
    const doy = @divFloor(153 * mp + 2, 5) + d - 1;
    const doe = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
    const days = era * 146097 + doe - 719468;
    return days * std.time.s_per_day + 12 * 3600 - vn_offset_secs;
}

/// UTC time formatted as RFC 1123, e.g. "Fri, 15 May 2026 07:11:30 +0000".
pub fn rfc1123(buf: []u8, unix_secs: i64) []const u8 {
    const es = std.time.epoch.EpochSeconds{ .secs = @intCast(unix_secs) };
    const epoch_day = es.getEpochDay();
    const day_secs = es.getDaySeconds();
    const year_day = epoch_day.calculateYearDay();
    const month_day = year_day.calculateMonthDay();

    // 1970-01-01 was a Thursday.
    const weekday_names = [_][]const u8{ "Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed" };
    const month_names = [_][]const u8{
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    };

    return std.fmt.bufPrint(buf, "{s}, {d:0>2} {s} {d} {d:0>2}:{d:0>2}:{d:0>2} +0000", .{
        weekday_names[@intCast(epoch_day.day % 7)],
        @as(u6, month_day.day_index) + 1,
        month_names[@intFromEnum(month_day.month) - 1],
        year_day.year,
        day_secs.getHoursIntoDay(),
        day_secs.getMinutesIntoHour(),
        day_secs.getSecondsIntoMinute(),
    }) catch unreachable; // callers pass a buffer sized for the longest output (32 bytes)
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

test "isoToUnixNoon" {
    // 2026-11-21 12:00 +07:00 == 05:00 UTC
    try std.testing.expectEqual(@as(i64, 1795237200), try isoToUnixNoon("2026-11-21"));
}

test "rfc1123" {
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("Fri, 20 Nov 2026 16:59:59 +0000", rfc1123(&buf, 1795193999));
}
