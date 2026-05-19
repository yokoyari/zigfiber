const std = @import("std");
const Context = @import("../business_plane/context.zig").Context;

pub const ParserError = error{
    InvalidRequest,
    HeaderTooLarge,
};

pub const HttpParser = struct {
    /// 極簡零拷貝解析器：提取 Method、Path、Query String 以及 Headers
    pub fn parse(buffer: []const u8, ctx: *Context) ParserError!void {
        var lines = std.mem.splitSequence(u8, buffer, "\r\n");

        // 1. 解析請求行 (Request Line: "GET /path HTTP/1.1" 或 "POST /hello?a=1 HTTP/1.1")
        const first_line = lines.next() orelse return error.InvalidRequest;
        var request_parts = std.mem.splitScalar(u8, first_line, ' ');

        const method = request_parts.next() orelse return error.InvalidRequest; // Method
        const full_uri = request_parts.next() orelse return error.InvalidRequest; // Path + Query String

        ctx.method = method;

        // 2. 切割 Query String 與 Path
        if (std.mem.indexOfScalar(u8, full_uri, '?')) |question_idx| {
            ctx.path = full_uri[0..question_idx];
            ctx.query_string = full_uri[question_idx + 1 ..];
        } else {
            ctx.path = full_uri;
            ctx.query_string = "";
        }

        // 3. 解析 Headers
        while (lines.next()) |line| {
            if (line.len == 0) break; // 空行代表 Header 結束

            if (std.mem.indexOfScalar(u8, line, ':')) |sep| {
                const name = std.mem.trim(u8, line[0..sep], " ");
                const value = std.mem.trim(u8, line[sep + 1 ..], " ");

                // 將 Header 存入 Context
                ctx.request_headers.put(name, value) catch return error.HeaderTooLarge;
            }
        }
    }
};
