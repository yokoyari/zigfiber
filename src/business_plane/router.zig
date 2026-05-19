const std = @import("std");
const Context = @import("context.zig").Context;
const Handler = @import("server.zig").Handler;

/// HTTP 請求方法列舉
pub const HttpMethod = enum {
    GET,
    POST,
    PUT,
    DELETE,
    ANY,

    pub fn parse(method_str: []const u8) HttpMethod {
        if (std.mem.eql(u8, method_str, "GET")) return .GET;
        if (std.mem.eql(u8, method_str, "POST")) return .POST;
        if (std.mem.eql(u8, method_str, "PUT")) return .PUT;
        if (std.mem.eql(u8, method_str, "DELETE")) return .DELETE;
        return .ANY;
    }
};

/// Branchless Router
/// 使用數據驅動的索引表消除分支，並修正哈希衝突線性探查與 HTTP Method 路由
pub const BranchlessRouter = struct {
    pub const RouteEntry = struct {
        method: HttpMethod,
        path: []const u8,
        handler: Handler,
    };

    entries: []RouteEntry,
    // 遮罩，用於快速取模 (前提是 entries.len 是 2 的冪)
    mask: usize,

    pub fn init(allocator: std.mem.Allocator, routes: []const RouteEntry) !BranchlessRouter {
        // 分配一個 2 的冪次方大小的表，以利快速取模
        const size = std.math.ceilPowerOfTwo(usize, routes.len * 2) catch routes.len * 2;
        const entries = try allocator.alloc(RouteEntry, size);
        @memset(entries, .{ .method = .ANY, .path = "", .handler = emptyHandler });

        for (routes) |r| {
            var idx = hash(r.path) & (size - 1);
            // 線性探查解決衝突，尋找空插槽
            while (entries[idx].handler != emptyHandler) {
                idx = (idx + 1) & (size - 1);
            }
            entries[idx] = r;
        }

        return .{
            .entries = entries,
            .mask = size - 1,
        };
    }

    pub fn deinit(self: *BranchlessRouter, allocator: std.mem.Allocator) void {
        allocator.free(self.entries);
    }

    /// 核心匹配邏輯（修復線性探查搜尋與引入 HTTP 方法匹配）
    pub fn match(self: *const BranchlessRouter, method: HttpMethod, path: []const u8) ?Handler {
        if (path.len == 0) return null;

        const h = hash(path);
        var idx = h & self.mask;

        // 限制最大探查次數，避免極端情況下的無限循環
        var probes: usize = 0;
        const max_probes = self.entries.len;

        while (probes < max_probes) : (probes += 1) {
            const entry = self.entries[idx];
            if (entry.handler == emptyHandler) {
                // 遇到空插槽，表示該路徑路由從未註冊過
                break;
            }

            // 比對 Path 以及 Method (ANY 可匹配任何方法)
            const path_match = std.mem.eql(u8, entry.path, path);
            const method_match = (entry.method == method or entry.method == .ANY);

            if (path_match and method_match) {
                return entry.handler;
            }

            // 發生哈希衝突，繼續線性探查下一個插槽
            idx = (idx + 1) & self.mask;
        }

        return null;
    }

    fn hash(path: []const u8) usize {
        return std.hash.Wyhash.hash(0, path);
    }

    fn emptyHandler(_: *Context) anyerror!void {}
};
