//! Official DNSE OpenAPI client (`entradex openapi accounts`) — GET /accounts with
//! HTTP Signature authentication. Kept separate from the web-session commands.
//!
//! Required environment variables:
//!   ENTRADEX_API_KEY     — API key issued by DNSE
//!   ENTRADEX_API_SECRET  — API secret used to compute the HMAC signature
//!
//! Optional:
//!   ENTRADEX_DEBUG=1     — print the signing string and signature to stderr
//!
//! Signature scheme (per DNSE docs):
//!   HMAC-SHA256(secret, "(request-target): <method> <path>\ndate: <date>\nnonce: <nonce>")
//!   -> Base64 -> URL-encode only '+', '/', '=' -> X-Signature header.

const std = @import("std");

const api_key_env = "ENTRADEX_API_KEY";
const api_secret_env = "ENTRADEX_API_SECRET";
const debug_env = "ENTRADEX_DEBUG";

const base_url = "https://openapi.dnse.com.vn";
const request_path = "/accounts";
const method = "get"; // lowercase in the signing string
const api_version = "2026-07-23";

/// GET /accounts carries the date in X-Aux-Date instead of Date. The signing
/// string field key and the headers="..." list must use this name lowercased.
const date_header_name = "X-Aux-Date";
const date_signing_key = "x-aux-date";

const HmacSha256 = std.crypto.auth.hmac.sha2.HmacSha256;

pub fn run(gpa: std.mem.Allocator, io: std.Io, environ_map: *const std.process.Environ.Map) !void {

    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const api_key = environ_map.get(api_key_env) orelse
        std.process.fatal("missing environment variable {s}", .{api_key_env});
    const api_secret = environ_map.get(api_secret_env) orelse
        std.process.fatal("missing environment variable {s} (needed to sign requests)", .{api_secret_env});

    // Fresh Date and nonce for every request: the server rejects clock skew
    // beyond ±1 minute and any replayed signature.
    var date_buf: [32]u8 = undefined;
    const date = rfc1123Now(io, &date_buf);
    var nonce_buf: [32]u8 = undefined;
    const nonce = nonceHex4(io, &nonce_buf);

    // Step 1 — signing string. Lines are joined with \n, no trailing \n.
    // The date field key is the date header name, lowercased.
    const signing_string = try std.fmt.allocPrint(
        arena,
        "(request-target): {s} {s}\n{s}: {s}\nnonce: {s}",
        .{ method, request_path, date_signing_key, date, nonce },
    );

    // Steps 2+3 — HMAC-SHA256 -> Base64 -> partial URL-encode -> header value.
    var sig_buf: [44 * 3]u8 = undefined;
    const encoded_signature = sign(&sig_buf, signing_string, api_secret);
    const x_signature = try std.fmt.allocPrint(
        arena,
        "Signature keyId=\"{s}\",algorithm=\"hmac-sha256\",headers=\"(request-target) {s}\",signature=\"{s}\",nonce=\"{s}\"",
        .{ api_key, date_signing_key, encoded_signature, nonce },
    );

    if (environ_map.get(debug_env) != null) {
        std.debug.print(
            "-- signing string --\n{s}\n-- encoded signature --\n{s}\n--\n",
            .{ signing_string, encoded_signature },
        );
    }

    var client: std.http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    var body: std.Io.Writer.Allocating = .init(gpa);
    defer body.deinit();

    const result = client.fetch(.{
        .location = .{ .url = base_url ++ request_path },
        .response_writer = &body.writer,
        .extra_headers = &.{
            .{ .name = "X-API-Key", .value = api_key },
            .{ .name = date_header_name, .value = date },
            .{ .name = "X-Signature", .value = x_signature },
            .{ .name = "version", .value = api_version },
            .{ .name = "Accept", .value = "application/json" },
        },
    }) catch |err|
        std.process.fatal("request to {s}{s} failed: {t}", .{ base_url, request_path, err });

    const out = try std.fmt.allocPrint(arena, "HTTP {d}\n{s}\n", .{
        @intFromEnum(result.status),
        body.written(),
    });
    try std.Io.File.stdout().writeStreamingAll(io, out);
}

/// Current UTC time formatted as RFC 1123, e.g. "Fri, 15 May 2026 07:11:30 +0000".
fn rfc1123Now(io: std.Io, buf: []u8) []const u8 {
    const ns = std.Io.Clock.now(.real, io).nanoseconds;
    const secs: u64 = @intCast(@divFloor(ns, std.time.ns_per_s));

    const es = std.time.epoch.EpochSeconds{ .secs = secs };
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
    }) catch unreachable; // buf is sized for the longest possible output
}

/// UUIDv4 as 32 lowercase hex chars, no dashes.
fn nonceHex4(io: std.Io, buf: *[32]u8) []const u8 {
    var raw: [16]u8 = undefined;
    io.random(&raw);
    raw[6] = (raw[6] & 0x0f) | 0x40; // version 4
    raw[8] = (raw[8] & 0x3f) | 0x80; // RFC 4122 variant
    const hex_digits = "0123456789abcdef";
    for (raw, 0..) |byte, i| {
        buf[i * 2] = hex_digits[byte >> 4];
        buf[i * 2 + 1] = hex_digits[byte & 0x0f];
    }
    return buf;
}

/// HMAC-SHA256(secret, signing_string) -> Base64 -> URL-encode '+', '/', '=' only.
fn sign(buf: []u8, signing_string: []const u8, secret: []const u8) []const u8 {
    var mac: [HmacSha256.mac_length]u8 = undefined;
    HmacSha256.create(&mac, signing_string, secret);
    var b64_buf: [64]u8 = undefined;
    const b64 = std.base64.standard.Encoder.encode(&b64_buf, &mac);

    var n: usize = 0;
    for (b64) |c| switch (c) {
        '+' => {
            @memcpy(buf[n .. n + 3], "%2B");
            n += 3;
        },
        '/' => {
            @memcpy(buf[n .. n + 3], "%2F");
            n += 3;
        },
        '=' => {
            @memcpy(buf[n .. n + 3], "%3D");
            n += 3;
        },
        else => {
            buf[n] = c;
            n += 1;
        },
    };
    return buf[0..n];
}
