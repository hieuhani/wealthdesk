//! entradex — read-only CLI for a DNSE EntradeX account.
//!
//! Two auth modes:
//!   * Web session (default): `entradex login` with username/password -> JWT (8h),
//!     then read-only commands against the web app's endpoints.
//!   * Official OpenAPI: `entradex openapi accounts` with ENTRADEX_API_KEY/SECRET.
//!
//! Nothing in this program can place, modify or cancel orders.

const std = @import("std");
const Io = std.Io;
const endpoints = @import("endpoints.zig");
const session = @import("session.zig");
const http = @import("http.zig");
const util = @import("util.zig");
const openapi = @import("openapi.zig");

const version = "0.1.0";

const usage =
    \\entradex — read-only CLI for DNSE EntradeX
    \\
    \\USAGE
    \\  entradex <command> [flags]
    \\
    \\SESSION
    \\  login              Sign in with username/password; saves a JWT (valid ~8h)
    \\                     --username <u>       or ENTRADEX_USERNAME, else prompt
    \\                     --password-stdin     read password from stdin (password managers)
    \\                     ENTRADEX_PASSWORD    env var, else prompt with echo off
    \\  logout             Delete the saved session
    \\  status             Show session file, default account and token expiry (no network)
    \\  use <account>      Set the default sub-account
    \\  use --derivative <account>   Set the default derivative sub-account
    \\
    \\DATA (read-only GET; JSON to stdout)
    \\  me                 User profile
    \\  accounts           Sub-accounts
    \\  balance            Cash balance
    \\  assets             Full asset snapshot
    \\  deals              Open positions with real cost basis (breakEvenPrice)
    \\  nav-history        Daily account value          (default window 180d)
    \\  pnl                Daily P&L vs VN-Index        (--type, --range)
    \\  orders             Order history                (default 90d; --symbol --side --status)
    \\  deal-history       Closed deals                 (default 365d; --symbol --status)
    \\  realized           Realized profit report       (default 365d; --symbol)
    \\  cash               Cash statement               (default 90d; --codes)
    \\  corporate-actions  Dividends/rights for holdings (--symbol --types --status)
    \\  golden-egg         "Trứng vàng" product summary
    \\  market-events      Market-wide corporate action calendar
    \\  calendar           Trading days, T+2 date, dividend tax rate
    \\
    \\ANALYTICS
    \\  efficiency         Scorecard per period: return, ranking, win rate, best/worst picks
    \\  weekly-pnl         Weekly P&L split by stocks / Trứng vàng / derivatives
    \\  fees               Lifetime fees and turnover   (uses custody code)
    \\  golden-egg-history Daily Trứng vàng balance     (default 180d)
    \\  golden-egg-terms   Rates of the Trứng vàng products you hold
    \\  golden-egg-catalog Trứng vàng terms on offer
    \\
    \\DERIVATIVES (--account <derivative acct>, ENTRADEX_DERIVATIVE_ACCOUNT, or `use --derivative`)
    \\  derivative-deals         Open positions
    \\  derivative-orders        Order history          (default 90d; --symbol --status)
    \\  derivative-deal-history  Closed deals           (default 365d; --symbol --status)
    \\  derivative-payments      Daily settlement       (default 30d)
    \\  derivative-history       Daily account value    (default 180d)
    \\  derivative-cash          Cash account
    \\  derivative-loan-packages Margin rates and fees
    \\  derivative-report        Margin cash ledger     (default 30d; uses custody code)
    \\  efficiency-derivative    Derivatives scorecard per period
    \\
    \\TOOLS
    \\  endpoints [--json] List every endpoint (URL template, params, response fields)
    \\  url <command>      Print the URL a command would call, without calling it
    \\  raw <path>         GET any path, e.g. raw /deal-service/deals?accountNo={account}
    \\                     ({custody} is substituted too)
    \\                     --host api|api-ds|api-bo (default api)
    \\  openapi accounts   Official OpenAPI (HMAC) — needs ENTRADEX_API_KEY/SECRET
    \\  version
    \\
    \\COMMON FLAGS
    \\  --account <no>     Sub-account (else ENTRADEX_ACCOUNT, else session default)
    \\  --custody <code>   Custody code (else ENTRADEX_CUSTODY_CODE, else session, else from `me`)
    \\  --from YYYY-MM-DD  Start date (default: today minus the command's window)
    \\  --to YYYY-MM-DD    End date (default: today, Asia/Ho_Chi_Minh)
    \\  --days <n>         Window size instead of --from
    \\  --page-size <n>    Default 100        --page <n>   Default 0
    \\  --param k=v        Override or add any query parameter (repeatable)
    \\  --pretty           Indent JSON output
    \\
    \\Exit codes: 0 ok, 1 error, 2 not logged in / session expired, 3 HTTP error
    \\
;

const Flags = struct {
    account: ?[]const u8 = null,
    custody: ?[]const u8 = null,
    derivative: bool = false,
    from: ?[]const u8 = null,
    to: ?[]const u8 = null,
    days: ?u32 = null,
    page_size: []const u8 = "100",
    page: []const u8 = "0",
    pretty: bool = false,
    json: bool = false,
    username: ?[]const u8 = null,
    password_stdin: bool = false,
    host: endpoints.Host = .api,
    named: std.ArrayList(endpoints.KV) = .empty,
    overrides: std.ArrayList(endpoints.KV) = .empty,
    positional: std.ArrayList([]const u8) = .empty,
};

/// Optional per-endpoint flags that map onto `Source.flag` names.
const named_flags = [_][]const u8{ "symbol", "side", "status", "type", "range", "codes", "types" };

const Ctx = struct {
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    env: *std.process.Environ.Map,
    flags: Flags,
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    if (args.len < 2) {
        try writeOut(init.io, usage);
        return;
    }
    const command = args[1];

    var ctx: Ctx = .{
        .gpa = init.gpa,
        .arena = arena,
        .io = init.io,
        .env = init.environ_map,
        .flags = parseFlags(arena, args[2..]) catch |err| fail("invalid arguments: {t}", .{err}),
    };

    if (eql(command, "help") or eql(command, "--help") or eql(command, "-h")) return writeOut(ctx.io, usage);
    if (eql(command, "version") or eql(command, "--version")) return writeOut(ctx.io, "entradex " ++ version ++ "\n");
    if (eql(command, "login")) return cmdLogin(&ctx);
    if (eql(command, "logout")) return cmdLogout(&ctx);
    if (eql(command, "status")) return cmdStatus(&ctx);
    if (eql(command, "use")) return cmdUse(&ctx);
    if (eql(command, "endpoints")) return cmdEndpoints(&ctx);
    if (eql(command, "url")) return cmdUrl(&ctx);
    if (eql(command, "raw")) return cmdRaw(&ctx);
    if (eql(command, "openapi")) return cmdOpenapi(&ctx);
    if (endpoints.find(command)) |e| return cmdEndpoint(&ctx, e);

    fail("unknown command '{s}'. Run `entradex help`.", .{command});
}

// ---------------------------------------------------------------------------
// Argument parsing

fn parseFlags(arena: std.mem.Allocator, args: []const [:0]const u8) !Flags {
    var f: Flags = .{};
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!std.mem.startsWith(u8, a, "--")) {
            try f.positional.append(arena, a);
            continue;
        }
        const name = a[2..];
        if (eql(name, "pretty")) {
            f.pretty = true;
            continue;
        }
        if (eql(name, "json")) {
            f.json = true;
            continue;
        }
        if (eql(name, "derivative")) {
            f.derivative = true;
            continue;
        }
        if (eql(name, "password-stdin")) {
            f.password_stdin = true;
            continue;
        }
        if (eql(name, "password")) return error.UsePasswordStdinOrPromptNotAFlag;

        // Everything below takes a value.
        i += 1;
        if (i >= args.len) return error.MissingFlagValue;
        const v: []const u8 = args[i];

        if (eql(name, "account")) {
            f.account = v;
        } else if (eql(name, "custody")) {
            f.custody = v;
        } else if (eql(name, "from")) {
            if (!util.isIsoDate(v)) return error.FromMustBeYYYYMMDD;
            f.from = v;
        } else if (eql(name, "to")) {
            if (!util.isIsoDate(v)) return error.ToMustBeYYYYMMDD;
            f.to = v;
        } else if (eql(name, "days")) {
            f.days = try std.fmt.parseInt(u32, v, 10);
        } else if (eql(name, "page-size")) {
            _ = try std.fmt.parseInt(u32, v, 10);
            f.page_size = v;
        } else if (eql(name, "page")) {
            _ = try std.fmt.parseInt(u32, v, 10);
            f.page = v;
        } else if (eql(name, "username")) {
            f.username = v;
        } else if (eql(name, "host")) {
            f.host = endpoints.Host.parse(v) orelse return error.HostMustBeApiApiDsOrApiBo;
        } else if (eql(name, "param")) {
            const eq = std.mem.indexOfScalar(u8, v, '=') orelse return error.ParamMustBeKeyEqualsValue;
            try f.overrides.append(arena, .{ .key = v[0..eq], .value = v[eq + 1 ..] });
        } else if (isNamedFlag(name)) {
            try f.named.append(arena, .{ .key = name, .value = v });
        } else {
            return error.UnknownFlag;
        }
    }
    return f;
}

fn isNamedFlag(name: []const u8) bool {
    for (named_flags) |n| if (eql(n, name)) return true;
    return false;
}

// ---------------------------------------------------------------------------
// Session commands

fn cmdLogin(ctx: *Ctx) !void {
    const username = ctx.flags.username orelse ctx.env.get("ENTRADEX_USERNAME") orelse
        try prompt(ctx, "Username (email / phone / custody code): ", true);
    const password = if (ctx.env.get("ENTRADEX_PASSWORD")) |p|
        p
    else if (ctx.flags.password_stdin)
        try readLine(ctx, false)
    else
        try prompt(ctx, "Password: ", false);

    if (username.len == 0 or password.len == 0) fail("username and password are required", .{});

    var client = newClient(ctx);
    defer client.deinit();

    const result = client.login(username, password) catch |err| fail("login request failed: {t}", .{err});
    const token = switch (result) {
        .token => |t| t,
        .err => |r| {
            std.debug.print("login failed: HTTP {d}\n{s}\n", .{ r.status, r.body });
            std.process.exit(2);
        },
    };

    const dir = try session.configDir(ctx.arena, ctx.env);
    const previous = session.load(ctx.arena, ctx.io, dir) catch null;
    var s: session.Session = .{
        .token = token,
        .account = if (previous) |p| p.account else null,
        .derivative_account = if (previous) |p| p.derivative_account else null,
        .custody_code = if (previous) |p| p.custody_code else null,
        .created_at = util.nowUnix(ctx.io),
    };

    if (s.account == null) s.account = firstAccount(ctx, &client, token) catch null;
    try session.save(ctx.arena, ctx.io, dir, s);

    std.debug.print("Logged in. Session saved to {s}/{s}\n", .{ dir, session.file_name });
    if (util.jwtExp(ctx.arena, token)) |exp| printExpiry(ctx, exp);
    if (s.account) |a| std.debug.print("Default account: {s} (change with `entradex use <account>`)\n", .{a});
}

fn cmdLogout(ctx: *Ctx) !void {
    const dir = try session.configDir(ctx.arena, ctx.env);
    const removed = session.remove(ctx.arena, ctx.io, dir) catch |err| fail("could not delete session: {t}", .{err});
    std.debug.print("{s}\n", .{if (removed) "Logged out." else "No saved session."});
}

fn cmdStatus(ctx: *Ctx) !void {
    const dir = try session.configDir(ctx.arena, ctx.env);
    const s = (try session.load(ctx.arena, ctx.io, dir)) orelse {
        std.debug.print("Not logged in (no {s}/{s}).\n", .{ dir, session.file_name });
        std.process.exit(2);
    };
    std.debug.print("Session: {s}/{s}\n", .{ dir, session.file_name });
    std.debug.print("Default account: {s}\n", .{s.account orelse "(none)"});
    if (s.derivative_account) |d| std.debug.print("Derivative account: {s}\n", .{d});
    if (util.jwtExp(ctx.arena, s.token)) |exp| {
        printExpiry(ctx, exp);
        if (exp <= util.nowUnix(ctx.io)) std.process.exit(2);
    } else {
        std.debug.print("Token expiry: unknown (not a decodable JWT)\n", .{});
    }
}

fn cmdUse(ctx: *Ctx) !void {
    if (ctx.flags.positional.items.len != 1) fail("usage: entradex use [--derivative] <account>", .{});
    const dir = try session.configDir(ctx.arena, ctx.env);
    var s = (try session.load(ctx.arena, ctx.io, dir)) orelse fail("not logged in; run `entradex login` first", .{});
    const acct = ctx.flags.positional.items[0];
    if (ctx.flags.derivative) s.derivative_account = acct else s.account = acct;
    try session.save(ctx.arena, ctx.io, dir, s);
    std.debug.print("Default {s}account set to {s}\n", .{ if (ctx.flags.derivative) "derivative " else "", acct });
}

fn printExpiry(ctx: *Ctx, exp: i64) void {
    const now = util.nowUnix(ctx.io);
    if (exp <= now) {
        std.debug.print("Token expired {d} min ago. Run `entradex login`.\n", .{@divFloor(now - exp, 60)});
    } else {
        const mins: u64 = @intCast(@divFloor(exp - now, 60));
        std.debug.print("Token valid for {d}h{d:0>2}m\n", .{ mins / 60, mins % 60 });
    }
}

// ---------------------------------------------------------------------------
// Data commands

fn cmdEndpoint(ctx: *Ctx, e: *const endpoints.Endpoint) !void {
    var auth = try requireSession(ctx);
    var client = newClient(ctx);
    defer client.deinit();

    const url = try urlFor(ctx, &client, &auth, e);
    try fetchAndPrint(ctx, &client, auth.session.token, url);
}

fn cmdUrl(ctx: *Ctx) !void {
    if (ctx.flags.positional.items.len != 1) fail("usage: entradex url <command>", .{});
    const e = endpoints.find(ctx.flags.positional.items[0]) orelse fail("unknown command", .{});
    // Use the session's account if available, else a placeholder; never hits the network.
    const dir = try session.configDir(ctx.arena, ctx.env);
    const s = session.load(ctx.arena, ctx.io, dir) catch null;
    const account = (if (e.derivative) offlineDerivativeAccount(ctx, s) else offlineAccount(ctx, s)) orelse "{account}";
    var in = try inputs(ctx, e, account);
    in.custody = ctx.flags.custody orelse ctx.env.get("ENTRADEX_CUSTODY_CODE") orelse
        (if (s) |x| x.custody_code else null) orelse "{custody}";
    const built = try endpoints.buildUrl(ctx.arena, e, in);
    const url1 = try std.mem.replaceOwned(u8, ctx.arena, built, "%7Baccount%7D", "{account}");
    const url = try std.mem.replaceOwned(u8, ctx.arena, url1, "%7Bcustody%7D", "{custody}");
    try writeOut(ctx.io, try std.fmt.allocPrint(ctx.arena, "GET {s}\n", .{url}));
}

fn cmdRaw(ctx: *Ctx) !void {
    if (ctx.flags.positional.items.len != 1) fail("usage: entradex raw <path> [--host api|api-ds|api-bo]", .{});
    var path = ctx.flags.positional.items[0];
    if (path.len == 0 or path[0] != '/') fail("path must start with '/'", .{});

    var auth = try requireSession(ctx);
    var client = newClient(ctx);
    defer client.deinit();

    if (std.mem.indexOf(u8, path, "{account}") != null) {
        const acct = try resolveAccount(ctx, &client, &auth);
        path = try std.mem.replaceOwned(u8, ctx.arena, path, "{account}", acct);
    }
    if (std.mem.indexOf(u8, path, "{custody}") != null) {
        const code = try resolveCustody(ctx, &client, &auth);
        path = try std.mem.replaceOwned(u8, ctx.arena, path, "{custody}", code);
    }
    const url = try std.fmt.allocPrint(ctx.arena, "{s}{s}", .{ baseOverride(ctx) orelse ctx.flags.host.baseUrl(), path });
    try fetchAndPrint(ctx, &client, auth.session.token, url);
}

fn cmdOpenapi(ctx: *Ctx) !void {
    const sub = if (ctx.flags.positional.items.len > 0) ctx.flags.positional.items[0] else "";
    if (!eql(sub, "accounts")) fail("usage: entradex openapi accounts", .{});
    return openapi.run(ctx.gpa, ctx.io, ctx.env);
}

fn cmdEndpoints(ctx: *Ctx) !void {
    if (ctx.flags.json) {
        const Item = struct {
            command: []const u8,
            method: []const u8 = "GET",
            url: []const u8,
            params: []const struct { name: []const u8, source: []const u8 },
            default_days: ?u16,
            summary: []const u8,
            returns: []const u8,
        };
        var items: std.ArrayList(Item) = .empty;
        for (&endpoints.all) |*e| {
            const ParamOut = @typeInfo(@FieldType(Item, "params")).pointer.child;
            var ps: std.ArrayList(ParamOut) = .empty;
            for (e.params) |p| try ps.append(ctx.arena, .{ .name = p.name, .source = try describeSource(ctx.arena, p.source) });
            try items.append(ctx.arena, .{
                .command = e.command,
                .url = try std.fmt.allocPrint(ctx.arena, "{s}{s}", .{ e.host.baseUrl(), e.path }),
                .params = ps.items,
                .default_days = if (e.usesDates()) e.default_days else null,
                .summary = e.summary,
                .returns = e.returns,
            });
        }
        const out = try std.json.Stringify.valueAlloc(ctx.arena, items.items, .{ .whitespace = .indent_2 });
        try writeOut(ctx.io, out);
        try writeOut(ctx.io, "\n");
        return;
    }
    var buf: std.ArrayList(u8) = .empty;
    for (&endpoints.all) |*e| {
        try buf.print(ctx.arena, "{s:<18} GET {s}{s}\n", .{ e.command, e.host.baseUrl(), e.path });
        if (e.params.len > 0) {
            try buf.appendSlice(ctx.arena, "                   params:");
            for (e.params) |p| try buf.print(ctx.arena, " {s}=<{s}>", .{ p.name, try describeSource(ctx.arena, p.source) });
            try buf.append(ctx.arena, '\n');
        }
        try buf.print(ctx.arena, "                   {s}\n\n", .{e.summary});
    }
    try writeOut(ctx.io, buf.items);
}

fn describeSource(arena: std.mem.Allocator, s: endpoints.Source) ![]const u8 {
    return switch (s) {
        .account => "account",
        .custody => "custody code",
        .from_date => "--from",
        .to_date => "--to",
        .page_size => "--page-size",
        .page_index => "--page",
        .literal => |v| try std.fmt.allocPrint(arena, "fixed:{s}", .{v}),
        .flag => |f| try std.fmt.allocPrint(arena, "--{s} (optional)", .{f}),
    };
}

// ---------------------------------------------------------------------------
// Shared plumbing

const Auth = struct {
    dir: []const u8,
    session: session.Session,
};

fn baseOverride(ctx: *Ctx) ?[]const u8 {
    return ctx.env.get("ENTRADEX_BASE_URL_OVERRIDE");
}

fn newClient(ctx: *Ctx) http.Client {
    var c = http.Client.init(ctx.gpa, ctx.arena, ctx.io);
    c.base_override = baseOverride(ctx);
    if (c.base_override) |b| std.debug.print("warning: ENTRADEX_BASE_URL_OVERRIDE={s} (testing only)\n", .{b});
    return c;
}

fn requireSession(ctx: *Ctx) !Auth {
    const dir = try session.configDir(ctx.arena, ctx.env);
    const s = (session.load(ctx.arena, ctx.io, dir) catch |err| fail("could not read session: {t}", .{err})) orelse {
        std.debug.print("Not logged in. Run `entradex login`.\n", .{});
        std.process.exit(2);
    };
    if (util.jwtExp(ctx.arena, s.token)) |exp| {
        if (exp <= util.nowUnix(ctx.io)) {
            std.debug.print("Session expired. Run `entradex login`.\n", .{});
            std.process.exit(2);
        }
    }
    return .{ .dir = dir, .session = s };
}

fn resolveAccount(ctx: *Ctx, client: *http.Client, auth: *Auth) ![]const u8 {
    if (ctx.flags.account) |a| return a;
    if (ctx.env.get("ENTRADEX_ACCOUNT")) |a| return a;
    if (auth.session.account) |a| return a;
    // No default yet: look it up once and remember it.
    const a = firstAccount(ctx, client, auth.session.token) catch |err|
        fail("no default account and lookup failed ({t}); pass --account", .{err});
    auth.session.account = a;
    session.save(ctx.arena, ctx.io, auth.dir, auth.session) catch {};
    return a;
}

/// Derivative account: never falls back to the stock default or ENTRADEX_ACCOUNT,
/// so a derivative command can't silently query the stock account.
fn resolveDerivativeAccount(ctx: *Ctx, auth: *Auth) []const u8 {
    return offlineDerivativeAccount(ctx, auth.session) orelse
        fail("this is a derivative command: pass --account <derivative account>, set ENTRADEX_DERIVATIVE_ACCOUNT, " ++
            "or run `entradex use --derivative <account>` (see `entradex accounts`)", .{});
}

fn offlineAccount(ctx: *Ctx, s: ?session.Session) ?[]const u8 {
    return ctx.flags.account orelse ctx.env.get("ENTRADEX_ACCOUNT") orelse (if (s) |x| x.account else null);
}

fn offlineDerivativeAccount(ctx: *Ctx, s: ?session.Session) ?[]const u8 {
    return ctx.flags.account orelse ctx.env.get("ENTRADEX_DERIVATIVE_ACCOUNT") orelse
        (if (s) |x| x.derivative_account else null);
}

fn resolveCustody(ctx: *Ctx, client: *http.Client, auth: *Auth) ![]const u8 {
    if (ctx.flags.custody) |c| return c;
    if (ctx.env.get("ENTRADEX_CUSTODY_CODE")) |c| return c;
    if (auth.session.custody_code) |c| return c;
    // Look it up once from the profile and remember it.
    const c = custodyFromMe(ctx, client, auth.session.token) catch |err|
        fail("custody code lookup via `me` failed ({t}); pass --custody", .{err});
    auth.session.custody_code = c;
    session.save(ctx.arena, ctx.io, auth.dir, auth.session) catch {};
    return c;
}

fn custodyFromMe(ctx: *Ctx, client: *http.Client, token: []const u8) ![]const u8 {
    const e = endpoints.find("me").?;
    const url = try endpoints.buildUrl(ctx.arena, e, .{ .base_override = baseOverride(ctx) });
    const r = try client.get(url, token);
    if (!r.ok()) return error.MeRequestFailed;
    const parsed = try std.json.parseFromSliceLeaky(std.json.Value, ctx.arena, r.body, .{});
    if (parsed != .object) return error.UnexpectedShape;
    const v = parsed.object.get("custodyCode") orelse return error.NoCustodyCode;
    if (v != .string or v.string.len == 0) return error.NoCustodyCode;
    return ctx.arena.dupe(u8, v.string);
}

fn urlFor(ctx: *Ctx, client: *http.Client, auth: *Auth, e: *const endpoints.Endpoint) ![]const u8 {
    const account: ?[]const u8 = if (!e.needsAccount())
        null
    else if (e.derivative)
        resolveDerivativeAccount(ctx, auth)
    else
        try resolveAccount(ctx, client, auth);
    var in = try inputs(ctx, e, account);
    if (e.needsCustody()) in.custody = try resolveCustody(ctx, client, auth);
    return endpoints.buildUrl(ctx.arena, e, in) catch |err| switch (err) {
        error.MissingAccount => fail("this command needs an account; pass --account", .{}),
        error.MissingCustodyCode => fail("this command needs a custody code; pass --custody", .{}),
        else => |x| return x,
    };
}

fn inputs(ctx: *Ctx, e: *const endpoints.Endpoint, account: ?[]const u8) !endpoints.Inputs {
    const now = util.nowUnix(ctx.io);
    const to = if (ctx.flags.to) |t| t else blk: {
        const b = try ctx.arena.create([10]u8);
        break :blk util.vnDate(b, now, 0);
    };
    const from = if (ctx.flags.from) |f| f else blk: {
        const days = ctx.flags.days orelse e.default_days;
        const b = try ctx.arena.create([10]u8);
        // Count back from --to when given, so the window is always `days` long.
        const anchor = if (ctx.flags.to) |t| try isoToUnixNoon(t) else now;
        break :blk util.vnDate(b, anchor, days);
    };
    return .{
        .account = account,
        .from_date = from,
        .to_date = to,
        .page_size = ctx.flags.page_size,
        .page_index = ctx.flags.page,
        .flags = ctx.flags.named.items,
        .overrides = ctx.flags.overrides.items,
        .base_override = baseOverride(ctx),
    };
}

/// Unix seconds at 12:00 Vietnam time on an ISO date (safe anchor for day math).
fn isoToUnixNoon(s: []const u8) !i64 {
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
    return days * std.time.s_per_day + 12 * 3600 - util.vn_offset_secs;
}

fn firstAccount(ctx: *Ctx, client: *http.Client, token: []const u8) ![]const u8 {
    const e = endpoints.find("accounts").?;
    const url = try endpoints.buildUrl(ctx.arena, e, .{ .base_override = baseOverride(ctx) });
    const r = try client.get(url, token);
    if (!r.ok()) return error.AccountsRequestFailed;
    const parsed = try std.json.parseFromSliceLeaky(std.json.Value, ctx.arena, r.body, .{});
    const list = switch (parsed) {
        .object => |o| (o.get("accounts") orelse return error.UnexpectedShape),
        .array => parsed,
        else => return error.UnexpectedShape,
    };
    if (list != .array or list.array.items.len == 0) return error.NoAccounts;
    const first = list.array.items[0];
    if (first != .object) return error.UnexpectedShape;
    const id = first.object.get("id") orelse return error.UnexpectedShape;
    return switch (id) {
        .string => |s| try ctx.arena.dupe(u8, s),
        .integer => |i| try std.fmt.allocPrint(ctx.arena, "{d}", .{i}),
        else => error.UnexpectedShape,
    };
}

fn fetchAndPrint(ctx: *Ctx, client: *http.Client, token: []const u8, url: []const u8) !void {
    const r = client.get(url, token) catch |err| fail("request failed: {t} ({s})", .{ err, url });
    if (r.status == 401 or r.status == 403) {
        std.debug.print("HTTP {d}: session expired or not authorized. Run `entradex login`.\n{s}\n", .{ r.status, r.body });
        std.process.exit(2);
    }
    if (!r.ok()) {
        std.debug.print("HTTP {d} for GET {s}\n{s}\n", .{ r.status, url, r.body });
        std.process.exit(3);
    }
    if (ctx.flags.pretty) {
        if (std.json.parseFromSliceLeaky(std.json.Value, ctx.arena, r.body, .{})) |v| {
            const pretty = try std.json.Stringify.valueAlloc(ctx.arena, v, .{ .whitespace = .indent_2 });
            try writeOut(ctx.io, pretty);
            try writeOut(ctx.io, "\n");
            return;
        } else |_| {}
    }
    try writeOut(ctx.io, r.body);
    if (r.body.len == 0 or r.body[r.body.len - 1] != '\n') try writeOut(ctx.io, "\n");
}

// ---------------------------------------------------------------------------
// Terminal I/O

fn prompt(ctx: *Ctx, label: []const u8, echo: bool) ![]const u8 {
    try Io.File.stderr().writeStreamingAll(ctx.io, label);
    return readLine(ctx, echo);
}

fn readLine(ctx: *Ctx, echo: bool) ![]const u8 {
    const stdin = Io.File.stdin();
    const is_tty = stdin.isTty(ctx.io) catch false;

    var restore: ?std.posix.termios = null;
    if (!echo and is_tty) {
        if (std.posix.tcgetattr(stdin.handle)) |orig| {
            var raw = orig;
            raw.lflag.ECHO = false;
            std.posix.tcsetattr(stdin.handle, .NOW, raw) catch {};
            restore = orig;
        } else |_| {}
    }
    defer if (restore) |orig| {
        std.posix.tcsetattr(stdin.handle, .NOW, orig) catch {};
        Io.File.stderr().writeStreamingAll(ctx.io, "\n") catch {};
    };

    var buf: [1024]u8 = undefined;
    var reader = stdin.reader(ctx.io, &buf);
    const line = (reader.interface.takeDelimiter('\n') catch return error.ReadFailed) orelse "";
    return ctx.arena.dupe(u8, std.mem.trimEnd(u8, line, "\r"));
}

fn writeOut(io: Io, bytes: []const u8) !void {
    try Io.File.stdout().writeStreamingAll(io, bytes);
}

fn fail(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("error: " ++ fmt ++ "\n", args);
    std.process.exit(1);
}

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

test {
    _ = endpoints;
    _ = util;
}

test "parseFlags handles values, overrides and rejects --password" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const f = try parseFlags(a, &.{ "--account", "0001", "--symbol", "DSE", "--param", "type=STOCK", "--pretty", "x" });
    try std.testing.expectEqualStrings("0001", f.account.?);
    try std.testing.expect(f.pretty);
    try std.testing.expectEqualStrings("DSE", f.named.items[0].value);
    try std.testing.expectEqualStrings("type", f.overrides.items[0].key);
    try std.testing.expectEqualStrings("x", f.positional.items[0]);
    try std.testing.expectError(error.UsePasswordStdinOrPromptNotAFlag, parseFlags(a, &.{ "--password", "x" }));
    try std.testing.expectError(error.FromMustBeYYYYMMDD, parseFlags(a, &.{ "--from", "20/11/2026" }));
    const g = try parseFlags(a, &.{ "--derivative", "0002", "--custody", "064C000000" });
    try std.testing.expect(g.derivative);
    try std.testing.expectEqualStrings("064C000000", g.custody.?);
}

test "isoToUnixNoon" {
    // 2026-11-21 12:00 +07:00 == 05:00 UTC
    try std.testing.expectEqual(@as(i64, 1795237200), try isoToUnixNoon("2026-11-21"));
}
