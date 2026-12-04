const drv = @import("../driver.zig");

pub const Context = struct {
    driver: *const drv.Driver,
    raw: drv.CUcontext,
    device: drv.CUdevice,
    owned: bool,

    pub fn deinit(self: Context) void {
        if (self.owned) {
            _ = self.driver.vt.cuDevicePrimaryCtxRelease(self.device);
        }
    }

    pub fn bindToThread(self: Context) drv.Error!void {
        try self.driver.check(self.driver.vt.cuCtxSetCurrent(self.raw));
    }

    pub fn synchronize(self: Context) drv.Error!void {
        try self.bindToThread();
        try self.driver.check(self.driver.vt.cuCtxSynchronize());
    }
};
