const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // 導出核心框架 Module
    _ = b.addModule("zigfiber", .{
        .root_source_file = b.path("src/root.zig"),
    });

    // 建立一個極簡範例執行檔，便於開源用戶測試
    const exe = b.addExecutable(.{
        .name = "zigfiber-example",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    const run_step = b.step("run", "Run the example application");
    run_step.dependOn(&run_cmd.step);
}
