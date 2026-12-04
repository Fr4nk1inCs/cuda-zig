const ptx = @import("../ptx.zig");

pub const ElemType = enum {
    f16,
    bf16,

    fn ptxTag(comptime self: ElemType) []const u8 {
        return switch (self) {
            .f16 => "f16",
            .bf16 => "bf16",
        };
    }
};

pub fn m16n8k16(
    comptime a_type: ElemType,
    comptime b_type: ElemType,
    a: [4]u32,
    b: [2]u32,
    c: [4]f32,
) [4]f32 {
    ptx.requireSm(80);
    if (a_type != b_type) {
        @compileError("mma.m16n8k16 requires a_type == b_type on Ampere (.f16.f16 or .bf16.bf16)");
    }
    const inst = comptime "mma.sync.aligned.m16n8k16.row.col.f32." ++ a_type.ptxTag() ++ "." ++ b_type.ptxTag() ++ ".f32" ++
        " {%[d0], %[d1], %[d2], %[d3]}, {%[a0], %[a1], %[a2], %[a3]}, {%[b0], %[b1]}, {%[c0], %[c1], %[c2], %[c3]};";
    var d0: f32 = undefined;
    var d1: f32 = undefined;
    var d2: f32 = undefined;
    var d3: f32 = undefined;
    asm volatile (inst
        : [d0] "=f" (d0),
          [d1] "=f" (d1),
          [d2] "=f" (d2),
          [d3] "=f" (d3),
        : [a0] "r" (a[0]),
          [a1] "r" (a[1]),
          [a2] "r" (a[2]),
          [a3] "r" (a[3]),
          [b0] "r" (b[0]),
          [b1] "r" (b[1]),
          [c0] "f" (c[0]),
          [c1] "f" (c[1]),
          [c2] "f" (c[2]),
          [c3] "f" (c[3]),
    );
    return .{ d0, d1, d2, d3 };
}
