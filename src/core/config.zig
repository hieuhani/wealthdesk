//! Per-app config directories and private (0600) files.

const std = @import("std");
const Io = std.Io;

/// Config directory for `app`, first match:
///   $<home_var>   (e.g. ENTRADEX_HOME)
///   $XDG_CONFIG_HOME/<app>
///   $HOME/.config/<app>
pub fn dir(arena: std.mem.Allocator, env: *const std.process.Environ.Map, home_var: []const u8, app: []const u8) ![]const u8 {
    if (env.get(home_var)) |p| return arena.dupe(u8, p);
    if (env.get("XDG_CONFIG_HOME")) |p| return std.fs.path.join(arena, &.{ p, app });
    const home = env.get("HOME") orelse return error.NoHomeDirectory;
    return std.fs.path.join(arena, &.{ home, ".config", app });
}

/// Reads `<dir_path>/<name>`, or null if it doesn't exist.
pub fn readFile(arena: std.mem.Allocator, io: Io, dir_path: []const u8, name: []const u8, limit: usize) !?[]u8 {
    const path = try std.fs.path.join(arena, &.{ dir_path, name });
    return Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(limit)) catch |err| switch (err) {
        error.FileNotFound => null,
        else => err,
    };
}

/// Writes `<dir_path>/<name>` with mode 0600, creating the directory if needed.
pub fn writePrivate(arena: std.mem.Allocator, io: Io, dir_path: []const u8, name: []const u8, data: []const u8) !void {
    try Io.Dir.cwd().createDirPath(io, dir_path);
    const path = try std.fs.path.join(arena, &.{ dir_path, name });
    try Io.Dir.cwd().writeFile(io, .{
        .sub_path = path,
        .data = data,
        .flags = .{ .permissions = .fromMode(0o600) },
    });
    // createFile only applies permissions to new files; enforce on existing ones too.
    var f = try Io.Dir.cwd().openFile(io, path, .{ .mode = .read_write });
    defer f.close(io);
    try f.setPermissions(io, .fromMode(0o600));
}

/// Deletes `<dir_path>/<name>`. Returns false if it didn't exist.
pub fn delete(arena: std.mem.Allocator, io: Io, dir_path: []const u8, name: []const u8) !bool {
    const path = try std.fs.path.join(arena, &.{ dir_path, name });
    Io.Dir.cwd().deleteFile(io, path) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}
