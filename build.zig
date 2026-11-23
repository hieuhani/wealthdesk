const std = @import("std");

// Layout:
//   src/core/      shared, network-free helpers (dates, JWT, HMAC signing, terminal, config files)
//   src/entradex/  read-only CLI: its own HTTP layer can only POST the login form and GET
//
// A future trading CLI goes in src/trade/ as a separate module + executable that
// imports "core". Never add it to `entradex_imports`: the read-only binary must not
// contain any write code.
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const core = b.createModule(.{
        .root_source_file = b.path("src/core/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    // The only module entradex may import.
    const entradex_imports: []const std.Build.Module.Import = &.{
        .{ .name = "core", .module = core },
    };
    const entradex = b.createModule(.{
        .root_source_file = b.path("src/entradex/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = entradex_imports,
    });

    const exe = b.addExecutable(.{
        .name = "entradex",
        .root_module = entradex,
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.addPassthruArgs();
    const run_step = b.step("run", "Run entradex");
    run_step.dependOn(&run_cmd.step);

    const test_step = b.step("test", "Run unit tests");
    for ([_]*std.Build.Module{ core, entradex }) |m| {
        const t = b.addTest(.{ .root_module = m });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }
}
