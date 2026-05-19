const std = @import("std");

pub const Context = struct {
    pub const Header = struct {
        key: []const u8,
        value: []const u8,
    };

    pub const MiddlewareFn = *const fn (ctx: *Context) anyerror!void;

    allocator: std.mem.Allocator,
    io: std.Io,
    stream: std.Io.net.Stream,
    response: std.ArrayList(u8),
    path: []const u8,
    method: []const u8,
    query_string: []const u8,
    // 請求標頭支援（CORS/Auth 驗證）
    request_headers: std.StringHashMap([]const u8),
    // 生產級自訂回應標頭（CORS 開箱即用）
    response_headers: std.ArrayList(Header),

    // 洋蔥模型中間件鏈路調度狀態
    middleware_index: usize,
    middlewares: []const MiddlewareFn,
    final_handler: ?*const fn (ctx: *Context) anyerror!void,

    pub fn init(allocator: std.mem.Allocator, io: std.Io, stream: std.Io.net.Stream, path: []const u8) Context {
        return .{
            .allocator = allocator,
            .io = io,
            .stream = stream,
            .response = std.ArrayList(u8).empty,
            .path = path,
            .method = "GET",
            .query_string = "",
            .request_headers = std.StringHashMap([]const u8).init(allocator),
            .response_headers = std.ArrayList(Header).empty,
            .middleware_index = 0,
            .middlewares = &.{},
            .final_handler = null,
        };
    }

    pub fn deinit(self: *Context) void {
        self.response.deinit(self.allocator);
        self.request_headers.deinit();
        self.response_headers.deinit(self.allocator);
    }

    /// 洋蔥模型鏈式遞進排程 (Onion Pipeline Next)
    pub fn next(self: *Context) anyerror!void {
        if (self.middleware_index < self.middlewares.len) {
            const idx = self.middleware_index;
            self.middleware_index += 1;
            try self.middlewares[idx](self);
        } else if (self.final_handler) |handler| {
            try handler(self);
        }
    }

    /// 設定回應標頭 (CORS / Custom Headers)
    pub fn setHeader(self: *Context, key: []const u8, value: []const u8) !void {
        for (self.response_headers.items) |*h| {
            if (std.mem.eql(u8, h.key, key)) {
                h.value = value;
                return;
            }
        }
        try self.response_headers.append(self.allocator, .{ .key = key, .value = value });
    }

    pub fn write(self: *Context, content: []const u8) !void {
        try self.response.appendSlice(self.allocator, content);
    }

    pub fn getResponse(self: *Context) []const u8 {
        return self.response.items;
    }

    pub fn flush(self: *Context) !void {
        if (self.response.items.len > 0) {
            var data_out: [1][]const u8 = .{self.response.items};
            _ = try self.io.vtable.netWrite(self.io.userdata, self.stream.socket.handle, &[_]u8{}, &data_out, 1);
        }
        self.stream.close(self.io);
    }

    /// 高效零拷貝查詢參數解析工具 (Query Parser)
    /// 比對 key 並提取對應的值，例如 "/api?user=yokoyari" 中的 key "user" -> "yokoyari"
    pub fn getQueryParam(self: *const Context, key: []const u8) ?[]const u8 {
        if (self.query_string.len == 0) return null;

        var params = std.mem.splitScalar(u8, self.query_string, '&');
        while (params.next()) |param| {
            var parts = std.mem.splitScalar(u8, param, '=');
            const k = parts.next() orelse continue;
            const v = parts.next() orelse "";
            if (std.mem.eql(u8, k, key)) {
                return v;
            }
        }
        return null;
    }

    /// 通用 HTTP 響應產生器 (String Response Helper)
    pub fn string(self: *Context, status_code: u16, content_type: []const u8, body: []const u8) !void {
        const status_text = switch (status_code) {
            200 => "OK",
            201 => "Created",
            204 => "No Content",
            400 => "Bad Request",
            401 => "Unauthorized",
            403 => "Forbidden",
            404 => "Not Found",
            413 => "Payload Too Large",
            500 => "Internal Server Error",
            else => "OK",
        };

        var header_buf: std.ArrayList(u8) = .empty;
        defer header_buf.deinit(self.allocator);
        try header_buf.print(self.allocator, "HTTP/1.1 {d} {s}\r\n", .{ status_code, status_text });
        if (body.len > 0 or content_type.len > 0) {
            try header_buf.print(self.allocator, "Content-Type: {s}\r\n", .{content_type});
        }
        try header_buf.print(self.allocator, "Content-Length: {d}\r\n", .{body.len});

        // 寫入自訂回應標頭 (CORS 等)
        for (self.response_headers.items) |h| {
            try header_buf.print(self.allocator, "{s}: {s}\r\n", .{ h.key, h.value });
        }

        try header_buf.print(self.allocator, "Connection: close\r\n\r\n", .{});

        try self.write(header_buf.items);
        if (body.len > 0) {
            try self.write(body);
        }
    }

    /// 自動化 JSON 響應產生器 (JSON Response Helper)
    pub fn json(self: *Context, status_code: u16, data: anytype) !void {
        var json_buf: std.ArrayList(u8) = .empty;
        defer json_buf.deinit(self.allocator);
        var aw = std.Io.Writer.Allocating.fromArrayList(self.allocator, &json_buf);
        defer json_buf = aw.toArrayList();
        try std.json.Stringify.value(data, .{}, &aw.writer);

        const status_text = switch (status_code) {
            200 => "OK",
            201 => "Created",
            400 => "Bad Request",
            401 => "Unauthorized",
            403 => "Forbidden",
            404 => "Not Found",
            500 => "Internal Server Error",
            else => "OK",
        };

        var header_buf: std.ArrayList(u8) = .empty;
        defer header_buf.deinit(self.allocator);
        try header_buf.print(self.allocator, "HTTP/1.1 {d} {s}\r\n", .{ status_code, status_text });
        try header_buf.print(self.allocator, "Content-Type: application/json; charset=utf-8\r\n", .{});
        try header_buf.print(self.allocator, "Content-Length: {d}\r\n", .{json_buf.items.len});

        // 寫入自訂回應標頭 (CORS 等)
        for (self.response_headers.items) |h| {
            try header_buf.print(self.allocator, "{s}: {s}\r\n", .{ h.key, h.value });
        }

        try header_buf.print(self.allocator, "Connection: close\r\n\r\n", .{});

        try self.write(header_buf.items);
        try self.write(json_buf.items);
    }
};
