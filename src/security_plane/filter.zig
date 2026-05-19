const std = @import("std");

pub const SecurityError = error{
    Forbidden,
    InvalidToken,
};

pub const SecurityFilter = struct {
    allocator: std.mem.Allocator,
    // 使用哈希集存儲合法的 Token，實現 O(1) 檢查
    valid_tokens: std.StringHashMap(void),

    pub fn init(allocator: std.mem.Allocator) SecurityFilter {
        return .{
            .allocator = allocator,
            .valid_tokens = std.StringHashMap(void).init(allocator),
        };
    }

    pub fn deinit(self: *SecurityFilter) void {
        self.valid_tokens.deinit();
    }

    /// 添加合法 Token
    pub fn addToken(self: *SecurityFilter, token: []const u8) !void {
        try self.valid_tokens.put(token, {});
    }

    /// 核心檢查邏輯：快速過濾非法請求
    pub fn validate(self: *const SecurityFilter, token: []const u8) SecurityError!void {
        if (!self.valid_tokens.contains(token)) {
            return SecurityError.Forbidden;
        }
    }
};
