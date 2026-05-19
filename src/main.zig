const std = @import("std");
const zigfiber = @import("root.zig");

fn helloHandler(ctx: *zigfiber.Context) anyerror!void {
    try ctx.string(200, "text/plain", "Hello World from ZigFiber!");
}

fn statusHandler(ctx: *zigfiber.Context) anyerror!void {
    const response_data = .{
        .status = "healthy",
        .uptime = "normal",
        .version = "1.0.1",
    };
    try ctx.json(200, response_data);
}

pub fn main() !void {
    var gpa = std.heap.DebugAllocator(.{}).init;
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var io_instance = std.Io.Threaded.init(allocator, .{
        .concurrent_limit = .unlimited,
    });
    defer io_instance.deinit();
    const io = io_instance.io();

    var server = zigfiber.Server.init(allocator);
    defer server.deinit();

    // 註冊中間件
    try server.use(zigfiber.corsMiddleware);
    try server.use(zigfiber.loggerMiddleware);

    // 註冊測試路由
    try server.register("GET", "/hello", helloHandler, .FastPath);
    try server.register("GET", "/status", statusHandler, .FastPath);

    try server.build();

    // 讀取環境變量
    var env_map = std.process.Environ.Map.init(allocator);
    defer env_map.deinit();

    var env_i: usize = 0;
    while (std.c.environ[env_i]) |entry| : (env_i += 1) {
        const entry_slice = std.mem.span(entry);
        if (std.mem.indexOfScalar(u8, entry_slice, '=')) |eq_idx| {
            const key = entry_slice[0..eq_idx];
            const val = entry_slice[eq_idx + 1..];
            try env_map.put(key, val);
        }
    }

    const host = env_map.get("HOST") orelse "0.0.0.0";
    const port_str = env_map.get("PORT") orelse "8888";
    const port = std.fmt.parseInt(u16, port_str, 10) catch 8888;

    var acceptor = try zigfiber.Acceptor.init(allocator, &server, host, port);
    
    std.debug.print("🚀 ZigFiber Open Source Server listening on http://{s}:{d}\n", .{ host, port });
    try acceptor.listen(io);
}
