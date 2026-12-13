const std = @import("std");
const Allocator = std.mem.Allocator;
const Value = std.json.Value;
const Array = std.json.Array;
const ObjectMap = std.json.ObjectMap;
const ParseError = std.json.ParseError(std.json.Scanner);
const StaticStringMap = std.static_string_map.StaticStringMap;

test "JSON Decode" {
    const json_decode = @This();
    var arena_allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_allocator.deinit();

    const arena = arena_allocator.allocator();

    {
        const input =
            \\{ "Hello": "World" }
        ;

        const Output: type = struct {
            hello: []const u8,
        };

        const decoder = json_decode.object(Output, .{
            .hello = json_decode.field([]const u8, "Hello", json_decode.jsonString),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqualStrings("World", output.hello);
    }

    {
        const input =
            \\{ "active": true, "offset": -12, "count": 42 }
        ;

        const Output: type = struct {
            active: bool,
            offset: i16,
            count: u32,
        };

        const decoder = json_decode.object(Output, .{
            .active = json_decode.field(bool, "active", json_decode.jsonBool),
            .offset = json_decode.field(i16, "offset", json_decode.jsonInt(i16)),
            .count = json_decode.field(u32, "count", json_decode.jsonUint(u32)),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expect(output.active);
        try std.testing.expectEqual(-12, output.offset);
        try std.testing.expectEqual(42, output.count);
    }

    {
        const input =
            \\{ "samples": [1.5, 2, -0.25] }
        ;

        const Output: type = struct {
            samples: []f32,
        };

        const decoder = json_decode.object(Output, .{
            .samples = json_decode.field([]f32, "samples", json_decode.array(f32, json_decode.jsonFloat(f32))),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqualSlices(f32, &.{ 1.5, 2, -0.25 }, output.samples);
    }

    {
        const input =
            \\{ "name": null, "alias": "Ada" }
        ;

        const Output: type = struct {
            name: ?[]const u8,
            alias: ?[]const u8,
        };

        const decoder = json_decode.object(Output, .{
            .name = json_decode.field(?[]const u8, "name", json_decode.nullable([]const u8, json_decode.jsonString)),
            .alias = json_decode.field(?[]const u8, "alias", json_decode.nullable([]const u8, json_decode.jsonString)),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqual(null, output.name);
        try std.testing.expectEqualStrings("Ada", output.alias.?);
    }

    {
        const input =
            \\{ "result": null }
        ;

        const Output: type = struct {
            result: void,
            version: u8,
        };

        const decoder = json_decode.object(Output, .{
            .result = json_decode.field(void, "result", json_decode.jsonNull),
            .version = json_decode.fixed(u8, 1),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqual(1, output.version);
    }

    {
        const input =
            \\{ "status": "in-progress" }
        ;

        const Status = enum { pending, in_progress };
        const Output: type = struct {
            status: Status,
        };

        const decoder = json_decode.object(Output, .{
            .status = json_decode.field(Status, "status", json_decode.stringEnum(Status, .initComptime(.{
                .{ "pending", Status.pending },
                .{ "in-progress", Status.in_progress },
            }))),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqual(Status.in_progress, output.status);
    }

    {
        const input =
            \\{ "users": [{ "name": "Ada" }, { "name": "Grace" }] }
        ;

        const Output: type = struct {
            name: []const u8,
        };

        const decoder = json_decode.object(Output, .{
            .name = json_decode.fieldIn([]const u8, &.{
                .{ .name = "users" },
                .{ .index = 1 },
                .{ .name = "name" },
            }, json_decode.jsonString),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqualStrings("Grace", output.name);
        try std.testing.expectEqual(0, parse_context.segments.len);
    }

    {
        const input =
            \\["Ada", 36]
        ;

        const Output: type = struct {
            name: []const u8,
            age: u8,
        };

        const decoder = json_decode.object(Output, .{
            .name = json_decode.index([]const u8, 0, json_decode.jsonString),
            .age = json_decode.index(u8, 1, json_decode.jsonUint(u8)),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqualStrings("Ada", output.name);
        try std.testing.expectEqual(36, output.age);
    }

    {
        const input =
            \\{}
        ;

        const Output: type = struct {
            name: []const u8,
        };

        const decoder = json_decode.object(Output, .{
            .name = json_decode.field([]const u8, "name", json_decode.jsonString),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectError(error.InvalidJSON, output);
        try std.testing.expectEqualStrings("Missing field name", parse_context.error_msg);
    }

    {
        const input =
            \\{ "count": -1 }
        ;

        const Output: type = struct {
            count: u32,
        };

        const decoder = json_decode.object(Output, .{
            .count = json_decode.field(u32, "count", json_decode.jsonUint(u32)),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectError(error.InvalidJSON, output);
        try std.testing.expectEqualStrings("Expected unsigned integer, got negative integer -1", parse_context.error_msg);
    }

    {
        const input =
            \\["Ada"]
        ;

        const Output: type = struct {
            age: u8,
        };

        const decoder = json_decode.object(Output, .{
            .age = json_decode.index(u8, 1, json_decode.jsonUint(u8)),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectError(error.InvalidJSON, output);
        try std.testing.expectEqualStrings("Index out of bounds 1", parse_context.error_msg);
    }

    {
        const input =
            \\{ "users": [{ "active": true }, { "active": "yes" }] }
        ;

        const User: type = struct {
            active: bool,
        };
        const Output: type = struct {
            users: []User,
        };

        const user_decoder = comptime json_decode.object(User, .{
            .active = json_decode.field(bool, "active", json_decode.jsonBool),
        });
        const decoder = comptime json_decode.object(Output, .{
            .users = json_decode.field([]User, "users", json_decode.array(User, user_decoder)),
        });

        var parse_context: json_decode.Context = .{ .input = input };
        const output = json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectError(error.InvalidJSON, output);
        var buffer: [128]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        try parse_context.print(&writer);
        try std.testing.expectEqualStrings("Expected bool, got string at users[1].active", writer.buffered());
    }

    {
        const input =
            \\{ "active": false }
        ;

        const Output: type = struct {
            active: ?bool,
        };

        const decoder = json_decode.object(Output, .{
            .active = json_decode.optionalField(bool, "active", json_decode.jsonBool),
        });

        var parse_context: json_decode.Context = .init(input);
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqual(false, output.active);
        try std.testing.expectEqual(0, parse_context.segments.len);
    }

    {
        const input =
            \\{}
        ;

        const Output: type = struct {
            active: ?bool,
        };

        const decoder = json_decode.object(Output, .{
            .active = json_decode.optionalField(bool, "active", json_decode.jsonBool),
        });

        var parse_context: json_decode.Context = .init(input);
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqual(null, output.active);
        try std.testing.expectEqual(0, parse_context.segments.len);
    }

    {
        const input =
            \\{ "active": null }
        ;

        const Output: type = struct {
            active: ?bool,
        };

        const decoder = json_decode.object(Output, .{
            .active = json_decode.optionalField(bool, "active", json_decode.jsonBool),
        });

        var parse_context: json_decode.Context = .init(input);
        const output = json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectError(error.InvalidJSON, output);
        try std.testing.expectEqualStrings("Expected bool, got null", parse_context.error_msg);
    }

    {
        const input =
            \\{ "users": [{ "age": 36 }, { "age": 42 }] }
        ;

        const Output: type = struct {
            age: ?u8,
        };

        const decoder = json_decode.object(Output, .{
            .age = json_decode.optionalFieldIn(u8, &.{
                .{ .name = "users" },
                .{ .index = 1 },
                .{ .name = "age" },
            }, json_decode.jsonUint(u8)),
        });

        var parse_context: json_decode.Context = .init(input);
        const output = try json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectEqual(42, output.age);
        try std.testing.expectEqual(0, parse_context.segments.len);
    }

    {
        const input =
            \\{ "users": [] }
        ;

        const Output: type = struct {
            age: ?u8,
        };

        const decoder = json_decode.object(
            Output,
            .{
                .age = json_decode.optionalFieldIn(
                    u8,
                    &.{
                        .{ .name = "users" },
                        .{ .index = 0 },
                        .{ .name = "age" },
                    },
                    json_decode.jsonUint(u8),
                ),
            },
        );

        var parse_context: json_decode.Context = .init(input);
        const output = json_decode.parse(Output, arena, &parse_context, decoder) catch |err| {
            var error_buffer: [512]u8 = undefined;
            var error_writer: std.Io.Writer = .fixed(error_buffer[0..]);

            try parse_context.print(&error_writer);
            std.debug.print("Test error: {s}\n", .{error_writer.buffered()});
            return err;
        };

        try std.testing.expectEqual(null, output.age);
    }

    {
        const input =
            \\{ "user": { "age": "old" } }
        ;

        const Output: type = struct {
            age: ?u8,
        };

        const decoder = json_decode.object(Output, .{
            .age = json_decode.optionalFieldIn(u8, &.{
                .{ .name = "user" },
                .{ .name = "age" },
            }, json_decode.jsonUint(u8)),
        });

        var parse_context: json_decode.Context = .init(input);
        const output = json_decode.parse(Output, arena, &parse_context, decoder);

        try std.testing.expectError(error.InvalidJSON, output);
        try std.testing.expectEqualStrings("Expected integer, got string", parse_context.error_msg);
    }

    {
        const input =
            \\{ "user": { "details": {} } }
        ;

        const Output: type = struct {
            age: ?u8,
            pub const decoder = json_decode.object(@This(), .{
                .age = json_decode.optionalFieldIn(
                    u8,
                    &.{
                        .{ .name = "user" },
                        .{ .name = "details" },
                        .{ .name = "age" },
                    },
                    json_decode.jsonUint(u8),
                ),
            });
        };

        var parse_context: json_decode.Context = .init(input);
        const output = try json_decode.parse(Output, arena, &parse_context, Output.decoder);
        try std.testing.expectEqual(null, output.age);
    }

    {
        const input =
            \\{ "user": { "details": { "age": false } } }
        ;

        const Output: type = struct {
            age: u8,
            pub const decoder = json_decode.object(@This(), .{
                .age = json_decode.fieldIn(
                    u8,
                    &.{
                        .{ .name = "user" },
                        .{ .name = "details" },
                        .{ .name = "age" },
                    },
                    json_decode.jsonUint(u8),
                ),
            });
        };

        var parse_context: json_decode.Context = .init(input);
        _ = json_decode.parse(Output, arena, &parse_context, Output.decoder) catch ret: {
            var error_buffer: [1_024]u8 = undefined;
            var error_writer: std.Io.Writer = .fixed(error_buffer[0..]);

            try parse_context.print(&error_writer);
            try std.testing.expectEqualStrings("Expected integer, got bool at user.details.age", error_writer.buffered());

            break :ret undefined;
        };
    }

    {
        const input =
            \\{ "user": {}, "id": 1 }
        ;

        const Output: type = struct {
            age: ?u8,
            id: u32,
            pub const decoder = json_decode.object(@This(), .{
                .age = json_decode.optionalFieldIn(
                    u8,
                    &.{
                        .{ .name = "user" },
                        .{ .name = "details" },
                        .{ .name = "age" },
                    },
                    json_decode.jsonUint(u8),
                ),
                .id = json_decode.field(
                    u32,
                    "id",
                    json_decode.jsonUint(u32),
                ),
            });
        };

        var parse_context: json_decode.Context = .init(input);
        _ = json_decode.parse(Output, arena, &parse_context, Output.decoder) catch ret: {
            var error_buffer: [1_024]u8 = undefined;
            var error_writer: std.Io.Writer = .fixed(error_buffer[0..]);

            try parse_context.print(&error_writer);
            try std.testing.expectEqualStrings("Expected integer, got bool at id", error_writer.buffered());

            break :ret undefined;
        };
    }

    {
        const input =
            \\{ "user": { "details": {}, "id": false } }
        ;

        const User: type = struct {
            age: ?u8,
            id: u32,

            pub const decoder = json_decode.object(@This(), .{
                .age = json_decode.optionalFieldIn(u8, &.{
                    .{ .name = "details" },
                    .{ .name = "age" },
                }, json_decode.jsonUint(u8)),
                .id = json_decode.field(u32, "id", json_decode.jsonUint(u32)),
            });
        };

        const Output: type = struct {
            user: User,
        };

        const decoder = json_decode.object(Output, .{
            .user = json_decode.field(User, "user", User.decoder),
        });

        var parse_context: json_decode.Context = .init(input);
        const output = json_decode.parse(Output, arena, &parse_context, decoder);
        try std.testing.expectError(error.InvalidJSON, output);

        var error_buffer: [1_024]u8 = undefined;
        var error_writer: std.Io.Writer = .fixed(error_buffer[0..]);
        try parse_context.print(&error_writer);
        try std.testing.expectEqualStrings("Expected integer, got bool at user.id", error_writer.buffered());
    }
}

test "fieldIn expects an array before an index and prints the path once" {
    var arena_allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_allocator.deinit();

    const input =
        \\{ "users": false }
    ;
    const decoder = fieldIn(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
    }, jsonBool);

    var ctx: Context = .init(input);
    const output = parse(bool, arena_allocator.allocator(), &ctx, decoder);
    try std.testing.expectError(error.InvalidJSON, output);

    var buffer: [256]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try ctx.print(&writer);
    try std.testing.expectEqualStrings("Invalid JSON value, expecting array with index 0, got bool at users", writer.buffered());
}

test "optionalFieldIn expects an object before a field in an array element" {
    var arena_allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_allocator.deinit();

    const input =
        \\{ "users": [false] }
    ;
    const decoder = optionalFieldIn(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
        .{ .name = "active" },
    }, jsonBool);

    var ctx: Context = .init(input);
    const output = parse(?bool, arena_allocator.allocator(), &ctx, decoder);
    try std.testing.expectError(error.InvalidJSON, output);

    var buffer: [256]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try ctx.print(&writer);
    try std.testing.expectEqualStrings("Invalid JSON value, expecting object with key active, got bool at users[0]", writer.buffered());
}

test "fieldIn distinguishes indexing an object from a missing array element" {
    var arena_allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_allocator.deinit();

    const input =
        \\{ "users": {} }
    ;
    const decoder = fieldIn(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
    }, jsonBool);

    var ctx: Context = .init(input);
    const output = parse(bool, arena_allocator.allocator(), &ctx, decoder);
    try std.testing.expectError(error.InvalidJSON, output);

    var buffer: [256]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try ctx.print(&writer);
    try std.testing.expectEqualStrings("Attempted to access an object with an index key at users", writer.buffered());
}

test "optionalFieldIn rejects a named field on an array" {
    var arena_allocator: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_allocator.deinit();

    const input =
        \\{ "users": [[]] }
    ;
    const decoder = optionalFieldIn(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
        .{ .name = "active" },
    }, jsonBool);

    var ctx: Context = .init(input);
    const output = parse(?bool, arena_allocator.allocator(), &ctx, decoder);
    try std.testing.expectError(error.InvalidJSON, output);

    var buffer: [256]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try ctx.print(&writer);
    try std.testing.expectEqualStrings("Attempted to access an array with a named key at users[0]", writer.buffered());
}

pub const Error = error{
    OutOfMemory,
    InvalidJSON,
};

pub const Segment: type = struct {
    buffer: [256]u8 = undefined,
    msg: []u8 = &.{},
};

pub const Context: type = struct {
    input: []const u8,

    error_buffer: [256]u8 = undefined,
    error_msg: []const u8 = &.{},

    buffer: [16]Segment = undefined,
    segments: []const Segment = &.{},

    pub fn init(input: []const u8) Context {
        return .{ .input = input };
    }

    pub fn print(ctx: *const Context, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.writeAll(ctx.error_msg);
        if (ctx.segments.len > 0) try writer.writeAll(" at ");
        for (ctx.segments) |segment| {
            try writer.writeAll(segment.msg);
        }
        return;
    }

    pub fn setError(ctx: *Context, comptime fmt: []const u8, args: anytype) void {
        ctx.error_msg = std.fmt.bufPrint(ctx.error_buffer[0..], fmt, args) catch &ctx.error_buffer;
    }

    pub fn pop(ctx: *Context) ?Segment {
        if (ctx.segments.len == 0) return null;
        ctx.segments = ctx.buffer[0 .. ctx.segments.len - 1];
        return ctx.buffer[ctx.segments.len];
    }

    pub fn pushField(ctx: *Context, field_name: []const u8) void {
        if (ctx.segments.len > 0) {
            ctx.push(".{s}", .{field_name});
        } else {
            ctx.push("{s}", .{field_name});
        }
    }

    pub fn pushIndex(ctx: *Context, idx: usize) void {
        ctx.push("[{d}]", .{idx});
    }

    pub fn push(ctx: *Context, comptime fmt: []const u8, args: anytype) void {
        var segment = &ctx.buffer[ctx.segments.len];
        segment.msg = std.fmt.bufPrint(segment.buffer[0..], fmt, args) catch &segment.buffer;
        ctx.segments = ctx.buffer[0 .. ctx.segments.len + 1];
    }
};

pub fn stringEnum(
    comptime E: type,
    comptime mapping: StaticStringMap(E),
) Decoder(E) {
    const StringEnumDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!E {
            const json_string = switch (value) {
                .string => |s| s,
                else => {
                    ctx.setError("Expected string, got {s}", .{fieldType(value)});
                    return error.InvalidJSON;
                },
            };

            _ = allocator;

            const enum_value = mapping.get(json_string) orelse {
                ctx.setError("Invalid value {s} for enum mapping", .{json_string});
                return error.InvalidJSON;
            };

            return enum_value;
        }
    };

    return .{
        .decode = &StringEnumDecoder.decode,
    };
}

fn decodeJsonBool(allocator: Allocator, ctx: *Context, value: Value) Error!bool {
    _ = allocator;

    const json_bool = switch (value) {
        .bool => |b| b,
        else => {
            ctx.setError("Expected bool, got {s}", .{fieldType(value)});
            return error.InvalidJSON;
        },
    };

    return json_bool;
}

pub const jsonBool: Decoder(bool) = .{
    .decode = &decodeJsonBool,
};

pub fn fixed(comptime T: type, comptime default_value: T) Decoder(T) {
    const FixedDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!T {
            _ = allocator;
            _ = ctx;
            _ = value;

            return default_value;
        }
    };

    return .{
        .decode = &FixedDecoder.decode,
    };
}

fn decodeJsonInt(T: type, allocator: Allocator, ctx: *Context, value: Value) Error!T {
    comptime {
        const t_info = @typeInfo(T);

        switch (t_info) {
            .int => |i| {
                if (i.signedness == .unsigned) {
                    @compileError("decodeJsonInt may only take signed integer types");
                }
            },
            else => {
                @compileError("decodeJsonInt may only take signed integer types");
            },
        }
    }

    _ = allocator;

    const json_int = switch (value) {
        .integer => |i| i,
        else => {
            ctx.setError("Expected integer, got {s}", .{fieldType(value)});
            return error.InvalidJSON;
        },
    };

    return @truncate(json_int);
}

pub fn jsonInt(T: type) Decoder(T) {
    const IntDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!T {
            return decodeJsonInt(T, allocator, ctx, value);
        }
    };
    return .{
        .decode = &IntDecoder.decode,
    };
}

fn decodeJsonNull(allocator: Allocator, ctx: *Context, value: Value) Error!void {
    _ = allocator;

    if (value != .null) {
        ctx.setError("Expected null, got {s}", .{fieldType(value)});
        return error.InvalidJSON;
    }

    return;
}

pub const jsonNull: Decoder(void) = .{
    .decode = &decodeJsonNull,
};

fn decodeJsonFloat(T: type, allocator: Allocator, ctx: *Context, value: Value) Error!T {
    comptime {
        const t_info = @typeInfo(T);

        switch (t_info) {
            .float => {},
            else => {
                @compileError("decodeJsonFloat may only take floating point types");
            },
        }
    }

    _ = allocator;

    const json_float: f64 = switch (value) {
        .float => |f| f,
        .integer => |i| @floatFromInt(i),
        else => {
            ctx.setError("Expected float, got {s}", .{fieldType(value)});
            return error.InvalidJSON;
        },
    };

    return @floatCast(json_float);
}

pub fn jsonFloat(T: type) Decoder(T) {
    const FloatDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!T {
            return decodeJsonFloat(T, allocator, ctx, value);
        }
    };
    return .{
        .decode = &FloatDecoder.decode,
    };
}

fn decodeJsonUint(T: type, allocator: Allocator, ctx: *Context, value: Value) Error!T {
    comptime {
        const t_info = @typeInfo(T);

        switch (t_info) {
            .int => |i| {
                if (i.signedness == .signed) {
                    @compileError("decodeJsonUint may only take unsigned integer types");
                }
            },
            else => {
                @compileError("decodeJsonUint may only take unsigned integer types");
            },
        }
    }

    _ = allocator;

    const json_int = switch (value) {
        .integer => |i| i,
        else => {
            ctx.setError("Expected integer, got {s}", .{fieldType(value)});
            return error.InvalidJSON;
        },
    };

    if (json_int < 0) {
        ctx.setError("Expected unsigned integer, got negative integer {d}", .{json_int});
        return error.InvalidJSON;
    }

    return @truncate(@abs(json_int));
}

pub fn jsonUint(T: type) Decoder(T) {
    const UintDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!T {
            return decodeJsonUint(T, allocator, ctx, value);
        }
    };
    return .{
        .decode = &UintDecoder.decode,
    };
}

fn decodeJsonString(allocator: Allocator, ctx: *Context, value: Value) Error![]const u8 {
    const json_string = switch (value) {
        .string => |s| s,
        else => {
            ctx.setError("Expected string, got {s}", .{fieldType(value)});
            return error.InvalidJSON;
        },
    };

    const str_copy = try allocator.alloc(u8, json_string.len);
    @memcpy(str_copy, json_string);

    return str_copy;
}

pub const jsonString: Decoder([]const u8) = .{
    .decode = &decodeJsonString,
};

pub fn array(comptime T: type, comptime decoder: Decoder(T)) Decoder([]T) {
    const ArrayDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error![]T {
            const array_value: Array = switch (value) {
                .array => |a| a,
                else => {
                    ctx.setError("Invalid JSON value, expecting array, got {s}", .{fieldType(value)});
                    return error.InvalidJSON;
                },
            };

            const decoded_items = try allocator.alloc(T, array_value.items.len);
            for (array_value.items, decoded_items, 0..) |item_value, *decoded, idx| {
                ctx.pushIndex(idx);

                decoded.* = try decoder.decode(allocator, ctx, item_value);

                _ = ctx.pop();
            }

            return decoded_items;
        }
    };

    return .{
        .decode = &ArrayDecoder.decode,
    };
}

pub fn nullable(comptime T: type, comptime decoder: Decoder(T)) Decoder(?T) {
    const OptionalDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!?T {
            if (value == .null) {
                return null;
            }

            const decoded_value = try decoder.decode(allocator, ctx, value);
            return decoded_value;
        }
    };

    return .{
        .decode = &OptionalDecoder.decode,
    };
}

pub fn optionalField(comptime T: type, comptime field_name: []const u8, comptime decoder: Decoder(T)) Decoder(?T) {
    const FieldDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!?T {
            const obj = switch (value) {
                .object => |o| o,
                else => {
                    ctx.setError("Invalid JSON value, expecting object, got {s}", .{fieldType(value)});
                    return Error.InvalidJSON;
                },
            };

            const field_value = obj.get(field_name) orelse return null;

            ctx.pushField(field_name);
            const result = try decoder.decode(allocator, ctx, field_value);
            _ = ctx.pop();

            return result;
        }
    };

    return .{
        .decode = &FieldDecoder.decode,
    };
}

pub const Key: type = union(enum) {
    name: []const u8,
    index: usize,
};

const Container: type = union(enum) {
    object: ObjectMap,
    array: Array,

    pub fn get(self: Container, ctx: *Context, key: Key) Error!?Value {
        return switch (self) {
            .object => |o| switch (key) {
                .name => |name| o.get(name),
                .index => {
                    ctx.setError("Attempted to access an object with an index key", .{});
                    return error.InvalidJSON;
                },
            },
            .array => |a| switch (key) {
                .index => |idx| if (idx < a.items.len) a.items[idx] else return null,
                else => {
                    ctx.setError("Attempted to access an array with a named key", .{});
                    return error.InvalidJSON;
                },
            },
        };
    }
};

pub fn fieldIn(comptime T: type, comptime path: []const Key, comptime decoder: Decoder(T)) Decoder(T) {
    const FieldInDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!T {
            var obj: Container = switch (value) {
                .object => |o| Container{ .object = o },
                .array => |a| Container{ .array = a },
                else => {
                    switch (path[0]) {
                        .index => |idx| ctx.setError("Invalid JSON value, expecting array with index {d}, got {s}", .{ idx, fieldType(value) }),
                        .name => |name| ctx.setError("Invalid JSON value, expecting object with key {s}, got {s}", .{ name, fieldType(value) }),
                    }

                    return Error.InvalidJSON;
                },
            };

            var current_value: Value = value;
            for (0..path.len) |i| {
                current_value = try obj.get(ctx, path[i]) orelse {
                    switch (path[i]) {
                        .name => |name| ctx.setError("Missing field {s}", .{name}),
                        .index => |idx| ctx.setError("Missing index {d}", .{idx}),
                    }

                    return Error.InvalidJSON;
                };

                switch (path[i]) {
                    .name => |name| ctx.pushField(name),
                    .index => |idx| ctx.pushIndex(idx),
                }

                if (i == path.len - 1) {
                    break;
                }

                switch (current_value) {
                    .object => |o| obj = Container{ .object = o },
                    .array => |a| obj = Container{ .array = a },
                    else => {
                        switch (path[i + 1]) {
                            .name => |name| ctx.setError(
                                "Invalid JSON value, expecting object with key {s}, got {s}",
                                .{ name, fieldType(current_value) },
                            ),
                            .index => |idx| ctx.setError(
                                "Invalid JSON value, expecting array with index {d}, got {s}",
                                .{ idx, fieldType(current_value) },
                            ),
                        }
                        return Error.InvalidJSON;
                    },
                }
            }

            const result = try decoder.decode(allocator, ctx, current_value);

            for (0..path.len) |_| {
                _ = ctx.pop();
            }

            return result;
        }
    };

    return .{
        .decode = &FieldInDecoder.decode,
    };
}

pub fn optionalFieldIn(comptime T: type, comptime path: []const Key, comptime decoder: Decoder(T)) Decoder(?T) {
    const FieldInDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!?T {
            var obj: Container = switch (value) {
                .object => |o| Container{ .object = o },
                .array => |a| Container{ .array = a },
                else => {
                    switch (path[0]) {
                        .index => |idx| ctx.setError("Invalid JSON value, expecting array with index {d}, got {s}", .{ idx, fieldType(value) }),
                        .name => |name| ctx.setError("Invalid JSON value, expecting object with key {s}, got {s}", .{ name, fieldType(value) }),
                    }

                    return Error.InvalidJSON;
                },
            };

            var current_value: Value = value;
            for (0..path.len) |i| {
                current_value = try obj.get(ctx, path[i]) orelse .null;
                switch (current_value) {
                    .null => {
                        for (0..i) |_| _ = ctx.pop();
                        return null;
                    },
                    else => {},
                }

                switch (path[i]) {
                    .name => |name| ctx.pushField(name),
                    .index => |idx| ctx.pushIndex(idx),
                }

                if (i == path.len - 1) {
                    break;
                }

                switch (current_value) {
                    .object => |o| obj = Container{ .object = o },
                    .array => |a| obj = Container{ .array = a },
                    else => {
                        switch (path[i + 1]) {
                            .name => |name| ctx.setError(
                                "Invalid JSON value, expecting object with key {s}, got {s}",
                                .{ name, fieldType(current_value) },
                            ),
                            .index => |idx| ctx.setError(
                                "Invalid JSON value, expecting array with index {d}, got {s}",
                                .{ idx, fieldType(current_value) },
                            ),
                        }
                        return Error.InvalidJSON;
                    },
                }
            }

            const result = try decoder.decode(allocator, ctx, current_value);

            for (0..path.len) |_| {
                _ = ctx.pop();
            }

            return result;
        }
    };

    return .{
        .decode = &FieldInDecoder.decode,
    };
}

pub fn field(comptime T: type, comptime field_name: []const u8, comptime decoder: Decoder(T)) Decoder(T) {
    const FieldDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!T {
            const obj = switch (value) {
                .object => |o| o,
                else => {
                    ctx.setError("Invalid JSON value, expecting object, got {s}", .{fieldType(value)});
                    return Error.InvalidJSON;
                },
            };

            const field_value = obj.get(field_name) orelse {
                ctx.setError("Missing field {s}", .{field_name});
                return Error.InvalidJSON;
            };

            ctx.pushField(field_name);
            const result = try decoder.decode(allocator, ctx, field_value);
            _ = ctx.pop();

            return result;
        }
    };

    return .{
        .decode = &FieldDecoder.decode,
    };
}

pub fn index(comptime T: type, comptime idx: comptime_int, comptime decoder: Decoder(T)) Decoder(T) {
    const IndexDecoder: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!T {
            const array_value = switch (value) {
                .array => |a| a,
                else => {
                    ctx.setError("Invalid JSON value, expecting array, got {s}", .{fieldType(value)});
                    return Error.InvalidJSON;
                },
            };

            if (idx >= array_value.items.len) {
                ctx.setError("Index out of bounds {d}", .{idx});
                return Error.InvalidJSON;
            }

            const array_member = array_value.items[idx];

            ctx.pushIndex(idx);
            const result = try decoder.decode(allocator, ctx, array_member);
            _ = ctx.pop();

            return result;
        }
    };

    return .{
        .decode = &IndexDecoder.decode,
    };
}

pub fn ObjectDecoder(comptime T: type) type {
    const target_struct = @typeInfo(T).@"struct";
    comptime var decoder_types: [target_struct.field_types.len]type = undefined;
    inline for (target_struct.field_types, 0..) |field_type, idx| {
        decoder_types[idx] = Decoder(field_type);
    }

    return @Struct(
        .auto,
        null,
        target_struct.field_names,
        &decoder_types,
        &@splat(.{}),
    );
}

pub fn object(comptime T: type, comptime object_decoder: ObjectDecoder(T)) Decoder(T) {
    const D: type = struct {
        pub fn decode(allocator: Allocator, ctx: *Context, value: Value) Error!T {
            var output_struct: T = undefined;
            const struct_type = @typeInfo(T).@"struct";

            inline for (struct_type.field_names) |field_name| {
                const decoder = @field(object_decoder, field_name);
                const target_field = &@field(output_struct, field_name);

                target_field.* = try decoder.decode(allocator, ctx, value);
            }
            return output_struct;
        }
    };

    return .{
        .decode = &D.decode,
    };
}

pub fn parse(comptime T: type, arena: Allocator, ctx: *Context, decoder: Decoder(T)) (Error || ParseError)!T {
    const value: Value = try std.json.parseFromSliceLeaky(Value, arena, ctx.input, .{});

    const output = try decoder.decode(arena, ctx, value);

    return output;
}

pub fn Decoder(T: type) type {
    return struct {
        decode: *const fn (allocator: Allocator, ctx: *Context, value: std.json.Value) Error!T,
    };
}

pub fn fieldType(value: Value) []const u8 {
    return switch (value) {
        .null => "null",
        .bool => "bool",
        .integer => "integer",
        .float => "float",
        .string => "string",
        .array => "array",
        .object => "object",
        .number_string => "number_string",
    };
}
