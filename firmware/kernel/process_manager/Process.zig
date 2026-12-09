const SlotMapHandle = @import("../../common/mod.zig").SlotMapHandle;

const Process = @This();

pub const Id = SlotMapHandle;

// TODO

pub fn deinit(self: *Process) void {
    // TODO
    self.* = undefined;
}
