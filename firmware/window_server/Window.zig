const std = @import("std");
const Rect = @import("../common/mod.zig").Rect;
const SlotMapHandle = @import("../common/mod.zig").SlotMapHandle;
const Kernel = @import("../kernel/Kernel.zig");
const Renderer = @import("Renderer.zig");

const Window = @This();

pub const Id = SlotMapHandle;

pub const Decoration = packed struct {
    border: bool,
    title_bar: bool,
    background: bool,
};

pid: Kernel.Pid,
renderer: Renderer,
decoration: Decoration,
prev: ?Id = null,
next: ?Id = null,

pub fn init(allocator: std.mem.Allocator, pid: Kernel.Pid, rect: Rect(u16), decoration: Decoration) !Window {
    return .{
        .pid = pid,
        .renderer = try Renderer.init(allocator, rect),
        .decoration = decoration,
    };
}

pub fn deinit(self: *Window) void {
    self.renderer.deinit();
    self.* = undefined;
}
