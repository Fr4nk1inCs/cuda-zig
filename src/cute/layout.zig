const std = @import("std");

fn isTuple(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .@"struct" => |s| s.is_tuple,
        else => false,
    };
}

fn assertIntScalar(comptime T: type, comptime label: []const u8) void {
    switch (@typeInfo(T)) {
        .comptime_int, .int => {},
        else => @compileError(label ++ " must be an integer"),
    }
}

fn tupleRank(comptime T: type) usize {
    if (isTuple(T)) {
        const len = @typeInfo(T).@"struct".field_names.len;
        if (len == 0) @compileError("Empty layout tuple is not allowed");
        return len;
    }
    return 1;
}

fn tupleSize(comptime shape: anytype) usize {
    const T = @TypeOf(shape);
    if (!isTuple(T)) {
        assertIntScalar(T, "Layout extent");
        if (shape < 1) @compileError("Layout extent must be >= 1");
        return @intCast(shape);
    }
    const len = tupleRank(T);
    var prod: usize = 1;
    inline for (0..len) |i| {
        prod *= tupleSize(shape[i]);
    }
    return prod;
}

fn maxOffset(comptime shape: anytype, comptime stride: anytype) usize {
    const S = @TypeOf(shape);
    const D = @TypeOf(stride);
    if (!isTuple(S)) {
        if (isTuple(D)) @compileError("Shape/Stride structure mismatch");
        assertIntScalar(S, "Layout extent");
        assertIntScalar(D, "Layout stride");
        if (shape < 1) @compileError("Layout extent must be >= 1");
        if (stride < 0) @compileError("Layout stride must be >= 0");
        if (stride > std.math.maxInt(u32)) @compileError("Layout stride exceeds u32 range");
        const s: usize = @intCast(shape);
        const d: usize = @intCast(stride);
        return (s - 1) * d;
    }
    if (!isTuple(D)) @compileError("Shape/Stride structure mismatch");
    const len = tupleRank(S);
    if (len != tupleRank(D)) @compileError("Shape/Stride rank mismatch");

    var acc: usize = 0;
    inline for (0..len) |i| {
        acc += maxOffset(shape[i], stride[i]);
    }
    return acc;
}

fn CoordType(comptime shape: anytype) type {
    const S = @TypeOf(shape);
    if (!isTuple(S)) return u32;
    const len = tupleRank(S);
    var types: [len]type = undefined;
    inline for (0..len) |i| {
        types[i] = CoordType(shape[i]);
    }
    return @Tuple(&types);
}

fn castCoordU32(coord: anytype) u32 {
    const C = @TypeOf(coord);
    switch (@typeInfo(C)) {
        .comptime_int => {
            if (coord < 0 or coord > std.math.maxInt(u32)) {
                @compileError("Coordinate out of u32 range");
            }
            return @intCast(coord);
        },
        .int => |info| {
            if (info.signedness == .signed) {
                @compileError("Runtime coordinates must be unsigned integers");
            }
            return @intCast(coord);
        },
        else => @compileError("Coordinate must be an integer"),
    }
}

/// Scalar coords into tuple modes decompose colexicographically (first mode fastest), matching CuTe.
fn evalCrd2Idx(comptime shape: anytype, comptime stride: anytype, coord: anytype) u32 {
    const S = @TypeOf(shape);
    const C = @TypeOf(coord);
    if (comptime !isTuple(S)) {
        if (comptime isTuple(C)) @compileError("Expected scalar coordinate for scalar layout mode");
        return castCoordU32(coord) * @as(u32, @intCast(stride));
    }
    const len = comptime tupleRank(S);

    if (comptime isTuple(C)) {
        if (comptime tupleRank(C) != len) @compileError("Coordinate rank mismatch");
        var acc: u32 = 0;
        inline for (0..len) |i| {
            acc += evalCrd2Idx(shape[i], stride[i], coord[i]);
        }
        return acc;
    } else {
        var rem: u32 = castCoordU32(coord);
        var acc: u32 = 0;
        inline for (0..len) |i| {
            const sub_sz_wide = comptime tupleSize(shape[i]);
            if (sub_sz_wide > std.math.maxInt(u32)) {
                @compileError("Sub-mode size exceeds u32 range for 1D coordinate decomposition");
            }
            const sub_sz: u32 = @intCast(sub_sz_wide);
            const sub_coord = if (i + 1 < len) blk: {
                const c = rem % sub_sz;
                rem /= sub_sz;
                break :blk c;
            } else rem;
            acc += evalCrd2Idx(shape[i], stride[i], sub_coord);
        }
        return acc;
    }
}

/// Unpacks a 1D logical index in `[0, size)` into a hierarchical coordinate using `shape` only.
fn evalUnpackCoord(comptime shape: anytype, idx: u32) CoordType(shape) {
    const S = @TypeOf(shape);
    if (comptime !isTuple(S)) return idx;
    const len = comptime tupleRank(S);
    var out: CoordType(shape) = undefined;
    var rem: u32 = idx;
    inline for (0..len) |i| {
        const sub_sz_wide = comptime tupleSize(shape[i]);
        if (sub_sz_wide > std.math.maxInt(u32)) {
            @compileError("Sub-mode size exceeds u32 range for coordinate unpacking");
        }
        const sub_sz: u32 = @intCast(sub_sz_wide);
        const sub_idx = if (i + 1 < len) blk: {
            const c = rem % sub_sz;
            rem /= sub_sz;
            break :blk c;
        } else rem;
        out[i] = evalUnpackCoord(shape[i], sub_idx);
    }
    return out;
}

/// Phase 1 functional composition `(Outer ∘ Inner)(c) = Outer.crd2idx(Inner.crd2idx(c))`.
pub fn ComposedLayout(comptime Outer: type, comptime Inner: type) type {
    if (!@hasDecl(Outer, "crd2idx") or !@hasDecl(Inner, "crd2idx")) {
        @compileError("ComposedLayout operands must be Layout types");
    }
    if (Inner.cosize > Outer.size) {
        @compileError("ComposedLayout requires Inner.cosize <= Outer.size");
    }

    return struct {
        const Self = @This();

        pub const OuterLayout = Outer;
        pub const InnerLayout = Inner;
        pub const shape = Inner.shape;
        pub const rank: usize = Inner.rank;
        pub const size: usize = Inner.size;
        pub const cosize: usize = Outer.cosize;

        pub fn crd2idx(coord: anytype) u32 {
            return Outer.crd2idx(Inner.crd2idx(coord));
        }

        pub fn unpackCoord(idx: u32) CoordType(shape) {
            return Inner.unpackCoord(idx);
        }

        pub fn Compose(comptime Rhs: type) type {
            return ComposedLayout(Self, Rhs);
        }
    };
}

pub fn Layout(comptime layout_shape: anytype, comptime layout_stride: anytype) type {
    const max_off = maxOffset(layout_shape, layout_stride);
    if (max_off > std.math.maxInt(u32)) {
        @compileError("Layout max offset exceeds u32 range");
    }

    return struct {
        const Self = @This();

        pub const shape = layout_shape;
        pub const stride = layout_stride;
        pub const rank: usize = tupleRank(@TypeOf(layout_shape));
        pub const size: usize = tupleSize(layout_shape);
        pub const cosize: usize = 1 + max_off;

        pub fn crd2idx(coord: anytype) u32 {
            return evalCrd2Idx(layout_shape, layout_stride, coord);
        }

        /// Unpacks a 1D logical index into a coordinate tuple (uses `shape` only, not `stride`).
        pub fn unpackCoord(idx: u32) CoordType(layout_shape) {
            return evalUnpackCoord(layout_shape, idx);
        }

        pub fn Mode(comptime i: usize) type {
            if (i >= rank) @compileError("Mode index out of bounds");
            if (!isTuple(@TypeOf(layout_shape))) {
                return Self;
            }
            return Layout(layout_shape[i], layout_stride[i]);
        }

        pub fn Compose(comptime Rhs: type) type {
            return ComposedLayout(Self, Rhs);
        }

        pub fn LocalTile(comptime tiler: anytype) type {
            if (!isTuple(@TypeOf(layout_shape)) or !isTuple(@TypeOf(tiler))) {
                @compileError("LocalTile expects flat tuple shape and tiler");
            }
            const len = tupleRank(@TypeOf(layout_shape));
            if (len != tupleRank(@TypeOf(tiler))) @compileError("LocalTile rank mismatch");

            var grid_strides: [len]comptime_int = undefined;
            var grid_extents: [len]comptime_int = undefined;
            inline for (0..len) |i| {
                const s_val = layout_shape[i];
                const t_val = tiler[i];
                if (isTuple(@TypeOf(s_val)) or isTuple(@TypeOf(t_val))) {
                    @compileError("LocalTile expects flat (non-nested) shape and tiler modes");
                }
                assertIntScalar(@TypeOf(t_val), "LocalTile tiler extent");
                const s_ci: comptime_int = s_val;
                const t_ci: comptime_int = t_val;
                if (t_ci < 1) @compileError("LocalTile tiler extent must be >= 1");
                if (s_ci % t_ci != 0) {
                    @compileError("Layout extent must be divisible by tiler extent");
                }
                const d_ci: comptime_int = layout_stride[i];
                grid_extents[i] = @divExact(s_ci, t_ci);
                grid_strides[i] = t_ci * d_ci;
            }
            const grid_shape_tuple = arrayToTuple(len, grid_extents);
            const grid_stride_tuple = arrayToTuple(len, grid_strides);

            return struct {
                pub const grid_shape = grid_shape_tuple;
                pub const TileLayout = Layout(tiler, layout_stride);
                pub const GridLayout = Layout(grid_shape_tuple, grid_stride_tuple);

                pub fn tileOffset(tile_coord: anytype) u32 {
                    return GridLayout.crd2idx(tile_coord);
                }

                pub fn crd2idx(tile_coord: anytype, elem_coord: anytype) u32 {
                    return GridLayout.crd2idx(tile_coord) + TileLayout.crd2idx(elem_coord);
                }
            };
        }
    };
}

fn arrayToTuple(comptime N: usize, comptime arr: [N]comptime_int) @Tuple(&@as([N]type, @splat(comptime_int))) {
    var out: @Tuple(&@as([N]type, @splat(comptime_int))) = undefined;
    inline for (0..N) |i| {
        out[i] = arr[i];
    }
    return out;
}

pub fn RowMajor(comptime shape: anytype) type {
    const S = @TypeOf(shape);
    if (!isTuple(S)) return Layout(shape, 1);
    const len = tupleRank(S);
    var strides: [len]comptime_int = undefined;
    var running: comptime_int = 1;
    inline for (0..len) |rev| {
        const i = len - 1 - rev;
        const ext = shape[i];
        if (isTuple(@TypeOf(ext))) {
            @compileError("RowMajor expects a flat (non-nested) shape tuple");
        }
        assertIntScalar(@TypeOf(ext), "Layout extent");
        strides[i] = running;
        running *= ext;
    }
    return Layout(shape, arrayToTuple(len, strides));
}

pub fn ColMajor(comptime shape: anytype) type {
    const S = @TypeOf(shape);
    if (!isTuple(S)) return Layout(shape, 1);
    const len = tupleRank(S);
    var strides: [len]comptime_int = undefined;
    var running: comptime_int = 1;
    inline for (0..len) |i| {
        const ext = shape[i];
        if (isTuple(@TypeOf(ext))) {
            @compileError("ColMajor expects a flat (non-nested) shape tuple");
        }
        assertIntScalar(@TypeOf(ext), "Layout extent");
        strides[i] = running;
        running *= ext;
    }
    return Layout(shape, arrayToTuple(len, strides));
}

test "RowMajor and ColMajor" {
    const RowL = RowMajor(.{ 16, 8 });
    try std.testing.expectEqual(@as(usize, 2), RowL.rank);
    try std.testing.expectEqual(@as(usize, 128), RowL.size);
    try std.testing.expectEqual(@as(usize, 128), RowL.cosize);
    try std.testing.expectEqual(@as(u32, 3 * 8 + 5), RowL.crd2idx(.{ 3, 5 }));

    const ColL = ColMajor(.{ 16, 8 });
    try std.testing.expectEqual(@as(u32, 3 + 5 * 16), ColL.crd2idx(.{ 3, 5 }));
}

test "hierarchical layout crd2idx and unpackCoord" {
    const H = Layout(.{ .{ 4, 4 }, .{ 2, 8 } }, .{ .{ 16, 64 }, .{ 1, 2 } });
    try std.testing.expectEqual(@as(usize, 2), H.rank);
    try std.testing.expectEqual(@as(usize, 256), H.size);
    try std.testing.expectEqual(@as(usize, 256), H.cosize);

    try std.testing.expectEqual(@as(u32, 187), H.crd2idx(.{ .{ 3, 2 }, .{ 1, 5 } }));
    try std.testing.expectEqual(@as(u32, 187), H.crd2idx(.{ 11, 11 }));

    for (0..H.size) |idx| {
        const crd = H.unpackCoord(@intCast(idx));
        try std.testing.expectEqual(H.crd2idx(idx), H.crd2idx(crd));
    }
}

test "rank-1, Mode, stride-0 broadcast, Compose, and LocalTile" {
    const R1 = RowMajor(16);
    try std.testing.expectEqual(@as(usize, 1), R1.rank);
    try std.testing.expectEqual(@as(usize, 16), R1.size);
    try std.testing.expectEqual(@as(u32, 7), R1.crd2idx(7));
    try std.testing.expectEqual(@as(u32, 7), R1.unpackCoord(7));
    try std.testing.expectEqual(@as(usize, 16), R1.Mode(0).size);

    const Bcast = Layout(.{ 8, 4 }, .{ 1, 0 });
    try std.testing.expectEqual(@as(usize, 32), Bcast.size);
    try std.testing.expectEqual(@as(usize, 8), Bcast.cosize);
    try std.testing.expectEqual(@as(u32, 5), Bcast.crd2idx(.{ 5, 3 }));
    try std.testing.expectEqual(@as(usize, 4), Bcast.Mode(1).size);
    try std.testing.expectEqual(@as(u32, 0), Bcast.Mode(1).crd2idx(3));

    const A = RowMajor(.{ 16, 16 });
    const B = Layout(.{ 8, 8 }, .{ 16, 1 });
    const C = Layout(.{ 4, 4 }, .{ 8, 1 });
    const ABC = A.Compose(B).Compose(C);
    try std.testing.expectEqual(@as(usize, 16), ABC.size);
    try std.testing.expectEqual(A.crd2idx(B.crd2idx(C.crd2idx(.{ 2, 3 }))), ABC.crd2idx(.{ 2, 3 }));

    const Tiled = A.LocalTile(.{ 8, 4 });
    try std.testing.expectEqual(.{ 2, 4 }, Tiled.grid_shape);
    try std.testing.expectEqual(@as(u32, 8 * 16 + 8), Tiled.tileOffset(.{ 1, 2 }));
    try std.testing.expectEqual(@as(u32, (8 + 3) * 16 + (8 + 1)), Tiled.crd2idx(.{ 1, 2 }, .{ 3, 1 }));
}
