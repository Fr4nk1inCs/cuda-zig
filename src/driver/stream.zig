const drv = @import("../driver.zig");
const Context = @import("context.zig").Context;

const stream_non_blocking: c_uint = 1;
const event_default: c_uint = 0;

pub const Stream = struct {
    raw: drv.CUstream = null,

    pub const default: Stream = .{ .raw = null };

    pub fn fromRaw(raw: ?*anyopaque) Stream {
        return .{ .raw = raw };
    }

    pub fn init(ctx: Context) drv.Error!Stream {
        try ctx.bindToThread();
        var raw_stream: drv.CUstream = null;
        try ctx.driver.check(ctx.driver.vt.cuStreamCreate(&raw_stream, stream_non_blocking));
        return .{ .raw = raw_stream };
    }

    pub fn deinit(self: Stream, ctx: Context) void {
        if (self.raw == null) return;
        ctx.bindToThread() catch return;
        _ = ctx.driver.vt.cuStreamDestroy(self.raw);
    }

    pub fn synchronize(self: Stream, ctx: Context) drv.Error!void {
        try ctx.bindToThread();
        try ctx.driver.check(ctx.driver.vt.cuStreamSynchronize(self.raw));
    }
};

pub const Event = struct {
    raw: drv.CUevent,

    pub fn init(ctx: Context) drv.Error!Event {
        try ctx.bindToThread();
        var raw_ev: drv.CUevent = null;
        try ctx.driver.check(ctx.driver.vt.cuEventCreate(&raw_ev, event_default));
        return .{ .raw = raw_ev };
    }

    pub fn deinit(self: Event, ctx: Context) void {
        if (self.raw == null) return;
        ctx.bindToThread() catch return;
        _ = ctx.driver.vt.cuEventDestroy(self.raw);
    }

    pub fn record(self: Event, ctx: Context, stream: Stream) drv.Error!void {
        try ctx.bindToThread();
        try ctx.driver.check(ctx.driver.vt.cuEventRecord(self.raw, stream.raw));
    }

    pub fn synchronize(self: Event, ctx: Context) drv.Error!void {
        try ctx.bindToThread();
        try ctx.driver.check(ctx.driver.vt.cuEventSynchronize(self.raw));
    }

    pub fn elapsedMs(ctx: Context, start: Event, end: Event) drv.Error!f32 {
        try ctx.bindToThread();
        var ms: f32 = 0;
        try ctx.driver.check(ctx.driver.vt.cuEventElapsedTime(&ms, start.raw, end.raw));
        return ms;
    }
};
