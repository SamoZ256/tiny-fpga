pub fn writeLed(value: u5) void {
    const ptr = @as(*volatile u32, @ptrFromInt(0x10000000));
    ptr.* = value;
}

pub fn readButtons() u2 {
    const ptr = @as(*volatile u32, @ptrFromInt(0x10000004));
    return @intCast(ptr.*);
}

pub fn readVblank() bool {
    const ptr = @as(*volatile u32, @ptrFromInt(0x10000010));
    return ptr.* != 0; // TODO: remove the comparison
}

pub fn waitForVblank() void {
    while (!readVblank()) {}
}

pub const CmdramAddr = u8;

pub fn readPpuCmdramAddr() CmdramAddr {
    const ptr = @as(*volatile u32, @ptrFromInt(0x10000014));
    return @intCast(ptr.*);
}

pub const PpuRamWordAddr = u12;
pub const PpuRamAddr = u14;

pub const CramAddr = u8;

pub fn writeCram(addr: CramAddr, color: u32) void {
    const ptr = @as(*volatile u32, @ptrFromInt(0x24000000 + @as(u32, @intCast(addr)) * 4));
    ptr.* = color;
}

pub fn writeCmdram(addr: CmdramAddr, cmd: u64) void {
    const ptr = @as(*volatile u64, @ptrFromInt(0x28000000 + @as(u32, @intCast(addr)) * @sizeOf(u64)));
    ptr.* = cmd;
}
