//! Official DNSE OpenAPI client (`entradex openapi accounts`) — GET /accounts with
//! HTTP Signature authentication. Kept separate from the web-session commands.
//! Signing lives in `core.signature`; this file only sends the (GET) request.
//!
//! Required environment variables:
//!   ENTRADEX_API_KEY     — API key issued by DNSE
//!   ENTRADEX_API_SECRET  — API secret used to compute the HMAC signature
//!
//! Optional:
//!   ENTRADEX_DEBUG=1     — print the signing string and signature to stderr

const std = @import("std");
const signature = @import("core").signature;

const api_key_env = "ENTRADEX_API_KEY";
const api_secret_env = "ENTRADEX_API_SECRET";
const debug_env = "ENTRADEX_DEBUG";

const base_url = "https://openapi.dnse.com.vn";
const request_path = "/accounts";
const api_version = "2026-07-23";

/// GET /accounts carries the date in X-Aux-Date instead of Date. The signing
/// string field key and the headers="..." list must use this name lowercased.
const date_header_name = "X-Aux-Date";
const date_signing_key = "x-aux-date";

pub fn run(gpa: std.mem.Allocator, io: std.Io, environ_map: *const std.process.Environ.Map) !void {
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const api_key = environ_map.get(api_key_env) orelse
        std.process.fatal("missing environment variable {s}", .{api_key_env});
    const api_secret = environ_map.get(api_secret_env) orelse
        std.process.fatal("missing environment variable {s} (needed to sign requests)", .{api_secret_env});

    const signed = try signature.signNow(arena, io, .{
        .key_id = api_key,
        .secret = api_secret,
        .method = "get",
        .path = request_path,
        .date_key = date_signing_key,
    });

    if (environ_map.get(debug_env) != null) {
        std.debug.print(
            "-- signing string --\n{s}\n-- encoded signature --\n{s}\n--\n",
            .{ signed.signing_string, signed.encoded_signature },
        );
    }

    var client: std.http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    var body: std.Io.Writer.Allocating = .init(gpa);
    defer body.deinit();

    const result = client.fetch(.{
        .location = .{ .url = base_url ++ request_path },
        .method = .GET,
        // Never follow redirects: the signed headers must only go to DNSE.
        .redirect_behavior = .not_allowed,
        .response_writer = &body.writer,
        .extra_headers = &.{
            .{ .name = "X-API-Key", .value = api_key },
            .{ .name = date_header_name, .value = signed.date },
            .{ .name = "X-Signature", .value = signed.header },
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
