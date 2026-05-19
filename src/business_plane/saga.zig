const std = @import("std");
const Context = @import("context.zig").Context;

pub const SagaIntent = enum {
    ProcessPayment,
    SendEmail,
    HeavyComputation,
    Unknown,
};

pub const SagaStatus = enum {
    Pending,
    Completed,
    Failed,
    Compensated,
};

pub const SagaLogEntry = struct {
    id: u64,
    intent: SagaIntent,
    path: []const u8,
    timestamp: u64,
    status: SagaStatus,
};

/// 簡單的 Saga 日誌，用於記錄事務意圖
pub const SagaJournal = struct {
    allocator: std.mem.Allocator,
    logs: std.ArrayList(SagaLogEntry),
    next_id: u64,
    mutex: std.Io.Mutex,

    pub fn init(allocator: std.mem.Allocator) SagaJournal {
        return .{
            .allocator = allocator,
            .logs = .empty,
            .next_id = 1,
            .mutex = .init,
        };
    }

    pub fn deinit(self: *SagaJournal) void {
        self.logs.deinit(self.allocator);
    }

    pub fn logIntent(self: *SagaJournal, io: std.Io, path: []const u8) !u64 {
        try self.mutex.lock(io);
        defer self.mutex.unlock(io);

        const id = self.next_id;
        self.next_id += 1;

        try self.logs.append(self.allocator, .{
            .id = id,
            .intent = .Unknown, // 簡化處理
            .path = path,
            .timestamp = @intCast(std.Io.Clock.now(.real, io).toSeconds()),
            .status = .Pending,
        });

        return id;
    }

    pub fn updateStatus(self: *SagaJournal, io: std.Io, id: u64, status: SagaStatus) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        for (self.logs.items) |*entry| {
            if (entry.id == id) {
                entry.status = status;
                break;
            }
        }
    }
};

/// 負責慢路徑的背景調度
pub const SlowPathDispatcher = struct {
    group: std.Io.Group,
    journal: *SagaJournal,

    pub fn init(journal: *SagaJournal) SlowPathDispatcher {
        return .{
            .group = .init,
            .journal = journal,
        };
    }

    pub fn deinit(self: *SlowPathDispatcher) void {
        _ = self;
        // 在此可處理 group 的關閉邏輯
    }

    pub fn dispatch(self: *SlowPathDispatcher, io: std.Io, ctx: *Context, handler: *const fn (ctx: *Context) anyerror!void) !void {
        const intent_id = try self.journal.logIntent(io, ctx.path);

        // 將耗時操作分發至獨立的並發群組
        try self.group.concurrent(io, workerLoop, .{ self, io, intent_id, ctx, handler });
    }

    fn workerLoop(self: *SlowPathDispatcher, io: std.Io, intent_id: u64, ctx: *Context, handler: *const fn (ctx: *Context) anyerror!void) void {
        // 確保在函數退出時清理 Context
        defer {
            ctx.deinit();
            ctx.allocator.destroy(ctx);
        }

        // 執行實際邏輯
        handler(ctx) catch |err| {
            std.debug.print("SlowPath failed for Intent #{d}: {any}\n", .{ intent_id, err });
            self.journal.updateStatus(io, intent_id, .Failed);
            // 寫回 500 錯誤
            var data_out: [1][]const u8 = .{"HTTP/1.1 500 Internal Server Error\r\nConnection: close\r\nContent-Length: 21\r\n\r\nInternal Server Error"};
            _ = ctx.io.vtable.netWrite(ctx.io.userdata, ctx.stream.socket.handle, &[_]u8{}, &data_out, 1) catch {};
            ctx.stream.close(ctx.io);
            return;
        };

        // 寫回正常響應
        ctx.flush() catch {};
        self.journal.updateStatus(io, intent_id, .Completed);
    }
};
