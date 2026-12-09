const std = @import("std");
const common = @import("../common/mod.zig");
const Rgba = common.Rgba;
const mmio = common.mmio;
const Kernel = @import("../kernel/Kernel.zig");
const ppu = @import("../ppu/mod.zig");
const window_server = @import("../window_server/mod.zig");
const Renderer = window_server.Renderer;
const WindowServer = window_server.WindowServer;

const Compositor = @This();

kernel: *Kernel,
window_srv: *WindowServer,

pub fn init(kernel: *Kernel, window_srv: *WindowServer) Compositor {
    Renderer.initializePalette();

    return .{ .kernel = kernel, .window_srv = window_srv };
}

pub fn drawWindows(self: *const Compositor) !void {
    var window = self.window_srv.getFirstWindow();
    while (window) |win| {
        const renderer = &win.renderer;
        renderer.clear();

        // TODO: draw window decoration

        window = try self.window_srv.nextWindow(win);
    }
}

pub fn renderFrame(self: *const Compositor) !void {
    mmio.waitForVblank();

    var command_encoder = ppu.CommandEncoder.init();
    for (0..ppu.screen.HEIGHT) |line| {
        // Background
        // HACK: blue
        command_encoder.writeCommand(ppu.CommandEncoder.Command.fill(0, ppu.screen.WIDTH, Rgba.initPremultiplied(0x20, 0x60, 0xff, 0xff).toRawBits()));

        // Render all windows
        var window = self.window_srv.getFirstWindow();
        while (window) |win| {
            win.renderer.renderLine(&command_encoder, @intCast(line));
            window = try self.window_srv.nextWindow(win);
        }

        // End line
        command_encoder.writeCommand(ppu.CommandEncoder.Command.endLine());
    }
}
