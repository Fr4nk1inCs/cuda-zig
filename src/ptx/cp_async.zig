const std = @import("std");
const ptx = @import("../ptx.zig");

pub const CacheOp = enum { ca, cg };

pub fn copy16(
    comptime op: CacheOp,
    smem_addr: u32,
    gmem_ptr: *const addrspace(.global) anyopaque,
) void {
    ptx.requireSm(80);
    const inst = switch (op) {
        .ca => "cp.async.ca.shared.global [%[dst]], [%[src]], 16;",
        .cg => "cp.async.cg.shared.global [%[dst]], [%[src]], 16;",
    };
    asm volatile (inst
        :
        : [dst] "r" (smem_addr),
          [src] "l" (@intFromPtr(gmem_ptr)),
        : .{ .memory = true }
    );
}

/// Zero-fills `smem_addr` (`src_size = 0`) when `pred == false`.
pub fn copy16Zfill(
    comptime op: CacheOp,
    smem_addr: u32,
    gmem_ptr: *const addrspace(.global) anyopaque,
    pred: bool,
) void {
    ptx.requireSm(80);
    const src_size: u32 = if (pred) 16 else 0;
    const inst = switch (op) {
        .ca => "cp.async.ca.shared.global [%[dst]], [%[src]], 16, %[sz];",
        .cg => "cp.async.cg.shared.global [%[dst]], [%[src]], 16, %[sz];",
    };
    asm volatile (inst
        :
        : [dst] "r" (smem_addr),
          [src] "l" (@intFromPtr(gmem_ptr)),
          [sz] "r" (src_size),
        : .{ .memory = true }
    );
}

pub fn commitGroup() void {
    ptx.requireSm(80);
    asm volatile ("cp.async.commit_group;" ::: .{ .memory = true });
}

pub fn waitGroup(comptime n: u32) void {
    ptx.requireSm(80);
    const inst = std.fmt.comptimePrint("cp.async.wait_group {d};", .{n});
    asm volatile (inst ::: .{ .memory = true });
}

pub fn waitAll() void {
    waitGroup(0);
}
