const std = @import("std");
const log = std.log.scoped(.cuda);

pub const Context = @import("driver/context.zig").Context;
pub const DeviceSlice = @import("driver/memory.zig").DeviceSlice;
pub const Dim3 = @import("driver/module.zig").Dim3;
pub const Module = @import("driver/module.zig").Module;
pub const Kernel = @import("driver/module.zig").Kernel;
pub const LaunchConfig = @import("driver/module.zig").LaunchConfig;
pub const Stream = @import("driver/stream.zig").Stream;
pub const Event = @import("driver/stream.zig").Event;

pub const CUdevice = c_int;
pub const CUcontext = ?*anyopaque;
pub const CUmodule = ?*anyopaque;
pub const CUfunction = ?*anyopaque;
pub const CUstream = ?*anyopaque;
pub const CUevent = ?*anyopaque;

/// Non-exhaustive `CUresult` ABI enum (mirrors `std.os.linux.E`).
pub const Result = enum(c_int) {
    success = 0,
    invalid_value = 1,
    out_of_memory = 2,
    not_initialized = 3,
    deinitialized = 4,
    no_device = 100,
    invalid_device = 101,
    invalid_image = 200,
    invalid_context = 201,
    no_binary_for_gpu = 209,
    invalid_ptx = 218,
    invalid_handle = 400,
    not_found = 500,
    not_ready = 600,
    illegal_address = 700,
    launch_out_of_resources = 701,
    illegal_instruction = 715,
    misaligned_address = 716,
    invalid_address_space = 717,
    launch_failed = 719,
    _,
};

pub const Error = error{
    LibraryNotFound,
    SymbolNotFound,
    NoCurrentContext,
    LengthMismatch,
    InvalidValue,
    OutOfMemory,
    NotInitialized,
    Deinitialized,
    NoDevice,
    InvalidDevice,
    InvalidImage,
    InvalidContext,
    NoBinaryForGpu,
    InvalidPtx,
    InvalidHandle,
    NotFound,
    NotReady,
    IllegalAddress,
    LaunchOutOfResources,
    IllegalInstruction,
    MisalignedAddress,
    InvalidAddressSpace,
    LaunchFailed,
    UnknownCudaError,
};

pub const VTable = struct {
    cuInit: *const fn (c_uint) callconv(.c) Result,
    cuGetErrorName: *const fn (Result, *[*:0]const u8) callconv(.c) Result,
    cuGetErrorString: *const fn (Result, *[*:0]const u8) callconv(.c) Result,
    cuDeviceGetCount: *const fn (*c_int) callconv(.c) Result,
    cuDeviceGet: *const fn (*CUdevice, c_int) callconv(.c) Result,
    cuDevicePrimaryCtxRetain: *const fn (*CUcontext, CUdevice) callconv(.c) Result,
    cuDevicePrimaryCtxRelease: *const fn (CUdevice) callconv(.c) Result,
    cuCtxSetCurrent: *const fn (CUcontext) callconv(.c) Result,
    cuCtxGetCurrent: *const fn (*CUcontext) callconv(.c) Result,
    cuCtxGetDevice: *const fn (*CUdevice) callconv(.c) Result,
    cuCtxSynchronize: *const fn () callconv(.c) Result,
    cuMemAlloc: *const fn (*u64, usize) callconv(.c) Result,
    cuMemFree: *const fn (u64) callconv(.c) Result,
    cuMemcpyHtoD: *const fn (u64, *const anyopaque, usize) callconv(.c) Result,
    cuMemcpyDtoH: *const fn (*anyopaque, u64, usize) callconv(.c) Result,
    cuMemcpyHtoDAsync: *const fn (u64, *const anyopaque, usize, CUstream) callconv(.c) Result,
    cuMemcpyDtoHAsync: *const fn (*anyopaque, u64, usize, CUstream) callconv(.c) Result,
    cuModuleLoadData: *const fn (*CUmodule, *const anyopaque) callconv(.c) Result,
    cuModuleUnload: *const fn (CUmodule) callconv(.c) Result,
    cuModuleGetFunction: *const fn (*CUfunction, CUmodule, [*:0]const u8) callconv(.c) Result,
    cuFuncSetAttribute: *const fn (CUfunction, c_int, c_int) callconv(.c) Result,
    cuLaunchKernel: *const fn (
        CUfunction,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        c_uint,
        CUstream,
        ?[*]?*anyopaque,
        ?[*]?*anyopaque,
    ) callconv(.c) Result,
    cuStreamCreate: *const fn (*CUstream, c_uint) callconv(.c) Result,
    cuStreamDestroy: *const fn (CUstream) callconv(.c) Result,
    cuStreamSynchronize: *const fn (CUstream) callconv(.c) Result,
    cuEventCreate: *const fn (*CUevent, c_uint) callconv(.c) Result,
    cuEventDestroy: *const fn (CUevent) callconv(.c) Result,
    cuEventRecord: *const fn (CUevent, CUstream) callconv(.c) Result,
    cuEventSynchronize: *const fn (CUevent) callconv(.c) Result,
    cuEventElapsedTime: *const fn (*f32, CUevent, CUevent) callconv(.c) Result,
};

fn cudaSymbolName(comptime field: [:0]const u8) [:0]const u8 {
    const v2_syms = [_][:0]const u8{
        "cuDevicePrimaryCtxRelease",
        "cuMemAlloc",
        "cuMemFree",
        "cuMemcpyHtoD",
        "cuMemcpyDtoH",
        "cuMemcpyHtoDAsync",
        "cuMemcpyDtoHAsync",
        "cuStreamDestroy",
        "cuEventDestroy",
    };
    for (v2_syms) |s| {
        if (std.mem.eql(u8, field, s)) return field ++ "_v2";
    }
    return field;
}

pub const Driver = struct {
    lib: std.DynLib,
    vt: VTable,

    pub fn init() Error!Driver {
        var lib = std.DynLib.open("libcuda.so.1") catch return Error.LibraryNotFound;
        errdefer lib.close();

        var vt: VTable = undefined;
        inline for (@typeInfo(VTable).@"struct".field_names) |field| {
            const sym = comptime cudaSymbolName(field);
            @field(vt, field) = lib.lookup(@FieldType(VTable, field), sym) orelse return Error.SymbolNotFound;
        }

        var self = Driver{ .lib = lib, .vt = vt };
        try self.check(vt.cuInit(0));
        return self;
    }

    pub fn deinit(self: *Driver) void {
        self.lib.close();
        self.* = undefined;
    }

    pub fn check(self: *const Driver, res: Result) Error!void {
        return switch (res) {
            .success => {},
            .invalid_value => Error.InvalidValue,
            .out_of_memory => Error.OutOfMemory,
            .not_initialized => Error.NotInitialized,
            .deinitialized => Error.Deinitialized,
            .no_device => Error.NoDevice,
            .invalid_device => Error.InvalidDevice,
            .invalid_image => Error.InvalidImage,
            .invalid_context => Error.InvalidContext,
            .no_binary_for_gpu => Error.NoBinaryForGpu,
            .invalid_ptx => Error.InvalidPtx,
            .invalid_handle => Error.InvalidHandle,
            .not_found => Error.NotFound,
            .not_ready => Error.NotReady,
            .illegal_address => Error.IllegalAddress,
            .launch_out_of_resources => Error.LaunchOutOfResources,
            .illegal_instruction => Error.IllegalInstruction,
            .misaligned_address => Error.MisalignedAddress,
            .invalid_address_space => Error.InvalidAddressSpace,
            .launch_failed => Error.LaunchFailed,
            _ => {
                log.err("unexpected CUDA error ({d}): {s} - {s}", .{
                    @intFromEnum(res),
                    self.errorName(res) orelse "unknown",
                    self.errorString(res) orelse "no description",
                });
                return Error.UnknownCudaError;
            },
        };
    }

    pub fn errorName(self: *const Driver, res: Result) ?[:0]const u8 {
        var p: [*:0]const u8 = undefined;
        if (self.vt.cuGetErrorName(res, &p) != .success) return null;
        return std.mem.span(p);
    }

    pub fn errorString(self: *const Driver, res: Result) ?[:0]const u8 {
        var p: [*:0]const u8 = undefined;
        if (self.vt.cuGetErrorString(res, &p) != .success) return null;
        return std.mem.span(p);
    }

    pub fn deviceCount(self: *const Driver) Error!i32 {
        var count: c_int = 0;
        try self.check(self.vt.cuDeviceGetCount(&count));
        return @intCast(count);
    }

    /// `self` must remain at a stable address for the lifetime of the returned `Context`.
    pub fn retainPrimaryContext(self: *const Driver, device_ordinal: i32) Error!Context {
        var dev: CUdevice = 0;
        try self.check(self.vt.cuDeviceGet(&dev, @intCast(device_ordinal)));
        var raw_ctx: CUcontext = null;
        try self.check(self.vt.cuDevicePrimaryCtxRetain(&raw_ctx, dev));
        errdefer _ = self.vt.cuDevicePrimaryCtxRelease(dev);
        try self.check(self.vt.cuCtxSetCurrent(raw_ctx));
        return .{
            .driver = self,
            .raw = raw_ctx,
            .device = dev,
            .owned = true,
        };
    }

    /// Borrows the calling thread's active CUDA context (e.g. owned by PyTorch).
    /// `self` must remain at a stable address for the lifetime of the returned `Context`.
    pub fn currentContext(self: *const Driver) Error!Context {
        var raw_ctx: CUcontext = null;
        try self.check(self.vt.cuCtxGetCurrent(&raw_ctx));
        if (raw_ctx == null) return Error.NoCurrentContext;
        var dev: CUdevice = 0;
        try self.check(self.vt.cuCtxGetDevice(&dev));
        return .{
            .driver = self,
            .raw = raw_ctx,
            .device = dev,
            .owned = false,
        };
    }
};
