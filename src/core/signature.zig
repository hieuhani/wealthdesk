//! DNSE OpenAPI "HTTP Signature" (HMAC-SHA256) signing. Computes headers only;
//! sending the request is up to each executable's own HTTP layer.
//!
//! Scheme (per DNSE docs):
//!   HMAC-SHA256(secret, "(request-target): <method> <path>\n<date-key>: <date>\nnonce: <nonce>")
//!   -> Base64 -> URL-encode only '+', '/', '=' -> X-Signature header.

const std = @import("std");
const dates = @import("dates.zig");

const HmacSha256 = std.crypto.auth.hmac.sha2.HmacSha256;

pub const Request = struct {
    key_id: []const u8,
    secret: []const u8,
    /// Lowercase, as it appears in the signing string (e.g. "get").
    method: []const u8,
    path: []const u8,
    /// Lowercased name of the date header that is signed (e.g. "x-aux-date" or "date").
    date_key: []const u8,
};

pub const Signed = struct {
    /// Value for the date header named by `Request.date_key`.
    date: []const u8,
    nonce: []const u8,
    signing_string: []const u8,
    encoded_signature: []const u8,
    /// Value for the X-Signature header.
    header: []const u8,
};

/// Signs `r` with a fresh date and nonce. The server rejects clock skew beyond
/// ±1 minute and any replayed nonce, so call this once per request.
pub fn signNow(arena: std.mem.Allocator, io: std.Io, r: Request) !Signed {
    const date_buf = try arena.alloc(u8, 32);
    const date = dates.rfc1123(date_buf, dates.nowUnix(io));
    const nonce_buf = try arena.create([32]u8);
    var raw: [16]u8 = undefined;
    io.random(&raw);
    return signWith(arena, r, date, nonceHex(&raw, nonce_buf));
}

/// Deterministic signing with a given date and nonce (used by `signNow` and tests).
pub fn signWith(arena: std.mem.Allocator, r: Request, date: []const u8, nonce: []const u8) !Signed {
    const signing_string = try std.fmt.allocPrint(
        arena,
        "(request-target): {s} {s}\n{s}: {s}\nnonce: {s}",
        .{ r.method, r.path, r.date_key, date, nonce },
    );
    const sig_buf = try arena.alloc(u8, 44 * 3);
    const encoded = sign(sig_buf, signing_string, r.secret);
    const header = try std.fmt.allocPrint(
        arena,
        "Signature keyId=\"{s}\",algorithm=\"hmac-sha256\",headers=\"(request-target) {s}\",signature=\"{s}\",nonce=\"{s}\"",
        .{ r.key_id, r.date_key, encoded, nonce },
    );
    return .{ .date = date, .nonce = nonce, .signing_string = signing_string, .encoded_signature = encoded, .header = header };
}

/// UUIDv4 from 16 random bytes, as 32 lowercase hex chars without dashes.
pub fn nonceHex(raw: *[16]u8, buf: *[32]u8) []const u8 {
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
/// `buf` must hold at least 44 * 3 bytes.
pub fn sign(buf: []u8, signing_string: []const u8, secret: []const u8) []const u8 {
    var mac: [HmacSha256.mac_length]u8 = undefined;
    HmacSha256.create(&mac, signing_string, secret);
    var b64_buf: [64]u8 = undefined;
    const b64 = std.base64.standard.Encoder.encode(&b64_buf, &mac);

    var n: usize = 0;
    for (b64) |c| {
        const esc: ?[]const u8 = switch (c) {
            '+' => "%2B",
            '/' => "%2F",
            '=' => "%3D",
            else => null,
        };
        if (esc) |e| {
            @memcpy(buf[n .. n + 3], e);
            n += 3;
        } else {
            buf[n] = c;
            n += 1;
        }
    }
    return buf[0..n];
}

test "signWith matches a reference HMAC" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const s = try signWith(arena_state.allocator(), .{
        .key_id = "k",
        .secret = "secret",
        .method = "get",
        .path = "/accounts",
        .date_key = "x-aux-date",
    }, "Fri, 20 Nov 2026 16:59:59 +0000", "0123456789abcdef0123456789abcdef");
    // Python: base64(hmac.new(b"secret", signing_string, sha256)) with + / = escaped.
    try std.testing.expectEqualStrings("92RAtwTDQv%2Bodh4GZJIbwFnasvuy%2BnFzYjhWe4Yh3W8%3D", s.encoded_signature);
    try std.testing.expect(std.mem.indexOf(u8, s.header, "keyId=\"k\"") != null);
}
