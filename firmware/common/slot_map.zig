const std = @import("std");

pub const Handle = struct {
    index: usize,
    generation: u32,

    pub fn equals(self: Handle, other: Handle) bool {
        return self.index == other.index and self.generation == other.generation;
    }
};

pub fn SlotMap(comptime T: type, comptime capacity: usize) type {
    return struct {
        const Self = @This();

        const Slot = struct {
            value: ?T,
            generation: u32,
            next_free: ?usize,
        };

        slots: [capacity]Slot,
        free_head: ?usize,

        pub fn init() Self {
            var self: Self = undefined;
            for (0..capacity) |i| {
                self.slots[i] = .{
                    .value = null,
                    .generation = 0,
                    .next_free = if (i < capacity - 1) i + 1 else null,
                };
            }
            self.free_head = 0;

            return self;
        }

        pub fn insert(self: *Self, value: T) !Handle {
            const index = self.free_head orelse return error.OutOfMemory;
            const slot = &self.slots[index];
            slot.value = value;
            slot.generation += 1;
            self.free_head = slot.next_free;

            return .{ .index = index, .generation = slot.generation };
        }

        fn verifyHandle(self: *const Self, handle: Handle) !void {
            if (handle.index >= capacity) return error.InvalidHandle;
            if (handle.generation != self.slots[handle.index].generation) return error.InvalidHandle;
        }

        pub fn remove(self: *Self, handle: Handle) !T {
            try self.verifyHandle(handle);

            const slot = &self.slots[handle.index];
            const value = slot.value orelse return error.InvalidHandle;
            slot.value = null;
            slot.next_free = self.free_head;
            slot.generation += 1;
            self.free_head = handle.index;

            return value;
        }

        pub fn get(self: *Self, handle: Handle) !*T {
            try self.verifyHandle(handle);

            const slot = &self.slots[handle.index];
            const value = &(slot.value orelse return error.InvalidHandle);
            return value;
        }

        pub fn getConst(self: *const Self, handle: Handle) !*const T {
            try self.verifyHandle(handle);

            const slot = &self.slots[handle.index];
            const value = &(slot.value orelse return error.InvalidHandle);
            return value;
        }

        pub const Entry = struct {
            handle: Handle,
            value: *T,
        };

        pub const ConstEntry = struct {
            handle: Handle,
            value: *const T,
        };

        pub const Iterator = struct {
            map: *Self,
            index: usize,

            pub fn next(self: *Iterator) ?Entry {
                for (self.index..capacity) |i| {
                    const slot = &self.map.slots[i];
                    if (slot.value) |*value| {
                        self.index = i + 1;
                        return .{
                            .handle = .{
                                .index = i,
                                .generation = slot.generation,
                            },
                            .value = value,
                        };
                    }
                }

                return null;
            }
        };

        pub const ConstIterator = struct {
            map: *const Self,
            index: usize,

            pub fn next(self: *ConstIterator) ?ConstEntry {
                for (self.index..capacity) |i| {
                    const slot = &self.map.slots[i];
                    if (slot.value) |*value| {
                        self.index = i + 1;
                        return .{
                            .handle = .{
                                .index = i,
                                .generation = slot.generation,
                            },
                            .value = value,
                        };
                    }
                }

                return null;
            }
        };

        pub fn iterator(self: *Self) Iterator {
            return .{ .map = self, .index = 0 };
        }

        pub fn iteratorConst(self: *const Self) ConstIterator {
            return .{ .map = self, .index = 0 };
        }
    };
}
