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

    const BUCKET_COUNT = 8;

    allocator: std.mem.Allocator,

    width: u10,
    height: u10,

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

    pub fn init(allocator: std.mem.Allocator, width: u10, height: u10) !Renderer {
        var self: Renderer = undefined;
        self.allocator = allocator;
        self.width = width;
        self.height = height;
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

    pub fn updateSize(self: *Renderer, width: u10, height: u10) void {
        self.width = width;
        self.height = height;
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
                const bit_offset = @as(u10, @intCast(raw.payload.span.vram_bit_offset)) + cmd.stride_info.sprite.row_bit_stride * rel_y;
                raw.payload.span.vram_word_addr += cmd.stride_info.sprite.row_word_stride * rel_y + bit_offset >> 5;
                raw.payload.span.vram_bit_offset = @intCast(bit_offset);
                encoder.writeCommand(raw);
            },
            .tiles => {
                var raw = cmd.raw;
                raw.payload.tiles.tileset_vram_addr += cmd.stride_info.tiles * rel_y;
                encoder.writeCommand(raw);
            },
            else => encoder.writeCommand(cmd.raw),
        }
    }

    pub fn renderLine(self: *Renderer, encoder: *CommandEncoder, line: u10) void {
        const bucket = &self.buckets[@as(u16, @intCast(line)) * BUCKET_COUNT / self.height];
        for (bucket.items) |cmd_index| {
            const cmd = &self.commands.items[cmd_index];
            encodeCommand(encoder, line, cmd);
        }
    }

    fn addLastCommandToBuckets(self: *Renderer) !void {
        const index: u16 = @intCast(self.commands.items.len - 1);
        const cmd = self.commands.items[index];
        const begin = @as(u16, @intCast(cmd.y)) * BUCKET_COUNT / self.height;
        const end = ((@as(u16, @intCast(cmd.y)) + cmd.height) * BUCKET_COUNT + self.height - 1) / self.height;
        for (begin..end) |i| {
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

    pub fn cmdSprite(self: *Renderer, x: u10, y: u10, width: u10, height: u10, vram_addr: mmio.VramAddr, vram_bits_log2: u2, row_stride: u8, cram_addr_offset: mmio.CramAddr) !void {
        try self.commands.append(self.allocator, .{
            .x = x,
            .y = y,
            .height = height,
            .stride_info = .{ .sprite = .{ .row_word_stride = row_stride >> 2, .row_bit_stride = @intCast((row_stride & 0x3) * 8) } },
            .raw = .span(x, width, @intCast(vram_addr >> 2), vram_bits_log2, @intCast((vram_addr & 0x3) * 8), cram_addr_offset),
        });
        try self.addLastCommandToBuckets();
    }

    pub fn cmdTiles(self: *Renderer, x: u10, y: u10, height: u10, tilemap_vram_word_addr: mmio.VramWordAddr, tile_count: u8, tileset_vram_addr: mmio.VramAddr, tile_width_log2: u3, tile_row_stride: u8, tile_stride_word_log2: u3, vram_bits_log2: u2, cram_addr_offset: mmio.CramAddr) !void {
        try self.commands.append(self.allocator, .{
            .x = x,
            .y = y,
            .height = height,
            .stride_info = .{ .tiles = tile_row_stride },
            .raw = .tiles(x, tilemap_vram_word_addr, tile_count, tileset_vram_addr, tile_width_log2, tile_stride_word_log2, vram_bits_log2, cram_addr_offset),
        });
        try self.addLastCommandToBuckets();
    }
};
