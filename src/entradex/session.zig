//! Session storage: the JWT from login plus the default sub-account.
//!
//! Location (first match):
//!   $ENTRADEX_HOME/session.json
//!   $XDG_CONFIG_HOME/entradex/session.json
//!   $HOME/.config/entradex/session.json
//!
//! The file is created with mode 0600. The password is never stored.

const std = @import("std");
const Io = std.Io;
const config = @import("core").config;

pub const file_name = "session.json";

pub const Session = struct {
    token: []const u8,
    /// Default sub-account number, picked at login (first account) or set with `entradex use`.
    account: ?[]const u8 = null,
    /// Default derivative sub-account (`entradex use --derivative <account>`).
    derivative_account: ?[]const u8 = null,
    /// Custody code, cached from `me` the first time a command needs it.
    custody_code: ?[]const u8 = null,
    /// Unix seconds when the token was obtained.
    created_at: i64 = 0,
};

/// Returns the config directory path. Caller owns memory (arena).
pub fn configDir(arena: std.mem.Allocator, env: *const std.process.Environ.Map) ![]const u8 {
    return config.dir(arena, env, "ENTRADEX_HOME", "entradex");
}

pub fn load(arena: std.mem.Allocator, io: Io, dir_path: []const u8) !?Session {
    const bytes = (try config.readFile(arena, io, dir_path, file_name, 64 * 1024)) orelse return null;
    return try std.json.parseFromSliceLeaky(Session, arena, bytes, .{ .ignore_unknown_fields = true });
}

pub fn save(arena: std.mem.Allocator, io: Io, dir_path: []const u8, s: Session) !void {
    const json = try std.json.Stringify.valueAlloc(arena, s, .{ .whitespace = .indent_2 });
    try config.writePrivate(arena, io, dir_path, file_name, json);
}

pub fn remove(arena: std.mem.Allocator, io: Io, dir_path: []const u8) !bool {
    return config.delete(arena, io, dir_path, file_name);
}
