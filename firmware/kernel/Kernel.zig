const process_manager = @import("process_manager/mod.zig");
const Process = process_manager.Process;
const ProcessManager = process_manager.ProcessManager;

pub const Pid = Process.Id;

const Kernel = @This();

process_mgr: ProcessManager,

pub fn init() Kernel {
    var self: Kernel = undefined;
    self.process_mgr = ProcessManager.init();

    return self;
}

pub fn deinit(self: *Kernel) void {
    self.process_mgr.deinit();
}

pub fn createProcess(self: *Kernel) !Pid {
    return try self.process_mgr.createProcess();
}

pub fn killProcess(self: *Kernel, id: Process.Id) !void {
    try self.process_mgr.killProcess(id);
}

pub fn processExists(self: *const Kernel, id: Pid) bool {
    return self.process_mgr.processExists(id);
}

pub fn getProcess(self: *const Kernel, id: Pid) !*const Process {
    return try self.process_mgr.getProcess(id);
}
