//! HTTP layer. By construction this module can only:
//!   - POST the login form (username/password -> JWT), and
//!   - GET with a bearer token.
//! There is no code path that places, modifies or cancels orders.

const std = @import("std");
const Io = std.Io;

pub const login_url = "https://api.dnse.com.vn/auth-service/login";
const user_agent = "entradex-cli/0.1";

pub const Response = struct {
    status: u16,
    body: []u8,

    pub fn ok(r: Response) bool {
        return r.status >= 200 and r.status < 300;
    }
};

pub const Client = struct {
    inner: std.http.Client,
    arena: std.mem.Allocator,
    /// Test hook (ENTRADEX_BASE_URL_OVERRIDE): login goes to <override>/auth-service/login.
    base_override: ?[]const u8 = null,

    pub fn init(gpa: std.mem.Allocator, arena: std.mem.Allocator, io: Io) Client {
        return .{ .inner = .{ .allocator = gpa, .io = io }, .arena = arena };
    }

    pub fn deinit(c: *Client) void {
        c.inner.deinit();
    }

    /// GET `url` with `Authorization: Bearer <token>`. Body is allocated in the arena.
    pub fn get(c: *Client, url: []const u8, token: []const u8) !Response {
        const auth = try std.fmt.allocPrint(c.arena, "Bearer {s}", .{token});
        var body: Io.Writer.Allocating = .init(c.arena);
        const result = try c.inner.fetch(.{
            .location = .{ .url = url },
            .method = .GET,
            .response_writer = &body.writer,
            // Never follow redirects: the bearer token must only go to the host we chose.
            .redirect_behavior = .not_allowed,
            .headers = .{
                .user_agent = .{ .override = user_agent },
                .authorization = .{ .override = auth },
            },
            .extra_headers = &.{.{ .name = "Accept", .value = "application/json" }},
        });
        return .{ .status = @intFromEnum(result.status), .body = body.written() };
    }

    /// POST credentials to the login endpoint. Returns the JWT on success.
    pub fn login(c: *Client, username: []const u8, password: []const u8) !LoginResult {
        const payload = try std.json.Stringify.valueAlloc(c.arena, .{
            .username = username,
            .password = password,
        }, .{});
        var body: Io.Writer.Allocating = .init(c.arena);
        const result = try c.inner.fetch(.{
            .location = .{ .url = if (c.base_override) |b|
                try std.fmt.allocPrint(c.arena, "{s}/auth-service/login", .{b})
            else
                login_url },
            .method = .POST,
            .payload = payload,
            .redirect_behavior = .not_allowed,
            .response_writer = &body.writer,
            .headers = .{
                .user_agent = .{ .override = user_agent },
                .content_type = .{ .override = "application/json" },
            },
            .extra_headers = &.{.{ .name = "Accept", .value = "application/json" }},
        });
        const status: u16 = @intFromEnum(result.status);
        if (status < 200 or status >= 300) return .{ .err = .{ .status = status, .body = body.written() } };

        const Parsed = struct { token: ?[]const u8 = null };
        const parsed = std.json.parseFromSliceLeaky(Parsed, c.arena, body.written(), .{
            .ignore_unknown_fields = true,
        }) catch return .{ .err = .{ .status = status, .body = body.written() } };
        const token = parsed.token orelse return .{ .err = .{ .status = status, .body = body.written() } };
        return .{ .token = token };
    }
};

pub const LoginResult = union(enum) {
    token: []const u8,
    err: Response,
};
