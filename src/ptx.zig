const builtin = @import("builtin");
const std = @import("std");

pub const cp_async = @import("ptx/cp_async.zig");
pub const ldmatrix = @import("ptx/ldmatrix.zig");
pub const mma = @import("ptx/mma.zig");

pub const sm_version: u32 = blk: {
    const name = builtin.cpu.model.name;
    if (!std.mem.startsWith(u8, name, "sm_")) {
        @compileError("unsupported nvptx CPU model: " ++ name);
    }
    var ver: u32 = 0;
    for (name["sm_".len..]) |ch| {
        if (ch < '0' or ch > '9') break;
        ver = ver * 10 + (ch - '0');
    }
    break :blk ver;
};

pub fn requireSm(comptime min_sm: u32) void {
    if (sm_version < min_sm) {
        @compileError(std.fmt.comptimePrint(
            "PTX instruction requires sm_{d}+, but target is {s}",
            .{ min_sm, builtin.cpu.model.name },
        ));
    }
}

pub fn tidX() u32 {
    return asm ("mov.u32 %[out], %tid.x;"
        : [out] "=r" (-> u32),
    );
}

pub fn tidY() u32 {
    return asm ("mov.u32 %[out], %tid.y;"
        : [out] "=r" (-> u32),
    );
}

pub fn tidZ() u32 {
    return asm ("mov.u32 %[out], %tid.z;"
        : [out] "=r" (-> u32),
    );
}

pub fn ctaIdX() u32 {
    return asm ("mov.u32 %[out], %ctaid.x;"
        : [out] "=r" (-> u32),
    );
}

pub fn ctaIdY() u32 {
    return asm ("mov.u32 %[out], %ctaid.y;"
        : [out] "=r" (-> u32),
    );
}

pub fn ctaIdZ() u32 {
    return asm ("mov.u32 %[out], %ctaid.z;"
        : [out] "=r" (-> u32),
    );
}

pub fn ntidX() u32 {
    return asm ("mov.u32 %[out], %ntid.x;"
        : [out] "=r" (-> u32),
    );
}

pub fn ntidY() u32 {
    return asm ("mov.u32 %[out], %ntid.y;"
        : [out] "=r" (-> u32),
    );
}

pub fn ntidZ() u32 {
    return asm ("mov.u32 %[out], %ntid.z;"
        : [out] "=r" (-> u32),
    );
}

pub fn nctaIdX() u32 {
    return asm ("mov.u32 %[out], %nctaid.x;"
        : [out] "=r" (-> u32),
    );
}

pub fn nctaIdY() u32 {
    return asm ("mov.u32 %[out], %nctaid.y;"
        : [out] "=r" (-> u32),
    );
}

pub fn nctaIdZ() u32 {
    return asm ("mov.u32 %[out], %nctaid.z;"
        : [out] "=r" (-> u32),
    );
}

pub fn laneId() u32 {
    return asm ("mov.u32 %[out], %laneid;"
        : [out] "=r" (-> u32),
    );
}

pub fn warpId() u32 {
    const linear_tid = tidX() + ntidX() * (tidY() + ntidY() * tidZ());
    return linear_tid >> 5;
}

pub fn warpId1D() u32 {
    return tidX() >> 5;
}

pub fn barSync(comptime barrier: u32) void {
    if (barrier >= 16) @compileError("PTX bar.sync barrier ID must be in 0..15");
    const inst = std.fmt.comptimePrint("bar.sync {d};", .{barrier});
    asm volatile (inst ::: .{ .memory = true });
}

pub fn syncWarp(mask: u32) void {
    asm volatile ("bar.warp.sync %[mask];"
        :
        : [mask] "r" (mask),
        : .{ .memory = true }
    );
}

/// Uses `cvta.to.shared.u64` + `@truncate(u32)` as required under `.address_size 64`.
pub fn smemAddr(ptr: *const addrspace(.shared) anyopaque) u32 {
    const generic: *const anyopaque = @addrSpaceCast(ptr);
    const shared_u64 = asm ("cvta.to.shared.u64 %[out], %[in];"
        : [out] "=l" (-> u64),
        : [in] "l" (@intFromPtr(generic)),
    );
    return @truncate(shared_u64);
}
