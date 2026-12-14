const std = @import("std");
const json_decode = @import("json_decode.zig");

fn expectDiagnostic(ctx: *const json_decode.Context, expected: []const u8) !void {
    var buffer: [1_024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try ctx.print(&writer);
    try std.testing.expectEqualStrings(expected, writer.buffered());
}

test "parse maps a JSON string to a differently named field" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "Hello": "World" }
    ;

    const Output: type = struct {
        hello: []const u8,
    };

    const decoder = json_decode.object(Output, .{
        .hello = json_decode.field([]const u8, "Hello", json_decode.jsonString),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqualStrings("World", output.hello);
}

test "parse decodes a boolean and signed and unsigned integers" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expect(output.active);
    try std.testing.expectEqual(-12, output.offset);
    try std.testing.expectEqual(42, output.count);
}

test "parse maps a hyphenated string to an enum value" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(Status.in_progress, output.status);
}

test "parse accepts both null and a string for nullable fields" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(null, output.name);
    try std.testing.expectEqualStrings("Ada", output.alias.?);
}

test "parse validates a null field and supplies a fixed value" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(1, output.version);
}

test "parse reports a missing required field" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{}
    ;

    const Output: type = struct {
        name: []const u8,
    };

    const decoder = json_decode.object(Output, .{
        .name = json_decode.field([]const u8, "name", json_decode.jsonString),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Missing field name");
}

test "parse rejects a negative value for an unsigned integer" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "count": -1 }
    ;

    const Output: type = struct {
        count: u32,
    };

    const decoder = json_decode.object(Output, .{
        .count = json_decode.field(u32, "count", json_decode.jsonUint(u32)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Expected unsigned integer, got negative integer -1 at count");
}

test "parse converts integer and fractional array elements to floats" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "samples": [1.5, 2, -0.25] }
    ;

    const Output: type = struct {
        samples: []f32,
    };

    const decoder = json_decode.object(Output, .{
        .samples = json_decode.field([]f32, "samples", json_decode.array(f32, json_decode.jsonFloat(f32))),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqualSlices(f32, &.{ 1.5, 2, -0.25 }, output.samples);
}

test "parse maps elements of a root array to struct fields by index" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqualStrings("Ada", output.name);
    try std.testing.expectEqual(36, output.age);
}

test "parse reports an out-of-bounds array index" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\["Ada"]
    ;

    const Output: type = struct {
        age: u8,
    };

    const decoder = json_decode.object(Output, .{
        .age = json_decode.index(u8, 1, json_decode.jsonUint(u8)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Index out of bounds 1");
}

test "parse identifies the invalid field in the second array element" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Expected bool, got string at users[1].active");
}

test "parse preserves false in a present optional field" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "active": false }
    ;

    const Output: type = struct {
        active: ?bool,
    };

    const decoder = json_decode.object(Output, .{
        .active = json_decode.optionalField(bool, "active", json_decode.jsonBool),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(false, output.active);
    try expectDiagnostic(&ctx, "");
}

test "parse returns null for a missing optional field" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{}
    ;

    const Output: type = struct {
        active: ?bool,
    };

    const decoder = json_decode.object(Output, .{
        .active = json_decode.optionalField(bool, "active", json_decode.jsonBool),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(null, output.active);
    try expectDiagnostic(&ctx, "");
}

test "parse rejects explicit null for an optional boolean" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "active": null }
    ;

    const Output: type = struct {
        active: ?bool,
    };

    const decoder = json_decode.object(Output, .{
        .active = json_decode.optionalField(bool, "active", json_decode.jsonBool),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Expected bool, got null at active");
}

test "parse follows a fieldIn path through an array of objects" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqualStrings("Grace", output.name);
    try expectDiagnostic(&ctx, "");
}

test "parse reports the full path of an invalid required value" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, Output.decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Expected integer, got bool at user.details.age");
}

test "parse expects a root array for fieldIn starting with an index" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input = "false";
    const decoder = json_decode.fieldIn(bool, &.{.{ .index = 0 }}, json_decode.jsonBool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Invalid JSON value, expecting array with index 0, got bool");
}

test "parse reports the expected index when a field holds a scalar" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": false }
    ;
    const decoder = json_decode.fieldIn(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
    }, json_decode.jsonBool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Invalid JSON value, expecting array with index 0, got bool at users");
}

test "parse rejects an index applied to an object" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": {} }
    ;
    const decoder = json_decode.fieldIn(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
    }, json_decode.jsonBool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Attempted to access an object with an index key at users");
}

test "parse follows an optionalFieldIn path through an array of objects" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(42, output.age);
    try expectDiagnostic(&ctx, "");
}

test "parse returns null for a missing element on an optional path" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": [] }
    ;

    const Output: type = struct {
        age: ?u8,
    };

    const decoder = json_decode.object(Output, .{
        .age = json_decode.optionalFieldIn(u8, &.{
            .{ .name = "users" },
            .{ .index = 0 },
            .{ .name = "age" },
        }, json_decode.jsonUint(u8)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(null, output.age);
    try expectDiagnostic(&ctx, "");
}

test "parse returns null for a missing field at the end of an optional path" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, Output.decoder);

    try std.testing.expectEqual(null, output.age);
    try expectDiagnostic(&ctx, "");
}

test "parse reports the full path of an invalid optional value" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Expected integer, got string at user.age");
}

test "parse clears a missing optional path before reporting a root field error" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "user": {}, "id": false }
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

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, Output.decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Expected integer, got bool at id");
}

test "parse preserves the parent path after a missing optional field" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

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

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Expected integer, got bool at user.id");
}

test "parse expects a root array for optionalFieldIn starting with an index" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input = "false";
    const decoder = json_decode.optionalFieldIn(bool, &.{.{ .index = 0 }}, json_decode.jsonBool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Invalid JSON value, expecting array with index 0, got bool");
}

test "parse reports the expected key when an array element is a scalar" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": [false] }
    ;
    const decoder = json_decode.optionalFieldIn(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
        .{ .name = "active" },
    }, json_decode.jsonBool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Invalid JSON value, expecting object with key active, got bool at users[0]");
}

test "parse rejects a named key applied to an array" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": [[]] }
    ;
    const decoder = json_decode.optionalFieldIn(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
        .{ .name = "active" },
    }, json_decode.jsonBool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.InvalidJSON, output);
    try expectDiagnostic(&ctx, "Attempted to access an array with a named key at users[0]");
}
