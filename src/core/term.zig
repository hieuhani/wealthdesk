//! Terminal I/O: stdout output, no-echo prompts, fatal errors.

const std = @import("std");
const Io = std.Io;

pub fn writeOut(io: Io, bytes: []const u8) !void {
    try Io.File.stdout().writeStreamingAll(io, bytes);
}

/// Prints "error: ..." to stderr and exits with status 1.
pub fn fail(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("error: " ++ fmt ++ "\n", args);
    std.process.exit(1);
}

pub fn isStdinTty(io: Io) bool {
    return Io.File.stdin().isTty(io) catch false;
}

/// Writes `label` to stderr, then reads one line from stdin (see `readLine`).
pub fn prompt(arena: std.mem.Allocator, io: Io, label: []const u8, echo: bool) ![]const u8 {
    try Io.File.stderr().writeStreamingAll(io, label);
    return readLine(arena, io, echo);
}

/// Reads one line from stdin, without the trailing \r\n. With `echo = false` and a
/// terminal on stdin, typing isn't shown (for passwords and OTPs).
pub fn readLine(arena: std.mem.Allocator, io: Io, echo: bool) ![]const u8 {
    const stdin = Io.File.stdin();
    const is_tty = stdin.isTty(io) catch false;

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
        Io.File.stderr().writeStreamingAll(io, "\n") catch {};
    };

    var buf: [1024]u8 = undefined;
    var reader = stdin.reader(io, &buf);
    const line = (reader.interface.takeDelimiter('\n') catch return error.ReadFailed) orelse "";
    return arena.dupe(u8, std.mem.trimEnd(u8, line, "\r"));
}

/// Writes a JSON body to stdout, re-indented when `pretty` and the body parses,
/// always ending with a newline.
pub fn printJson(arena: std.mem.Allocator, io: Io, body: []const u8, pretty: bool) !void {
    if (pretty) {
        if (std.json.parseFromSliceLeaky(std.json.Value, arena, body, .{})) |v| {
            const out = try std.json.Stringify.valueAlloc(arena, v, .{ .whitespace = .indent_2 });
            try writeOut(io, out);
            try writeOut(io, "\n");
            return;
        } else |_| {}
    }
    try writeOut(io, body);
    if (body.len == 0 or body[body.len - 1] != '\n') try writeOut(io, "\n");
}
