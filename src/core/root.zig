//! core — shared helpers for the DNSE CLIs (`entradex` today, a trading CLI later).
//!
//! Rule: nothing in this module touches the network. Each executable owns its own
//! HTTP layer, so the read-only `entradex` can never pick up write code through
//! `core`. The test at the bottom enforces this.

const std = @import("std");

pub const config = @import("config.zig");
pub const dates = @import("dates.zig");
pub const jwt = @import("jwt.zig");
pub const signature = @import("signature.zig");
pub const term = @import("term.zig");

test {
    _ = config;
    _ = dates;
    _ = jwt;
    _ = signature;
    _ = term;
}

test "core has no network code" {
    const sources = [_][]const u8{
        @embedFile("config.zig"),
        @embedFile("dates.zig"),
        @embedFile("jwt.zig"),
        @embedFile("signature.zig"),
        @embedFile("term.zig"),
    };
    // Split so this file doesn't match itself.
    const banned = [_][]const u8{ "std." ++ "http", "std." ++ "net", "Io." ++ "net", "http." ++ "Client" };
    for (sources) |src| for (banned) |word| {
        try std.testing.expect(std.mem.indexOf(u8, src, word) == null);
    };
}
