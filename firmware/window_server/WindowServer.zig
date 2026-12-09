const std = @import("std");
const common = @import("../common/mod.zig");
const SlotMapHandle = common.SlotMapHandle;
const SlotMap = common.SlotMap;
const Kernel = @import("../kernel/Kernel.zig");
const screen = @import("../ppu/mod.zig").screen;
const Renderer = @import("Renderer.zig");
const Window = @import("Window.zig");

const WindowServer = @This();

const Windows = SlotMap(Window, 8);

allocator: std.mem.Allocator,

kernel: *Kernel,
windows: Windows,

pub fn init(allocator: std.mem.Allocator, kernel: *Kernel) WindowServer {
    return .{
        .allocator = allocator,
        .kernel = kernel,
        .windows = Windows.init(),
    };
}

pub fn deinit(self: *WindowServer) void {
    var it = self.windows.iterator();
    while (it.next()) |entry| {
        entry.value.deinit();
    }
    self.* = undefined;
}

pub fn createWindow(self: *WindowServer, pid: Kernel.Pid, width: u16, height: u16, decoration: Window.Decoration) !Window.Id {
    if (width > screen.WIDTH or height > screen.HEIGHT) return error.InvalidDimensions;
    if (!self.kernel.processExists(pid)) return error.ProcessDoesNotExist;

    // Find the window with the highest Z index
    var last: ?Window.Id = null;
    var it = self.windows.iteratorConst();
    if (it.next()) |entry| {
        last = entry.handle;
        while ((try self.windows.getConst(last orelse unreachable)).next) |next| {
            last = next;
        }
    }

    // Create the new window
    const id = try self.windows.insert(try Window.init(
        self.allocator,
        pid,
        .{
            // TODO: don't hardcode to center
            .x = (screen.WIDTH - width) / 2,
            .y = (screen.HEIGHT - height) / 2,
            .width = width,
            .height = height,
        },
        decoration,
    ));

    if (last) |last_| {
        var last_window = try self.windows.get(last_);
        last_window.next = id;
    }

    return id;
}

pub fn destroyWindow(self: *WindowServer, id: Window.Id) !void {
    var window = try self.windows.remove(id);
    window.deinit();
}

pub fn swapZIndices(self: *WindowServer, id1: Window.Id, id2: Window.Id) !void {
    const window1 = try self.windows.get(id1);
    const window2 = try self.windows.get(id2);
    common.swap(?Window.Id, window1.prev, window2.prev);
    common.swap(?Window.Id, window1.next, window2.next);
}

pub fn getWindowRenderer(self: *WindowServer, pid: Kernel.Pid, id: Window.Id) !*Renderer {
    const window = try self.windows.get(id);
    if (!pid.equals(window.pid)) return error.NotAllowed;
    return &window.renderer;
}

pub fn getFirstWindow(self: *WindowServer) ?*Window {
    var it = self.windows.iterator();
    if (it.next()) |entry| {
        return entry.value;
    }

    return null;
}

pub fn nextWindow(self: *WindowServer, crnt: *Window) !?*Window {
    const next = crnt.next orelse return null;
    return try self.windows.get(next);
}
