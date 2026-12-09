const std = @import("std");
const common = @import("../common/mod.zig");
const Rect = common.Rect;
const mmio = common.mmio;
const Rgba = common.Rgba;
const ppu = @import("../ppu/mod.zig");

const Renderer = @This();

const Command = struct {
    const Kind = enum {
        fill,
        sprite,
        tiles,
    };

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

    raw: ppu.CommandEncoder.Command,
};

const BUCKET_COUNT = 16;

allocator: std.mem.Allocator,

rect: Rect(u16),

commands: std.ArrayList(Command),
buckets: [BUCKET_COUNT]std.ArrayList(u16),

pub fn initializePalette() void {
    // TODO: better
    mmio.writeCram(0, Rgba.initPremultiplied(0xff, 0x00, 0xff, 0xff).toRawBits());
    mmio.writeCram(1, Rgba.initPremultiplied(0x00, 0x00, 0x00, 0x00).toRawBits());
    mmio.writeCram(2, Rgba.initPremultiplied(0xff, 0xff, 0xff, 0xff).toRawBits());
    mmio.writeCram(3, Rgba.initPremultiplied(0xff, 0x00, 0x00, 0xff).toRawBits());
    mmio.writeCram(4, Rgba.initPremultiplied(0x00, 0xff, 0x00, 0xff).toRawBits());
    mmio.writeCram(5, Rgba.initPremultiplied(0x00, 0x00, 0xff, 0xff).toRawBits());
}

pub fn init(allocator: std.mem.Allocator, rect: Rect(u16)) !Renderer {
    var self: Renderer = undefined;
    self.allocator = allocator;
    self.rect = rect;
    self.commands = try std.ArrayList(Command).initCapacity(allocator, 16);
    for (0..BUCKET_COUNT) |i| {
        self.buckets[i] = try std.ArrayList(u16).initCapacity(allocator, 4);
    }

    return self;
}

pub fn deinit(self: *Renderer) void {
    self.commands.deinit(self.allocator);
    for (self.buckets[0..]) |*bucket| {
        bucket.deinit(self.allocator);
    }
    self.* = undefined;
}

pub fn clear(self: *Renderer) void {
    self.commands.clearRetainingCapacity();
    for (self.buckets[0..]) |*bucket| {
        bucket.clearRetainingCapacity();
    }
}

fn getBucketHeight(self: *const Renderer) u16 {
    return std.math.divCeil(u16, self.rect.height, BUCKET_COUNT) catch unreachable;
}

fn getBucketIndex(self: *const Renderer, line: u16) usize {
    return line / self.getBucketHeight();
}

pub fn updateRect(self: *Renderer, rect: Rect(u16)) void {
    self.rect = rect;
}

fn encodeCommand(encoder: *ppu.CommandEncoder, y: u10, cmd: *const Command) void {
    if (y < cmd.y or y >= cmd.y + cmd.height) {
        return;
    }
    const rel_y = y - cmd.y;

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

pub fn renderLine(self: *Renderer, encoder: *ppu.CommandEncoder, y: u10) void {
    if (y < self.rect.y or y >= self.rect.y + self.rect.height) return;

    const line = y - self.rect.y;
    const bucket = &self.buckets[self.getBucketIndex(line)];
    for (bucket.items) |cmd_index| {
        const cmd = &self.commands.items[cmd_index];
        encodeCommand(encoder, y, cmd);
    }
}

fn addLastCommandToBuckets(self: *Renderer, line: u10) !void {
    const index: u16 = @intCast(self.commands.items.len - 1);
    const cmd = self.commands.items[index];
    const first = self.getBucketIndex(line);
    const last = self.getBucketIndex(line + cmd.height);
    for (first..last + 1) |i| {
        try self.buckets[i].append(self.allocator, index);
    }
}

fn putCommandInBounds(self: *const Renderer, y: u10, height: u10) !u10 {
    if (y >= self.rect.height) return error.OutOfBounds;
    return @min(height, @as(u10, @intCast(self.rect.height - y)));
}

pub fn cmdFill(
    self: *Renderer,
    x: u10,
    y: u10,
    width: u10,
    height: u10,
    color: Rgba,
) !void {
    const clamped_height = self.putCommandInBounds(y, height) catch return;

    const global_x = self.rect.x + x;
    try self.commands.append(self.allocator, .{
        .y = @intCast(self.rect.y + y),
        .height = clamped_height,
        .stride_info = .{ .raw = 0 },
        .raw = .fill(@intCast(global_x), @intCast(global_x + width), color.toRawBits()),
    });
    try self.addLastCommandToBuckets(y);
}

pub fn cmdSprite(
    self: *Renderer,
    x: u10,
    y: u10,
    width: u10,
    height: u10,
    ram_addr: [*]const u8,
    ram_bits_log2: u2,
    row_stride: u8,
    cram_addr_offset: mmio.CramAddr,
) !void {
    const clamped_height = self.putCommandInBounds(y, height) catch return;

    const ram_addr_raw: mmio.PpuRamAddr = @intCast(@intFromPtr(ram_addr));
    try self.commands.append(self.allocator, .{
        .y = @intCast(self.rect.y + y),
        .height = clamped_height,
        .stride_info = .{ .sprite = .{ .row_word_stride = row_stride >> 2, .row_bit_stride = @intCast((row_stride & 0x3) * 8) } },
        .raw = .span(@intCast(self.rect.x + x), width, @intCast(ram_addr_raw >> 2), ram_bits_log2, @intCast((ram_addr_raw & 0x3) * 8), cram_addr_offset),
    });
    try self.addLastCommandToBuckets(y);
}

pub fn cmdTiles(
    self: *Renderer,
    x: u10,
    y: u10,
    height: u10,
    tilemap_ram_word_addr: [*]align(4) const u8,
    tile_count: u8,
    tileset_ram_addr: [*]const u8,
    tile_width_log2: u3,
    tile_row_stride: u8,
    tile_stride_word_log2: u3,
    ram_bits_log2: u2,
    cram_addr_offset: mmio.CramAddr,
) !void {
    const clamped_height = self.putCommandInBounds(y, height) catch return;

    try self.commands.append(self.allocator, .{
        .y = @intCast(self.rect.y + y),
        .height = clamped_height,
        .stride_info = .{ .tiles = tile_row_stride },
        .raw = .tiles(@intCast(self.rect.x + x), @intCast(@intFromPtr(tilemap_ram_word_addr) >> 2), tile_count, @intCast(@intFromPtr(tileset_ram_addr)), tile_width_log2, tile_stride_word_log2, ram_bits_log2, cram_addr_offset),
    });
    try self.addLastCommandToBuckets(y);
}
