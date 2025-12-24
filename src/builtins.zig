const std = @import("std");
const Writer = std.Io.Writer;
const BuiltIns = @This();
const shell = @import("shell.zig");
const Action = shell.Action;
const Shell = shell.Shell;

pub const BuitinError = error{};
pub const BuiltinFn = fn (shell: Shell, args: []const u8) BuitinError!void;

pub const BuiltinType = enum {
    exit,
    echo,
    type,
    pwd,
    cd,

    const fields = @typeInfo(BuiltinType).@"enum".fields;
    const kvsType = [fields.len]struct { []const u8, BuiltinType };
    fn genKvs() kvsType {
        var kv: kvsType = undefined;
        for (fields, 0..) |field, index| {
            kv[index] = .{ field.name, @as(BuiltinType, @enumFromInt(index)) };
        }
        return kv;
    }
    const kvs = genKvs();
    const map: std.StaticStringMap(BuiltinType) = .initComptime(&kvs);
};

pub fn type_(ctx: Shell, cmd: Action) !void {
    const stdout = ctx.stdout;

    if (shell.emptyArgs(cmd)) return;

    var it = std.mem.tokenizeScalar(u8, cmd.args, ' ');

    while (it.next()) |arg| {
        if (BuiltinType.map.has(arg)) {
            try stdout.print("{s} is a shell builtin\n", .{arg});
        } else {
            if (try ctx.get_exe_path_from_env(arg)) |path| {
                defer ctx.allocator.free(path);
                try stdout.print("{s} is {s}{c}{s}\n", .{ arg, path, std.fs.path.sep, arg });
            } else {
                try stdout.print("{s}: not found\n", .{arg});
            }
        }
    }

    try stdout.flush();
}

pub fn echo(ctx: Shell, cmd: Action) !void {
    const stdout = ctx.stdout;
    const args = if (shell.emptyArgs(cmd)) "" else cmd.args;
    try stdout.print("{s}\n", .{args});
}

pub fn pwd(ctx: Shell, cmd: Action) !void {
    const stdout = ctx.stdout;
    const cwd = ctx.cwd.get_cwd();

    const args = if (shell.emptyArgs(cmd)) "" else cmd.args;
    _ = args;

    try stdout.print("{s}\n", .{cwd});
}

pub fn cd(ctx: *Shell, cmd: Action) !void {
    const stdout = ctx.stdout;
    const env = ctx.env;

    var args: []const u8 = undefined;
    if (shell.emptyArgs(cmd) or std.mem.eql(u8, cmd.args, "~")) {
        args = env.get("HOME").?;
    } else {
        args = cmd.args;
    }

    std.process.changeCurDir(args) catch |e| {
        switch (e) {
            error.NotDir, error.FileNotFound => try stdout.print("cd: {s}: No Such file or directory\n", .{args}),
            else => try stdout.print("{any}\n", .{e}),
        }
        return;
    };

    var temp: [std.fs.max_path_bytes]u8 = undefined;
    const new = try std.process.getCwd(&temp);
    ctx.cwd.set_cwd(new) catch |e| return e;
}
