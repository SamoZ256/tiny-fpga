const common = @import("../../common/mod.zig");
const SlotMapHandle = common.SlotMapHandle;
const SlotMap = common.SlotMap;
const Process = @import("Process.zig");

const ProcessManager = @This();

const Processes = SlotMap(Process, 16);

processes: Processes,

pub fn init() ProcessManager {
    var self: ProcessManager = undefined;
    self.processes = Processes.init();

    return self;
}

pub fn deinit(self: *ProcessManager) void {
    var it = self.processes.iterator();
    while (it.next()) |entry| {
        entry.value.deinit();
    }
    self.* = undefined;
}

pub fn createProcess(self: *ProcessManager) !Process.Id {
    return self.processes.insert(.{});
}

pub fn killProcess(self: *ProcessManager, id: Process.Id) !void {
    var process = try self.processes.remove(id);
    process.deinit();
}

pub fn processExists(self: *const ProcessManager, id: Process.Id) bool {
    _ = self.processes.getConst(id) catch return false;
    return true;
}

pub fn getProcess(self: *const ProcessManager, id: Process.Id) !*const Process {
    return try self.processes.getConst(id);
}
