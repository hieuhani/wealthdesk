//! Declarative table of the read-only EntradeX web endpoints.
//!
//! Every command the CLI exposes is one row here. The same table drives
//! `entradex endpoints` (machine-readable listing for agents) and the URL
//! builder, so adding an endpoint is a data change, not a code change.
//!
//! These are the web app's internal APIs (reverse-engineered from
//! entradex.dnse.com.vn). They can change without notice. All are GET.

const std = @import("std");

pub const Host = enum {
    api,
    api_ds,
    api_bo,

    pub fn baseUrl(h: Host) []const u8 {
        return switch (h) {
            .api => "https://api.dnse.com.vn",
            .api_ds => "https://api-ds.dnse.com.vn",
            .api_bo => "https://api-bo.dnse.com.vn",
        };
    }

    pub fn parse(s: []const u8) ?Host {
        if (std.mem.eql(u8, s, "api")) return .api;
        if (std.mem.eql(u8, s, "api-ds")) return .api_ds;
        if (std.mem.eql(u8, s, "api-bo")) return .api_bo;
        return null;
    }

    pub fn label(h: Host) []const u8 {
        return switch (h) {
            .api => "api",
            .api_ds => "api-ds",
            .api_bo => "api-bo",
        };
    }
};

/// Where a query parameter's value comes from.
pub const Source = union(enum) {
    /// The resolved sub-account number (--account, ENTRADEX_ACCOUNT, or the session default).
    account,
    /// --from, default: today minus `default_days`.
    from_date,
    /// --to, default: today (Asia/Ho_Chi_Minh).
    to_date,
    /// --page-size, default 100.
    page_size,
    /// --page, default 0.
    page_index,
    /// A fixed value.
    literal: []const u8,
    /// Optional: taken from the named CLI flag (e.g. "symbol" for --symbol). Omitted when absent.
    flag: []const u8,
};

pub const Param = struct {
    name: []const u8,
    source: Source,
};

pub const Endpoint = struct {
    command: []const u8,
    summary: []const u8,
    host: Host,
    /// Path; `{account}` is replaced with the resolved account number.
    path: []const u8,
    params: []const Param = &.{},
    /// Default window for from/to dates, in days.
    default_days: u16 = 30,
    /// Hint shown in `endpoints` / help: what the response contains.
    returns: []const u8,

    pub fn needsAccount(e: Endpoint) bool {
        if (std.mem.indexOf(u8, e.path, "{account}") != null) return true;
        for (e.params) |p| if (p.source == .account) return true;
        return false;
    }

    pub fn usesDates(e: Endpoint) bool {
        for (e.params) |p| switch (p.source) {
            .from_date, .to_date => return true,
            else => {},
        };
        return false;
    }
};

pub const all = [_]Endpoint{
    .{
        .command = "me",
        .summary = "Logged-in user profile",
        .host = .api,
        .path = "/user-service/api/me",
        .returns = "investorId, custodyCode, name, email, mobile",
    },
    .{
        .command = "accounts",
        .summary = "Sub-accounts (account numbers used by every other command)",
        .host = .api,
        .path = "/order-service/accounts",
        .returns = "accounts[]: id (account number), custodyCode, investorId, accountTypeName, derivativeAccount",
    },
    .{
        .command = "balance",
        .summary = "Cash balance of a sub-account",
        .host = .api,
        .path = "/order-service/account-balances/{account}",
        .returns = "totalCash, availableCash, withdrawableCash, stockValue, netAssetValue, totalDebt, marginDebt, receivingAmount, cashDividendReceiving",
    },
    .{
        .command = "assets",
        .summary = "Full asset snapshot (stocks, cash, other products); costPriceVM here is NOT the real cost",
        .host = .api,
        .path = "/customer-asset-bff/api/v1/assets/accounts",
        .params = &.{.{ .name = "accountNos", .source = .account }},
        .returns = "totalValue, accounts[].equity.portfolio[] {symbol, quantity, marketPrice}, accountBalance",
    },
    .{
        .command = "deals",
        .summary = "Open positions with real cost basis (breakEvenPrice includes fees and tax)",
        .host = .api,
        .path = "/deal-service/deals",
        .params = &.{.{ .name = "accountNo", .source = .account }},
        .returns = "deals[]: symbol, status, accumulateQuantity, tradeQuantity, costPrice, averageCostPrice, breakEvenPrice, marketPrice, unrealizedProfit, realizedProfit, t0/t1/t2ReceivingQuantity, dividendReceivingQuantity",
    },
    .{
        .command = "nav-history",
        .summary = "Daily account value history (for returns and drawdown)",
        .host = .api,
        .path = "/asset-service/customer-asset-history",
        .params = &.{
            .{ .name = "investorAccountIds", .source = .account },
            .{ .name = "fromDate", .source = .from_date },
            .{ .name = "toDate", .source = .to_date },
        },
        .default_days = 180,
        .returns = "data.{account}[]: time, netAssetValue, totalCash, stockValue, totalDebt",
    },
    .{
        .command = "pnl",
        .summary = "Daily P&L series vs VN-Index (pass --type and --range; values mirror the web UI tabs)",
        .host = .api_ds,
        .path = "/trade-analytics-api/api/v1/trade-analytics/pnl-series",
        .params = &.{
            .{ .name = "type", .source = .{ .flag = "type" } },
            .{ .name = "range", .source = .{ .flag = "range" } },
            .{ .name = "endDate", .source = .to_date },
            .{ .name = "isHoliday", .source = .{ .literal = "false" } },
        },
        .returns = "data.pnl[] {txnDate, dailyPnl, totalProfitAmount, totalLossAmount}, data.pnlVnIndex[], data.vnIndexFirstReturn",
    },
    .{
        .command = "orders",
        .summary = "Stock order history (fills, average price, fees, tax)",
        .host = .api,
        .path = "/order-service/order-hist",
        .params = &.{
            .{ .name = "accountNo", .source = .account },
            .{ .name = "from", .source = .from_date },
            .{ .name = "to", .source = .to_date },
            .{ .name = "pageSize", .source = .page_size },
            .{ .name = "pageIndex", .source = .page_index },
            .{ .name = "symbol", .source = .{ .flag = "symbol" } },
            .{ .name = "side", .source = .{ .flag = "side" } },
            .{ .name = "statuses", .source = .{ .flag = "status" } },
        },
        .default_days = 90,
        .returns = "data[]: transDate, symbol, side, orderType, price, quantity, fillQuantity, averagePrice, fillValue, dnseFee, exchangeFee, tax, orderStatus; total",
    },
    .{
        .command = "deal-history",
        .summary = "Closed deals",
        .host = .api,
        .path = "/deal-service/deal-hists",
        .params = &.{
            .{ .name = "accountNo", .source = .account },
            .{ .name = "fromDate", .source = .from_date },
            .{ .name = "toDate", .source = .to_date },
            .{ .name = "pageSize", .source = .page_size },
            .{ .name = "symbol", .source = .{ .flag = "symbol" } },
            .{ .name = "status", .source = .{ .flag = "status" } },
        },
        .default_days = 365,
        .returns = "data[] (closed deals), total",
    },
    .{
        .command = "realized",
        .summary = "Realized profit report",
        .host = .api,
        .path = "/deal-service/profit-reports",
        .params = &.{
            .{ .name = "accountNo", .source = .account },
            .{ .name = "fromDate", .source = .from_date },
            .{ .name = "toDate", .source = .to_date },
            .{ .name = "pageSize", .source = .page_size },
            .{ .name = "symbol", .source = .{ .flag = "symbol" } },
        },
        .default_days = 365,
        .returns = "data[] (realized P&L rows), total",
    },
    .{
        .command = "cash",
        .summary = "Cash statement: deposits, withdrawals, dividends, fees",
        .host = .api,
        .path = "/asset-service/v2/cash-statement",
        .params = &.{
            .{ .name = "investorAccountIds", .source = .account },
            .{ .name = "fromDate", .source = .from_date },
            .{ .name = "toDate", .source = .to_date },
            .{ .name = "transactionCodes", .source = .{ .flag = "codes" } },
        },
        .default_days = 90,
        .returns = "beginBalance, endBalance, totalCreditAmount, totalDebitAmount, items[] {transactionDate, transactionCode, transactionDesc, creditAmount, debitAmount, balance}",
    },
    .{
        .command = "corporate-actions",
        .summary = "Dividends and rights for your holdings",
        .host = .api,
        .path = "/asset-service/my-corporate-actions",
        .params = &.{
            .{ .name = "accountNos", .source = .account },
            .{ .name = "page", .source = .page_index },
            .{ .name = "pageSize", .source = .page_size },
            .{ .name = "symbol", .source = .{ .flag = "symbol" } },
            .{ .name = "types", .source = .{ .flag = "types" } },
            .{ .name = "statuses", .source = .{ .flag = "status" } },
        },
        .returns = "data[]: symbol, type, reportDate, actionDate, holdings, ratio, exPrice, qty, amount, amountAfterTax, status",
    },
    .{
        .command = "golden-egg",
        .summary = "\"Trứng vàng\" fixed-income product summary",
        .host = .api,
        .path = "/fi-frontend-api/api/eggs/asset-summary-by-account",
        .returns = "per-account summary of the Trứng vàng product",
    },
    .{
        .command = "market-events",
        .summary = "Market-wide corporate action calendar (not account-specific)",
        .host = .api_bo,
        .path = "/senses-api/corporate-actions",
        .returns = "upcoming corporate actions across listed symbols",
    },
};

pub fn find(command: []const u8) ?*const Endpoint {
    for (&all) |*e| if (std.mem.eql(u8, e.command, command)) return e;
    return null;
}

/// Values supplied by the CLI layer for URL building.
pub const Inputs = struct {
    account: ?[]const u8 = null,
    from_date: []const u8 = "",
    to_date: []const u8 = "",
    page_size: []const u8 = "100",
    page_index: []const u8 = "0",
    /// Optional flags by name (symbol, side, status, type, range, codes, types).
    flags: []const KV = &.{},
    /// Raw `--param key=value` overrides. Override an existing param or add a new one.
    overrides: []const KV = &.{},
    /// Test hook: replaces every host's base URL (ENTRADEX_BASE_URL_OVERRIDE).
    base_override: ?[]const u8 = null,
};

pub const KV = struct { key: []const u8, value: []const u8 };

pub const BuildError = error{ MissingAccount, OutOfMemory };

fn lookup(list: []const KV, key: []const u8) ?[]const u8 {
    var found: ?[]const u8 = null;
    for (list) |kv| if (std.mem.eql(u8, kv.key, key)) {
        found = kv.value; // last one wins
    };
    return found;
}

/// Builds the full URL for an endpoint. Caller owns the returned memory (use an arena).
pub fn buildUrl(gpa: std.mem.Allocator, e: *const Endpoint, in: Inputs) BuildError![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);

    try out.appendSlice(gpa, in.base_override orelse e.host.baseUrl());

    // Path with {account} substitution.
    var rest = e.path;
    while (std.mem.indexOf(u8, rest, "{account}")) |i| {
        try out.appendSlice(gpa, rest[0..i]);
        const acct = in.account orelse return error.MissingAccount;
        try appendEscaped(gpa, &out, acct);
        rest = rest[i + "{account}".len ..];
    }
    try out.appendSlice(gpa, rest);

    var first = true;
    for (e.params) |p| {
        const value: ?[]const u8 = lookup(in.overrides, p.name) orelse switch (p.source) {
            .account => in.account orelse return error.MissingAccount,
            .from_date => in.from_date,
            .to_date => in.to_date,
            .page_size => in.page_size,
            .page_index => in.page_index,
            .literal => |v| v,
            .flag => |f| lookup(in.flags, f),
        };
        if (value) |v| try appendParam(gpa, &out, &first, p.name, v);
    }
    // Overrides that are not declared params are appended as extra params.
    for (in.overrides) |kv| {
        var declared = false;
        for (e.params) |p| if (std.mem.eql(u8, p.name, kv.key)) {
            declared = true;
        };
        if (!declared) try appendParam(gpa, &out, &first, kv.key, kv.value);
    }
    return out.toOwnedSlice(gpa);
}

fn appendParam(gpa: std.mem.Allocator, out: *std.ArrayList(u8), first: *bool, key: []const u8, value: []const u8) !void {
    try out.append(gpa, if (first.*) '?' else '&');
    first.* = false;
    try appendEscaped(gpa, out, key);
    try out.append(gpa, '=');
    try appendEscaped(gpa, out, value);
}

/// Percent-encodes everything outside the RFC 3986 unreserved set, except ','
/// which the API uses as a list separator.
fn appendEscaped(gpa: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    const hex = "0123456789ABCDEF";
    for (s) |c| {
        const keep = std.ascii.isAlphanumeric(c) or c == '-' or c == '_' or c == '.' or c == '~' or c == ',';
        if (keep) {
            try out.append(gpa, c);
        } else {
            try out.appendSlice(gpa, &.{ '%', hex[c >> 4], hex[c & 0x0f] });
        }
    }
}

test "every command is unique and GET-only paths contain no order mutation routes" {
    for (all, 0..) |a, i| {
        for (all[i + 1 ..]) |b| try std.testing.expect(!std.mem.eql(u8, a.command, b.command));
        try std.testing.expect(std.mem.indexOf(u8, a.path, "trading-token") == null);
        try std.testing.expect(std.mem.indexOf(u8, a.path, "/orders") == null or std.mem.indexOf(u8, a.path, "order-hist") != null);
    }
}

test "buildUrl substitutes account in path" {
    const a = std.testing.allocator;
    const url = try buildUrl(a, find("balance").?, .{ .account = "0001" });
    defer a.free(url);
    try std.testing.expectEqualStrings("https://api.dnse.com.vn/order-service/account-balances/0001", url);
}

test "buildUrl fills dates, paging, optional flags and overrides" {
    const a = std.testing.allocator;
    const url = try buildUrl(a, find("orders").?, .{
        .account = "0001",
        .from_date = "2026-08-01",
        .to_date = "2026-11-20",
        .flags = &.{.{ .key = "symbol", .value = "DSE" }},
        .overrides = &.{ .{ .key = "pageSize", .value = "20" }, .{ .key = "extra", .value = "a b" } },
    });
    defer a.free(url);
    try std.testing.expectEqualStrings(
        "https://api.dnse.com.vn/order-service/order-hist?accountNo=0001&from=2026-08-01&to=2026-11-20&pageSize=20&pageIndex=0&symbol=DSE&extra=a%20b",
        url,
    );
}

test "buildUrl omits absent optional flags and errors without account" {
    const a = std.testing.allocator;
    const url = try buildUrl(a, find("pnl").?, .{ .to_date = "2026-11-20", .flags = &.{.{ .key = "range", .value = "6M" }} });
    defer a.free(url);
    try std.testing.expectEqualStrings(
        "https://api-ds.dnse.com.vn/trade-analytics-api/api/v1/trade-analytics/pnl-series?range=6M&endDate=2026-11-20&isHoliday=false",
        url,
    );
    try std.testing.expectError(error.MissingAccount, buildUrl(a, find("deals").?, .{}));
}
