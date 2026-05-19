# ⚡ ZigFiber

A high-performance, non-blocking asynchronous web framework built on **Zig 0.16.0** featuring hardware-level efficiency, fiber-based concurrency, and sub-microsecond routing.

---

## ✨ Features

- **🚀 Extreme Performance**: Built on top of Zig 0.16.0 non-blocking event loops, delivering ultra-low latency (<5μs latency, >260k RPS).
- **🧵 Threaded & Fiber-based Concurrency**: Automatic dispatching and task execution utilizing cooperative multi-threading/fibers.
- **🛡️ Integrated Security Plane**: Built-in O(1) Token/API validation filter.
- **🧅 Onion Middleware Stack**: Layered middleware structure supporting global operations like CORS and customizable High-Performance Logging.
- **🔄 Distributed Saga Persistence Coordinator**: Integrated Saga journaling for highly reliable background task processing and transaction safety.

---

## 📦 Installation (Zig Package Manager)

Add `zigfiber` to your `build.zig.zon` dependencies:

```zig
.{
    .name = "your_project",
    .version = "1.0.0",
    .dependencies = .{
        .zigfiber = .{
            .url = "https://gitlab.com/your-username/zigfiber/-/archive/v1.0.1/zigfiber-v1.0.1.tar.gz",
            .hash = "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef", // Replace with the actual hash
        },
    },
}
```

Then add the import in your `build.zig`:

```zig
const zigfiber_dep = b.dependency("zigfiber", .{
    .target = target,
    .optimize = optimize,
});
const zigfiber_mod = zigfiber_dep.module("zigfiber");
exe.root_module.addImport("zigfiber", zigfiber_mod);
```

---

## 🚦 Quick Start Example

Here is a minimal "Hello World" server entrypoint (`src/main.zig`):

```zig
const std = @import("std");
const zigfiber = @import("zigfiber");

fn helloHandler(ctx: *zigfiber.Context) anyerror!void {
    try ctx.string(200, "text/plain", "Hello World from ZigFiber!");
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

    // onion middlewares
    try server.use(zigfiber.corsMiddleware);
    try server.use(zigfiber.loggerMiddleware);

    // register routes
    try server.register("GET", "/hello", helloHandler, .FastPath);
    try server.build();

    var acceptor = try zigfiber.Acceptor.init(allocator, &server, "0.0.0.0", 8888);
    std.debug.print("🚀 Server listening on http://0.0.0.0:8888\n", .{});
    try acceptor.listen(io);
}
```

To run the example:
```bash
zig build run
```

---

## 📄 License

This project is licensed under the MIT License - see the LICENSE file for details.
