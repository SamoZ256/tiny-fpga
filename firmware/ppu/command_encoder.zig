const std = @import("std");
const common = @import("../common/common.zig");
const mmio = @import("../common/mmio.zig");

pub const CommandEncoder = struct {
    const Kind = enum(u3) { end_line = 1, fill = 2, span = 3, tiles = 4 };

    pub const Command = packed struct(u64) {
        kind: Kind,
        payload: packed union(u61) {
            raw: u61,
            fill: packed struct(u61) {
                begin_x: u10,
                end_x: u10,
                color: u32,
                reserved: u9 = 0,
            },
            span: packed struct(u61) {
                begin_x: u10,
                len: u10,
                ram_word_addr: mmio.PpuRamWordAddr,
                ram_bits_log2: u2,
                ram_bit_offset: u5,
                cram_addr_offset: u8,
                reserved: u14 = 0,
            },
            tiles: packed struct(u61) {
                begin_x: u10,
                tilemap_ram_word_addr: mmio.PpuRamWordAddr,
                tile_count: u8,
                tileset_ram_addr: mmio.PpuRamAddr,
                tile_width_log2: u3,
                tile_stride_word_log2: u3,
                ram_bits_log2: u2,
                cram_addr_offset: u8,
                reserved: u1 = 0,
            },
        },

        pub fn endLine() Command {
            return .{ .kind = .end_line, .payload = .{ .raw = 0 } };
        }

        pub fn fill(begin_x: u10, end_x: u10, color: u32) Command {
            return .{ .kind = .fill, .payload = .{ .fill = .{
                .begin_x = begin_x,
                .end_x = end_x,
                .color = color,
            } } };
        }

        pub fn span(begin_x: u10, len: u10, ram_word_addr: mmio.PpuRamWordAddr, ram_bits_log2: u2, ram_bit_offset: u5, cram_addr_offset: mmio.CramAddr) Command {
            return .{ .kind = .span, .payload = .{ .span = .{
                .begin_x = begin_x,
                .len = len,
                .ram_word_addr = ram_word_addr,
                .ram_bits_log2 = ram_bits_log2,
                .ram_bit_offset = ram_bit_offset,
                .cram_addr_offset = cram_addr_offset,
            } } };
        }

        pub fn tiles(begin_x: u10, tilemap_ram_word_addr: mmio.PpuRamWordAddr, tile_count: u8, tileset_ram_addr: mmio.PpuRamAddr, tile_width_log2: u3, tile_stride_word_log2: u3, ram_bits_log2: u2, cram_addr_offset: mmio.CramAddr) Command {
            return .{ .kind = .tiles, .payload = .{ .tiles = .{
                .begin_x = begin_x,
                .tilemap_ram_word_addr = tilemap_ram_word_addr,
                .tile_count = tile_count,
                .tileset_ram_addr = tileset_ram_addr,
                .tile_width_log2 = tile_width_log2,
                .tile_stride_word_log2 = tile_stride_word_log2,
                .ram_bits_log2 = ram_bits_log2,
                .cram_addr_offset = cram_addr_offset,
            } } };
        }
    };

    addr: mmio.CmdramAddr,
    last_ppu_addr: mmio.CmdramAddr,

    pub fn init() CommandEncoder {
        return .{ .addr = 0, .last_ppu_addr = getLastPpuAddr() };
    }

    fn getLastPpuAddr() mmio.CmdramAddr {
        if (mmio.readVblank()) {
            return std.math.maxInt(mmio.CmdramAddr);
        }

        return mmio.readPpuCmdramAddr();
    }

    fn waitForPpu(self: *CommandEncoder) void {
        while (self.addr == self.last_ppu_addr) {
            self.last_ppu_addr = getLastPpuAddr();
        }
    }

    pub fn writeCommand(self: *CommandEncoder, cmd: Command) void {
        self.waitForPpu();
        mmio.writeCmdram(self.addr, @bitCast(cmd));
        self.addr +%= 1;
    }
};
