const std = @import("std");

/// XOR swizzle matching CUTLASS `cute::Swizzle<B, M, S>`: `off ^ shiftr(off & yyy_mask, S)`.
pub fn Swizzle(comptime B: u5, comptime M: u5, comptime S: i8) type {
    if (B == 0) {
        return struct {
            pub const bits: u5 = 0;
            pub const base: u5 = M;
            pub const shift: i8 = S;
            pub const bit_mask: u32 = 0;
            pub const yyy_mask: u32 = 0;
            pub const zzz_mask: u32 = 0;

            pub fn apply(offset: u32) u32 {
                return offset;
            }
        };
    }

    const abs_s: usize = @abs(S);
    if (abs_s < B) {
        @compileError("Swizzle requires |S| >= B");
    }
    if (@as(usize, M) + abs_s + @as(usize, B) > 32) {
        @compileError("Swizzle bit range (M + |S| + B) must not exceed 32 bits");
    }

    const pos_s: u5 = if (S > 0) @intCast(S) else 0;
    const neg_s: u5 = if (S < 0) @intCast(abs_s) else 0;

    return struct {
        pub const bits: u5 = B;
        pub const base: u5 = M;
        pub const shift: i8 = S;

        pub const bit_mask: u32 = (@as(u32, 1) << B) - 1;
        pub const yyy_mask: u32 = bit_mask << (M + pos_s);
        pub const zzz_mask: u32 = bit_mask << (M + neg_s);

        pub fn apply(offset: u32) u32 {
            const masked = offset & yyy_mask;
            if (S >= 0) {
                return offset ^ (masked >> pos_s);
            } else {
                return offset ^ (masked << neg_s);
            }
        }
    };
}

test "Swizzle bijection for positive, negative, and zero B" {
    const SPos = Swizzle(3, 3, 3);
    const SNeg = Swizzle(2, 3, -3);
    const SId = Swizzle(0, 16, 16);

    for (0..4096) |i| {
        const x: u32 = @intCast(i);
        try std.testing.expectEqual(x, SPos.apply(SPos.apply(x)));
        try std.testing.expectEqual(x, SNeg.apply(SNeg.apply(x)));
        try std.testing.expectEqual(x, SId.apply(x));
    }
}
