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
    if (env.get("ENTRADEX_HOME")) |p| return arena.dupe(u8, p);
    if (env.get("XDG_CONFIG_HOME")) |p| return std.fs.path.join(arena, &.{ p, "entradex" });
    const home = env.get("HOME") orelse return error.NoHomeDirectory;
    return std.fs.path.join(arena, &.{ home, ".config", "entradex" });
}

pub fn load(arena: std.mem.Allocator, io: Io, dir_path: []const u8) !?Session {
    const path = try std.fs.path.join(arena, &.{ dir_path, file_name });
    const bytes = Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(64 * 1024)) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    const parsed = try std.json.parseFromSliceLeaky(Session, arena, bytes, .{ .ignore_unknown_fields = true });
    return parsed;
}

pub fn save(arena: std.mem.Allocator, io: Io, dir_path: []const u8, s: Session) !void {
    try Io.Dir.cwd().createDirPath(io, dir_path);
    const path = try std.fs.path.join(arena, &.{ dir_path, file_name });
    const json = try std.json.Stringify.valueAlloc(arena, s, .{ .whitespace = .indent_2 });
    try Io.Dir.cwd().writeFile(io, .{
        .sub_path = path,
        .data = json,
        .flags = .{ .permissions = .fromMode(0o600) },
    });
    // createFile only applies permissions to new files; enforce on existing ones too.
    var f = try Io.Dir.cwd().openFile(io, path, .{ .mode = .read_write });
    defer f.close(io);
    try f.setPermissions(io, .fromMode(0o600));
}

pub fn remove(arena: std.mem.Allocator, io: Io, dir_path: []const u8) !bool {
    const path = try std.fs.path.join(arena, &.{ dir_path, file_name });
    Io.Dir.cwd().deleteFile(io, path) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}
