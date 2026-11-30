const std = @import("std");
const common = @import("../common/common.zig");
const mmio = @import("../common/mmio.zig");
const CommandEncoder = @import("command_encoder.zig").CommandEncoder;

pub const Renderer = struct {
    const Command = struct {
        const Kind = enum {
            fill,
            sprite,
            tiles,
        };

        x: u10,
        y: u10,
        height: u10,

        stride_info: union {
            raw: u8,
            sprite: struct {
                row_word_stride: u8,
                row_bit_stride: u5,
            },
            tiles: u8,
        },

        raw: CommandEncoder.Command,
    };

    const BUCKET_HEIGHT = 32;
    const BUCKET_COUNT = common.HEIGHT / BUCKET_HEIGHT;

    allocator: std.mem.Allocator,

    commands: std.ArrayList(Command),
    buckets: [BUCKET_COUNT]std.ArrayList(u16),

    pub fn initializePalette() void {
        // TODO: better
        mmio.writeCram(0, common.Rgba.initPremultiplied(0xff, 0x00, 0xff, 0xff).toRawBits());
        mmio.writeCram(1, common.Rgba.initPremultiplied(0x00, 0x00, 0x00, 0x00).toRawBits());
        mmio.writeCram(2, common.Rgba.initPremultiplied(0xff, 0xff, 0xff, 0xff).toRawBits());
        mmio.writeCram(3, common.Rgba.initPremultiplied(0xff, 0x00, 0x00, 0xff).toRawBits());
        mmio.writeCram(4, common.Rgba.initPremultiplied(0x00, 0xff, 0x00, 0xff).toRawBits());
        mmio.writeCram(5, common.Rgba.initPremultiplied(0x00, 0x00, 0xff, 0xff).toRawBits());
    }

    pub fn init(allocator: std.mem.Allocator) !Renderer {
        var self: Renderer = undefined;
        self.allocator = allocator;
        self.commands = try std.ArrayList(Command).initCapacity(allocator, 16);
        for (self.buckets[0..]) |*bucket| {
            bucket.* = try std.ArrayList(u16).initCapacity(allocator, 16);
        }

        return self;
    }

    pub fn deinit(self: *Renderer) void {
        self.commands.deinit(self.allocator);
        for (self.buckets[0..]) |*bucket| {
            bucket.deinit(self.allocator);
        }
    }

    pub fn clear(self: *Renderer) void {
        self.commands.clearRetainingCapacity();
        for (self.buckets[0..]) |*bucket| {
            bucket.clearRetainingCapacity();
        }
    }

    fn encodeCommand(encoder: *CommandEncoder, line: u10, cmd: *const Command) void {
        if (line < cmd.y or line >= cmd.y + cmd.height) {
            return;
        }
        const rel_y = line - cmd.y;

        switch (cmd.raw.kind) {
            .span => {
                var raw = cmd.raw;
                const bit_offset = @as(u10, @intCast(raw.payload.span.ram_bit_offset)) + cmd.stride_info.sprite.row_bit_stride * rel_y;
                raw.payload.span.ram_word_addr += cmd.stride_info.sprite.row_word_stride * rel_y + (bit_offset >> 5);
                raw.payload.span.ram_bit_offset = @truncate(bit_offset);
                encoder.writeCommand(raw);
            },
            .tiles => {
                var raw = cmd.raw;
                raw.payload.tiles.tileset_ram_addr += cmd.stride_info.tiles * rel_y;
                encoder.writeCommand(raw);
            },
            else => encoder.writeCommand(cmd.raw),
        }
    }

    fn getBucketIndex(line: u10) usize {
        return @as(usize, @intCast(line)) / BUCKET_HEIGHT;
    }

    pub fn renderLine(self: *Renderer, encoder: *CommandEncoder, line: u10) void {
        const bucket = &self.buckets[getBucketIndex(line)];
        for (bucket.items) |cmd_index| {
            const cmd = &self.commands.items[cmd_index];
            encodeCommand(encoder, line, cmd);
        }
    }

    fn addLastCommandToBuckets(self: *Renderer) !void {
        const index: u16 = @intCast(self.commands.items.len - 1);
        const cmd = self.commands.items[index];
        const first = getBucketIndex(cmd.y);
        const last = getBucketIndex(cmd.y + cmd.height);
        for (first..last + 1) |i| {
            try self.buckets[i].append(self.allocator, index);
        }
    }

    pub fn cmdFill(self: *Renderer, x: u10, y: u10, width: u10, height: u10, color: common.Rgba) !void {
        try self.commands.append(self.allocator, .{
            .x = x,
            .y = y,
            .height = height,
            .stride_info = .{ .raw = 0 },
            .raw = .fill(x, x + width, color.toRawBits()),
        });
        try self.addLastCommandToBuckets();
    }

    pub fn cmdSprite(self: *Renderer, x: u10, y: u10, width: u10, height: u10, ram_addr: [*]const u8, ram_bits_log2: u2, row_stride: u8, cram_addr_offset: mmio.CramAddr) !void {
        const ram_addr_raw: mmio.PpuRamAddr = @intCast(@intFromPtr(ram_addr));
        try self.commands.append(self.allocator, .{
            .x = x,
            .y = y,
            .height = height,
            .stride_info = .{ .sprite = .{ .row_word_stride = row_stride >> 2, .row_bit_stride = @intCast((row_stride & 0x3) * 8) } },
            .raw = .span(x, width, @intCast(ram_addr_raw >> 2), ram_bits_log2, @intCast((ram_addr_raw & 0x3) * 8), cram_addr_offset),
        });
        try self.addLastCommandToBuckets();
    }

    pub fn cmdTiles(self: *Renderer, x: u10, y: u10, height: u10, tilemap_ram_word_addr: [*]align(4) const u8, tile_count: u8, tileset_ram_addr: [*]const u8, tile_width_log2: u3, tile_row_stride: u8, tile_stride_word_log2: u3, ram_bits_log2: u2, cram_addr_offset: mmio.CramAddr) !void {
        try self.commands.append(self.allocator, .{
            .x = x,
            .y = y,
            .height = height,
            .stride_info = .{ .tiles = tile_row_stride },
            .raw = .tiles(x, @intCast(@intFromPtr(tilemap_ram_word_addr) >> 2), tile_count, @intCast(@intFromPtr(tileset_ram_addr)), tile_width_log2, tile_stride_word_log2, ram_bits_log2, cram_addr_offset),
        });
        try self.addLastCommandToBuckets();
    }
};
