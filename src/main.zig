const std = @import("std");
const fs = std.fs;
const Allocator = std.mem.Allocator;
const zig_shell = @import("zig_shell");
const shell = @import("shell.zig");

pub fn main() !void {
    var gpa = std.heap.DebugAllocator(.{}){};
    const alloc = gpa.allocator();
    defer _ = gpa.deinit();

    var stdout_buffer: [512]u8 = undefined;
    var stdout_printer = fs.File.stdout().writer(&stdout_buffer);
    const writer = &stdout_printer.interface;

    var stdin_buffer: [512]u8 = undefined;
    var stdin_reader = fs.File.stdin().reader(&stdin_buffer);
    const reader = &stdin_reader.interface;

    var zshell: shell.Shell = try .init(alloc, writer, reader);
    defer zshell.deint();

    try zshell.run();
}

test "simple test" {
    const gpa = std.testing.allocator;
    var list: std.ArrayList(i32) = .empty;
    defer list.deinit(gpa); // Try commenting this out and see if zig detects the memory leak!
    try list.append(gpa, 42);
    try std.testing.expectEqual(@as(i32, 42), list.pop());
}

test "fuzz example" {
    const Context = struct {
        fn testOne(context: @This(), input: []const u8) anyerror!void {
            _ = context;
            // Try passing `--fuzz` to `zig build test` and see if it manages to fail this test case!
            try std.testing.expect(!std.mem.eql(u8, "canyoufindme", input));
        }
    };
    try std.testing.fuzz(Context{}, Context.testOne, .{});
}
