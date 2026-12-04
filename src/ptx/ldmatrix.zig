const ptx = @import("../ptx.zig");

pub const Count = enum {
    x1,
    x2,
    x4,
};

pub fn Result(comptime count: Count) type {
    return switch (count) {
        .x1 => [1]u32,
        .x2 => [2]u32,
        .x4 => [4]u32,
    };
}

pub fn load(
    comptime count: Count,
    comptime trans: bool,
    smem_addr: u32,
) Result(count) {
    ptx.requireSm(75);
    const trans_str = if (trans) ".trans" else "";
    switch (count) {
        .x1 => {
            var r0: u32 = undefined;
            asm volatile ("ldmatrix.sync.aligned.m8n8.x1" ++ trans_str ++ ".shared.b16 {%[r0]}, [%[addr]];"
                : [r0] "=r" (r0),
                : [addr] "r" (smem_addr),
                : .{ .memory = true }
            );
            return .{r0};
        },
        .x2 => {
            var r0: u32 = undefined;
            var r1: u32 = undefined;
            asm volatile ("ldmatrix.sync.aligned.m8n8.x2" ++ trans_str ++ ".shared.b16 {%[r0], %[r1]}, [%[addr]];"
                : [r0] "=r" (r0),
                  [r1] "=r" (r1),
                : [addr] "r" (smem_addr),
                : .{ .memory = true }
            );
            return .{ r0, r1 };
        },
        .x4 => {
            var r0: u32 = undefined;
            var r1: u32 = undefined;
            var r2: u32 = undefined;
            var r3: u32 = undefined;
            asm volatile ("ldmatrix.sync.aligned.m8n8.x4" ++ trans_str ++ ".shared.b16 {%[r0], %[r1], %[r2], %[r3]}, [%[addr]];"
                : [r0] "=r" (r0),
                  [r1] "=r" (r1),
                  [r2] "=r" (r2),
                  [r3] "=r" (r3),
                : [addr] "r" (smem_addr),
                : .{ .memory = true }
            );
            return .{ r0, r1, r2, r3 };
        },
    }
}
