const std = @import("std");
const Server = @import("../business_plane/server.zig").Server;
const Context = @import("../business_plane/context.zig").Context;
const HttpParser = @import("parser.zig").HttpParser;

pub const Acceptor = struct {
    allocator: std.mem.Allocator,
    server: *Server,
    address: std.Io.net.IpAddress,
    group: std.Io.Group,

    pub fn init(allocator: std.mem.Allocator, server: *Server, host: []const u8, port: u16) !Acceptor {
        const address = try std.Io.net.IpAddress.parse(host, port);
        return .{
            .allocator = allocator,
            .server = server,
            .address = address,
            .group = .init,
        };
    }

    pub fn listen(self: *Acceptor, io: std.Io) !void {
        // 創建監聽器
        var listener = try self.address.listen(io, .{
            .reuse_address = true,
            .kernel_backlog = 1024,
        });
        defer listener.deinit(io);

        while (true) {
            // 接收新連接
            const stream = try listener.accept(io);

            // 使用傳入的多線程 io 進行分發
            try self.group.concurrent(io, handleConnection, .{ self, io, stream });
        }
    }

    /// 處理單個連接的核心邏輯（異步執行）
    fn handleConnection(self: *Acceptor, io: std.Io, stream: std.Io.net.Stream) void {
        handleConnectionInternal(self, io, stream) catch |err| {
            std.debug.print("Handle Connection Error: {any}\n", .{err});
            stream.close(io);
        };
    }

    fn handleConnectionInternal(self: *Acceptor, io: std.Io, stream: std.Io.net.Stream) !void {
        // 1. 讀取請求數據
        var buffer: [4096]u8 = undefined;
        var data_in: [1][]u8 = .{&buffer};
        const n = try io.vtable.netRead(io.userdata, stream.socket.handle, &data_in);
        if (n == 0) {
            stream.close(io);
            return;
        }

        // 2. 初始化 Context (動態分配以支持生命週期轉移)
        var ctx = try self.allocator.create(Context);
        ctx.* = Context.init(self.allocator, io, stream, "");

        // 3. 執行解析
        HttpParser.parse(buffer[0..n], ctx) catch |err| {
            ctx.string(400, "text/plain", "Bad Request") catch {};
            ctx.flush() catch {};
            ctx.deinit();
            self.allocator.destroy(ctx);
            return err;
        };

        // 4. 調度至感知門 (Perception Gate)
        self.server.dispatch(ctx) catch |err| {
            if (err == error.RouteNotFound) {
                // 已在 server.zig 中安全回應 404 (支援 CORS)
            } else if (err == error.Deferred) {
                // 已交由 SlowPath 處理，控制權已轉移
                return;
            } else {
                // 全域 Connection 級崩潰恢復：當業務 Handler 丟出任何異常錯誤，自動回傳 500 錯誤並優雅釋放
                ctx.string(500, "text/plain", "Internal Server Error") catch {};
            }
            ctx.flush() catch {};
            ctx.deinit();
            self.allocator.destroy(ctx);
            return err;
        };

        // 5. 寫回響應 (FastPath 正常返回)
        try ctx.flush();
        ctx.deinit();
        self.allocator.destroy(ctx);
    }
};
