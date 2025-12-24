const std = @import("std");
const builtin = @import("builtin");
const fs = std.fs;
const Allocator = std.mem.Allocator;

const builtins = @import("builtins.zig");

pub const Shell = @This();
allocator: Allocator,
env: std.process.EnvMap,
stdout: *std.Io.Writer,
stdin: *std.Io.Reader,
cwd: Cwd,

const ActionType = union(enum) {
    builtins: builtins.BuiltinType,
    external: void,
};

pub const Action = struct {
    name: []const u8,
    type: ActionType,
    args: []const u8,
};

const Cwd = struct {
    buffer: [std.fs.max_path_bytes]u8 = undefined,
    len: usize = 0,

    const init: Cwd = .{}; //could do this const cwd: @This() = .{};

    pub fn set_cwd(self: *Cwd, new_cwd: []const u8) error{PathTooLong}!void {
        const len = new_cwd.len;

        if (len > std.fs.max_path_bytes) return error.PathTooLong;

        self.len = len;
        @memmove(self.buffer[0..len], new_cwd);
    }

    pub fn get_cwd(self: Cwd) []const u8 {
        return self.buffer[0..self.len];
    }
};

pub fn init(alloc: Allocator, stdout: *std.Io.Writer, stdin: *std.Io.Reader) !Shell {
    var env = try std.process.getEnvMap(alloc);
    errdefer env.deinit();

    var cwd: Cwd = .init;
    var temp: [std.fs.max_path_bytes]u8 = undefined;
    const initial_cwd = std.process.getCwd(&temp) catch return error.RetrievingCWD;
    try cwd.set_cwd(initial_cwd);

    return .{
        .allocator = alloc,
        .env = env,
        .cwd = cwd,
        .stdin = stdin,
        .stdout = stdout,
    };
}

pub fn deint(self: *Shell) void {
    self.env.deinit();
}

pub fn run_external_command(self: Shell, action: Action) !void {
    // here you can either use split sequence or split scalar anyone actually works because i tested both;
    var it = std.mem.tokenizeScalar(u8, action.args, ' ');

    var arg_list: std.ArrayListUnmanaged([]const u8) = .empty;

    try arg_list.append(self.allocator, action.name);

    while (it.next()) |item| {
        if (item.len == 0) continue;
        try arg_list.append(self.allocator, item);
    }

    const slice = try arg_list.toOwnedSlice(self.allocator);
    defer self.allocator.free(slice);

    var thread = std.process.Child.init(slice, self.allocator);

    thread.stderr_behavior = .Inherit;
    thread.stdin_behavior = .Inherit;
    thread.stdout_behavior = .Inherit;

    const term = try thread.spawnAndWait();

    switch (term) {
        .Exited => |code| if (code != 0) std.debug.print("Process exited with with code {d}\n", .{code}),
        else => std.debug.print("Process terminated abnormally\n", .{}),
    }
}

pub fn run(self: *Shell) !void {
    while (true) {
        defer self.stdout.flush() catch {};
        try self.stdout.print("$ ", .{});

        const input = try self.stdin.takeDelimiterExclusive('\n');
        self.stdin.tossBuffered();

        const action = try parseCommand(input[0..input.len]);
        switch (action.type) {
            .builtins => |b| switch (b) {
                .exit => std.process.exit(0),
                .echo => try builtins.echo(self.*, action),
                .type => try builtins.type_(self.*, action),
                .pwd => try builtins.pwd(self.*, action),
                .cd => try builtins.cd(self, action),
            },
            .external => {
                const path_env = try self.get_exe_path_from_env(action.name);
                if (path_env) |path| {
                    defer self.allocator.free(path);
                    try self.run_external_command(action);
                } else {
                    try self.stdout.print("{s}: command not found\n", .{action.name});
                }
            },
        }
    }
}

pub fn parseCommand(input: []u8) !Action {
    var cmd_part_iter = std.mem.splitScalar(u8, std.mem.trim(u8, input, " "), ' ');
    const cmd = cmd_part_iter.first();
    const args = cmd_part_iter.rest();

    if (std.meta.stringToEnum(builtins.BuiltinType, cmd)) |in_cmd| {
        return Action{ .args = args, .name = cmd, .type = .{ .builtins = in_cmd } };
    }

    return .{
        .args = args,
        .name = cmd,
        .type = .external,
    };
}

//wherever you use this remember to free memory as its allocating
pub fn get_exe_path_from_env(self: Shell, cmd_name: []const u8) !?[]u8 {
    const path_env = self.env.get("PATH") orelse return null;

    var token = std.mem.tokenizeScalar(u8, path_env, std.fs.path.delimiter);

    while (token.next()) |dir| {
        const full_path = try fs.path.join(self.allocator, &[_][]const u8{ dir, cmd_name });
        errdefer self.allocator.free(full_path);

        if (check_executable(full_path)) return full_path;
        self.allocator.free(full_path);

        if (builtin.os.tag == .windows and !std.mem.endsWith(u8, cmd_name, ".exe")) {
            const name_exe = try std.fmt.allocPrint(self.allocator, "{}.exe", cmd_name);
            defer self.allocator.free(name_exe);

            const full_path_exe = try fs.path.join(self.allocator, &[_][]const u8{ dir, name_exe });
            errdefer self.allocator.free(full_path_exe);

            if (check_executable(full_path_exe)) return full_path_exe;
            self.allocator.free(full_path_exe);
        }
    }

    return null;
}

pub fn check_executable(path: []const u8) bool {
    std.posix.access(path, std.posix.X_OK) catch return false;
    return true;
}

pub fn emptyArgs(cmd: Action) bool {
    return if (std.mem.eql(u8, cmd.args, "")) true else false;
}
//
// const User = struct { id: i32, name: []const u8 };
// var u = User{ .name = "odunmayo", .id = 10 };
//
// fn check_f_name() !void {
//     const Color = enum { red };
//     const my_color = Color{.red};
//     const name = @tagName(my_color);
//     inline for (std.meta.fieldNames(User)) |f_name| {
//         const value = @field(u, f_name);
//     }
// }
