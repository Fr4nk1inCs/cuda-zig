const std = @import("std");
const drv = @import("../driver.zig");
const Context = @import("context.zig").Context;
const Stream = @import("stream.zig").Stream;

pub const Dim3 = struct {
    x: u32 = 1,
    y: u32 = 1,
    z: u32 = 1,
};

pub const LaunchConfig = struct {
    grid: Dim3,
    block: Dim3,
    shared_mem_bytes: u32 = 0,
};

fn assertKernelParams(comptime P: type) void {
    if (P == void) return;
    const info = @typeInfo(P);
    if (info != .@"struct" or info.@"struct".layout != .@"extern") {
        @compileError("Kernel parameter type '" ++ @typeName(P) ++ "' must be `void` or an `extern struct`");
    }
    if (@sizeOf(P) == 0) {
        @compileError("Kernel parameter struct '" ++ @typeName(P) ++ "' must be non-empty; use `void` for 0-argument kernels");
    }
}

pub const Module = struct {
    raw: drv.CUmodule,

    pub fn loadCubin(ctx: Context, cubin: []const u8) drv.Error!Module {
        if (cubin.len == 0) return drv.Error.InvalidImage;
        try ctx.bindToThread();
        var raw_mod: drv.CUmodule = null;
        try ctx.driver.check(ctx.driver.vt.cuModuleLoadData(&raw_mod, cubin.ptr));
        return .{ .raw = raw_mod };
    }

    pub fn unload(self: Module, ctx: Context) void {
        if (self.raw == null) return;
        ctx.bindToThread() catch return;
        _ = ctx.driver.vt.cuModuleUnload(self.raw);
    }

    pub fn getKernel(
        self: Module,
        ctx: Context,
        comptime Params: type,
        name: [:0]const u8,
    ) drv.Error!Kernel(Params) {
        assertKernelParams(Params);
        try ctx.bindToThread();
        var raw_fn: drv.CUfunction = null;
        try ctx.driver.check(ctx.driver.vt.cuModuleGetFunction(&raw_fn, self.raw, name.ptr));
        return .{ .raw = raw_fn };
    }
};

const FuncAttribute = enum(c_int) {
    max_dynamic_shared_size_bytes = 8,
};

pub fn Kernel(comptime Params: type) type {
    assertKernelParams(Params);
    return struct {
        const Self = @This();

        raw: drv.CUfunction,

        /// Required when `shared_mem_bytes > 49152` on Ampere (`sm_86`).
        pub fn setMaxDynamicSharedBytes(self: Self, ctx: Context, bytes: u32) drv.Error!void {
            const val = std.math.cast(c_int, bytes) orelse return drv.Error.InvalidValue;
            try ctx.bindToThread();
            try ctx.driver.check(ctx.driver.vt.cuFuncSetAttribute(
                self.raw,
                @intFromEnum(FuncAttribute.max_dynamic_shared_size_bytes),
                val,
            ));
        }

        pub fn launch(
            self: Self,
            ctx: Context,
            stream: Stream,
            cfg: LaunchConfig,
            params: Params,
        ) drv.Error!void {
            try ctx.bindToThread();
            if (Params == void) {
                try ctx.driver.check(ctx.driver.vt.cuLaunchKernel(
                    self.raw,
                    cfg.grid.x,
                    cfg.grid.y,
                    cfg.grid.z,
                    cfg.block.x,
                    cfg.block.y,
                    cfg.block.z,
                    cfg.shared_mem_bytes,
                    stream.raw,
                    null,
                    null,
                ));
            } else {
                var p = params;
                var args = [_]?*anyopaque{@ptrCast(&p)};
                try ctx.driver.check(ctx.driver.vt.cuLaunchKernel(
                    self.raw,
                    cfg.grid.x,
                    cfg.grid.y,
                    cfg.grid.z,
                    cfg.block.x,
                    cfg.block.y,
                    cfg.block.z,
                    cfg.shared_mem_bytes,
                    stream.raw,
                    &args,
                    null,
                ));
            }
        }
    };
}
