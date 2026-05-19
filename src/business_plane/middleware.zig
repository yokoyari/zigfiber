const std = @import("std");
const Context = @import("context.zig").Context;

/// 路由策略：定義快慢路徑
pub const RoutePolicy = enum {
    FastPath, // 亞毫秒級，不允許 IO
    SlowPath, // 允許 IO，分發至 Worker Pool
};

/// CORS 跨來源資源共享中間件 (CORSMiddleware)
/// 自動為響應注入跨域標頭，並完美過濾 OPTIONS 預檢請求
pub fn corsMiddleware(ctx: *Context) anyerror!void {
    // 注入基礎 CORS 標頭，開箱即用
    try ctx.setHeader("Access-Control-Allow-Origin", "*");
    try ctx.setHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS, PUT, DELETE, PATCH");
    try ctx.setHeader("Access-Control-Allow-Headers", "Content-Type, Authorization, X-Requested-With");
    try ctx.setHeader("Access-Control-Allow-Credentials", "true");

    // 如果是 OPTIONS 預檢請求，直接攔截並返回 204 No Content，不遞進到後續 Handler
    if (std.mem.eql(u8, ctx.method, "OPTIONS")) {
        try ctx.string(204, "", "");
        return;
    }

    // 否則遞進到下一個中間件或業務 Handler
    try ctx.next();
}

/// 高性能日誌統計中間件 (LoggerMiddleware)
/// 自動計算請求的執行時間，並以高亮終端顏色印出 API 訪問日誌
pub fn loggerMiddleware(ctx: *Context) anyerror!void {
    const start_time = std.Io.Timestamp.now(ctx.io, .awake);

    // 遞進到後續鏈路
    try ctx.next();

    const end_time = std.Io.Timestamp.now(ctx.io, .awake);
    const elapsed_ns = end_time.toNanoseconds() - start_time.toNanoseconds();
    const elapsed_ms = @as(f64, @floatFromInt(elapsed_ns)) / 1_000_000.0;

    const ansi_green = "\x1b[32m";
    const ansi_cyan = "\x1b[36m";
    const ansi_reset = "\x1b[0m";
    const ansi_bold = "\x1b[1m";

    std.debug.print("[ZigFiber] " ++ ansi_green ++ "{s:<6}" ++ ansi_reset ++ " | " ++ ansi_cyan ++ "{s:<24}" ++ ansi_reset ++ " | " ++ ansi_bold ++ "{d:.3}ms" ++ ansi_reset ++ "\n", .{
        ctx.method,
        ctx.path,
        elapsed_ms,
    });
}
