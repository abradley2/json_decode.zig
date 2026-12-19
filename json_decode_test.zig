const std = @import("std");
const json_decode = @import("json_decode.zig");

fn expectErrorMessage(ctx: *const json_decode.Context, expected: []const u8) !void {
    var buffer: [1_024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try ctx.printError(&writer);
    try std.testing.expectEqualStrings(expected, writer.buffered());
}

test "readme example" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{
        \\  "name": "Tony",
        \\  "hobbies": [
        \\    { "id": 1, "name": "Football" },
        \\    { "id": 2, "name": "Game Development" }
        \\  ]
        \\}
    ;

    const Hobby: type = struct {
        id: usize,
        name: []const u8,
        pub const decoder = json_decode.object(@This(), .{
            .id = json_decode.field(
                usize,
                "id",
                json_decode.uint(usize),
            ),
            .name = json_decode.field(
                []const u8,
                "name",
                json_decode.string,
            ),
        });
    };

    const Person: type = struct {
        name: []const u8,
        hobbies: []Hobby,
        top_hobby: []const u8,
        pub const decoder = json_decode.object(@This(), .{
            .name = json_decode.field(
                []const u8,
                "name",
                json_decode.string,
            ),
            .hobbies = json_decode.field(
                []Hobby,
                "hobbies",
                json_decode.array(Hobby, Hobby.decoder),
            ),
            .top_hobby = json_decode.path(
                []const u8,
                &.{
                    .{ .name = "hobbies" },
                    .{ .index = 0 },
                    .{ .name = "name" },
                },
                json_decode.string,
            ),
        });
    };

    var decode_context: json_decode.Context = .init(input);
    const person = json_decode.parse(Person, arena.allocator(), &decode_context, Person.decoder) catch {
        var stderr_writer = std.Io.File.stderr().writer(std.testing.io, &.{});
        try decode_context.printErrorLn(&stderr_writer.interface);

        return error.TestFailed;
    };
    try std.testing.expectEqualStrings("Football", person.top_hobby);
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
        .hello = json_decode.field([]const u8, "Hello", json_decode.string),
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
        .active = json_decode.field(bool, "active", json_decode.bool),
        .offset = json_decode.field(i16, "offset", json_decode.int(i16)),
        .count = json_decode.field(u32, "count", json_decode.uint(u32)),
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
        .name = json_decode.field(?[]const u8, "name", json_decode.nullable([]const u8, json_decode.string)),
        .alias = json_decode.field(?[]const u8, "alias", json_decode.nullable([]const u8, json_decode.string)),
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
        .result = json_decode.field(void, "result", json_decode.null),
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
        .name = json_decode.field([]const u8, "name", json_decode.string),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Missing field \"name\"");
}

test "parse quotes a missing field and its full array path separately" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "hobbies": [{ "id": 1 }] }
    ;
    const decoder = json_decode.field([][]const u8, "hobbies", json_decode.array(
        []const u8,
        json_decode.field([]const u8, "name", json_decode.string),
    ));

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse([][]const u8, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Missing field \"name\" at \"hobbies[0]\"");
}

test "parse escapes quotes and backslashes in field names and paths" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "a\"b": {} }
    ;
    const decoder = json_decode.path(bool, &.{
        .{ .name = "a\"b" },
        .{ .name = "c\\d" },
    }, json_decode.bool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx,
        \\Missing field "c\\d" at "a\"b"
    );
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
        .count = json_decode.field(u32, "count", json_decode.uint(u32)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Expected unsigned integer, got negative integer -1 at \"count\"");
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
        .samples = json_decode.field([]f32, "samples", json_decode.array(f32, json_decode.float(f32))),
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
        .name = json_decode.at([]const u8, 0, json_decode.string),
        .age = json_decode.at(u8, 1, json_decode.uint(u8)),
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
        .age = json_decode.at(u8, 1, json_decode.uint(u8)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Index out of bounds 1");
}

test "parse decodes a present element with atOptional" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const decoder = json_decode.atOptional(bool, 1, json_decode.bool);
    var ctx: json_decode.Context = .init("[true, false]");
    const output = try json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(false, output);
    try expectErrorMessage(&ctx, "");
}

test "parse returns null for an out-of-bounds optional index" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const decoder = json_decode.atOptional(bool, 1, json_decode.bool);
    var ctx: json_decode.Context = .init("[true]");
    const output = try json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(null, output);
    try expectErrorMessage(&ctx, "");
}

test "parse returns null for a null element with atOptional" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const decoder = json_decode.atOptional(bool, 0, json_decode.bool);
    var ctx: json_decode.Context = .init("[null]");
    const output = try json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(null, output);
    try expectErrorMessage(&ctx, "");
}

test "parse reports the full path of an invalid optional array element" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "flags": [true, 1] }
    ;
    const decoder = json_decode.field(?bool, "flags", json_decode.atOptional(bool, 1, json_decode.bool));
    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Expected bool, got integer at \"flags[1]\"");
}

test "parse rejects an optional index on an object" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const decoder = json_decode.atOptional(bool, 0, json_decode.bool);
    var ctx: json_decode.Context = .init("{}");
    const output = json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Attempted to access an object with an index key");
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
        .active = json_decode.field(bool, "active", json_decode.bool),
    });
    const decoder = comptime json_decode.object(Output, .{
        .users = json_decode.field([]User, "users", json_decode.array(User, user_decoder)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Expected bool, got string at \"users[1].active\"");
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
        .active = json_decode.optionalField(bool, "active", json_decode.bool),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(false, output.active);
    try expectErrorMessage(&ctx, "");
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
        .active = json_decode.optionalField(bool, "active", json_decode.bool),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(null, output.active);
    try expectErrorMessage(&ctx, "");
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
        .active = json_decode.optionalField(bool, "active", json_decode.bool),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Expected bool, got null at \"active\"");
}

test "parse follows a required path through an array of objects" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": [{ "name": "Ada" }, { "name": "Grace" }] }
    ;

    const Output: type = struct {
        name: []const u8,
    };

    const decoder = json_decode.object(Output, .{
        .name = json_decode.path([]const u8, &.{
            .{ .name = "users" },
            .{ .index = 1 },
            .{ .name = "name" },
        }, json_decode.string),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqualStrings("Grace", output.name);
    try expectErrorMessage(&ctx, "");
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
            .age = json_decode.path(
                u8,
                &.{
                    .{ .name = "user" },
                    .{ .name = "details" },
                    .{ .name = "age" },
                },
                json_decode.uint(u8),
            ),
        });
    };

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, Output.decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Expected integer, got bool at \"user.details.age\"");
}

test "parse expects a root array for a required path starting with an index" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input = "false";
    const decoder = json_decode.path(bool, &.{.{ .index = 0 }}, json_decode.bool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Invalid JSON value, expecting array with index 0, got bool");
}

test "parse reports the expected index when a field holds a scalar" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": false }
    ;
    const decoder = json_decode.path(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
    }, json_decode.bool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Invalid JSON value, expecting array with index 0, got bool at \"users\"");
}

test "parse rejects an index applied to an object" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": {} }
    ;
    const decoder = json_decode.path(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
    }, json_decode.bool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Attempted to access an object with an index key at \"users\"");
}

test "parse follows an optional path through an array of objects" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": [{ "age": 36 }, { "age": 42 }] }
    ;

    const Output: type = struct {
        age: ?u8,
    };

    const decoder = json_decode.object(Output, .{
        .age = json_decode.pathOptional(u8, &.{
            .{ .name = "users" },
            .{ .index = 1 },
            .{ .name = "age" },
        }, json_decode.uint(u8)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(42, output.age);
    try expectErrorMessage(&ctx, "");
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
        .age = json_decode.pathOptional(u8, &.{
            .{ .name = "users" },
            .{ .index = 0 },
            .{ .name = "age" },
        }, json_decode.uint(u8)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectEqual(null, output.age);
    try expectErrorMessage(&ctx, "");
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
            .age = json_decode.pathOptional(
                u8,
                &.{
                    .{ .name = "user" },
                    .{ .name = "details" },
                    .{ .name = "age" },
                },
                json_decode.uint(u8),
            ),
        });
    };

    var ctx: json_decode.Context = .init(input);
    const output = try json_decode.parse(Output, arena.allocator(), &ctx, Output.decoder);

    try std.testing.expectEqual(null, output.age);
    try expectErrorMessage(&ctx, "");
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
        .age = json_decode.pathOptional(u8, &.{
            .{ .name = "user" },
            .{ .name = "age" },
        }, json_decode.uint(u8)),
    });

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Expected integer, got string at \"user.age\"");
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
            .age = json_decode.pathOptional(
                u8,
                &.{
                    .{ .name = "user" },
                    .{ .name = "details" },
                    .{ .name = "age" },
                },
                json_decode.uint(u8),
            ),
            .id = json_decode.field(
                u32,
                "id",
                json_decode.uint(u32),
            ),
        });
    };

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(Output, arena.allocator(), &ctx, Output.decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Expected integer, got bool at \"id\"");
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
            .age = json_decode.pathOptional(u8, &.{
                .{ .name = "details" },
                .{ .name = "age" },
            }, json_decode.uint(u8)),
            .id = json_decode.field(u32, "id", json_decode.uint(u32)),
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

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Expected integer, got bool at \"user.id\"");
}

test "parse expects a root array for an optional path starting with an index" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input = "false";
    const decoder = json_decode.pathOptional(bool, &.{.{ .index = 0 }}, json_decode.bool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Invalid JSON value, expecting array with index 0, got bool");
}

test "parse reports the expected key when an array element is a scalar" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": [false] }
    ;
    const decoder = json_decode.pathOptional(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
        .{ .name = "active" },
    }, json_decode.bool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Invalid JSON value, expecting object with key \"active\", got bool at \"users[0]\"");
}

test "parse rejects a named key applied to an array" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const input =
        \\{ "users": [[]] }
    ;
    const decoder = json_decode.pathOptional(bool, &.{
        .{ .name = "users" },
        .{ .index = 0 },
        .{ .name = "active" },
    }, json_decode.bool);

    var ctx: json_decode.Context = .init(input);
    const output = json_decode.parse(?bool, arena.allocator(), &ctx, decoder);

    try std.testing.expectError(error.DecodeFailure, output);
    try expectErrorMessage(&ctx, "Attempted to access an array with a named key at \"users[0]\"");
}
