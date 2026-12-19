# json_decode.zig

JSON decoding in Zig with nicer error messages that tell you
exactly what went wrong when decoding. For example: `Expected string, got integer at "hobbies[0].name"`

## Usage Example

```example.zig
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
const person = try json_decode.parse(Person, arena.allocator(), &decode_context, Person.decoder);
try std.testing.expectEqualStrings("Football", person.top_hobby);
```

## Handling Errors

When a decoder returns `error.DecodeFailure`, the `json_decode.Context` contains
the error message and path. JSON syntax errors come directly from `std.json`.

```example.zig
const person = json_decode.parse(Person, arena.allocator(), &decode_context, Person.decoder) catch |err| {
    if (err == error.DecodeFailure) {
        var stderr_writer = std.Io.File.stderr().writer(std.testing.io, &.{});
        try decode_context.printErrorLn(&stderr_writer.interface);
    }
    return err;
};
```

## Usage Notes

* `json_decode.nullable` takes a decoder and makes it work for a field that may be null, *not for a field that may be missing*
* `json_deocde.fieldOptional` , `json_decode.atOptional`, and `json_decode.pathOptional` work for fields that may be missing entirely (not just merely set to `null`)


## Installation

This is public domain software and requires no attribution or credit. Just 
copy-paste `json_decode.zig` into your project and use it.

As of now it is compatible with Zig 0.17.0. Changes made for future
and past versions will be tagged appropriately.

