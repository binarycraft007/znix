const std = @import("std");
const linux = std.os.linux;

fn logMsg(fd: linux.fd_t, msg: []const u8) void {
    var written: usize = 0;
    while (written < msg.len) {
        const rc = linux.write(fd, msg.ptr + written, msg.len - written);
        const signed: isize = @bitCast(rc);
        if (signed <= 0) break;
        written += rc;
    }
}

fn ensureDir(path: [*:0]const u8) void {
    _ = linux.mkdirat(linux.AT.FDCWD, path, 0o755);
}

fn mountFs(source: [*:0]const u8, target: [*:0]const u8, fstype: [*:0]const u8, flags: u32) bool {
    ensureDir(target);
    const rc = linux.mount(source, target, fstype, flags, 0);
    const signed: isize = @bitCast(rc);
    return signed == 0;
}

fn loadModule(log_fd: linux.fd_t, path: [*:0]const u8) bool {
    const open_rc = linux.openat(linux.AT.FDCWD, path, .{ .ACCMODE = .RDONLY, .CLOEXEC = true }, 0);
    const fd_signed: isize = @bitCast(open_rc);
    if (fd_signed < 0) return false;
    const mod_fd: linux.fd_t = @intCast(fd_signed);
    defer _ = linux.close(mod_fd);

    const empty_params: [*:0]const u8 = "";
    const mod_rc = linux.syscall3(
        .finit_module,
        @as(usize, @intCast(mod_fd)),
        @intFromPtr(empty_params),
        0,
    );
    const mod_signed: isize = @bitCast(mod_rc);
    if (mod_signed == 0) {
        logMsg(log_fd, "boot-setup: loaded smoke_oot.ko\n");
        return true;
    }
    return false;
}

fn tryLoadSmokeModule(log_fd: linux.fd_t) void {
    const dir_rc = linux.openat(linux.AT.FDCWD, "/lib/modules", .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true }, 0);
    const dir_signed: isize = @bitCast(dir_rc);
    if (dir_signed < 0) {
        logMsg(log_fd, "boot-setup: /lib/modules not found\n");
        return;
    }
    const dir_fd: linux.fd_t = @intCast(dir_signed);
    defer _ = linux.close(dir_fd);

    var buf: [2048]u8 = undefined;
    const nread_rc = linux.getdents64(dir_fd, &buf, buf.len);
    const nread_signed: isize = @bitCast(nread_rc);
    if (nread_signed <= 0) return;

    const subdirs = [_][]const u8{ "updates", "extra" };
    var pos: usize = 0;
    const total: usize = @intCast(nread_signed);
    while (pos < total) {
        const entry: *align(1) const linux.dirent64 = @ptrCast(&buf[pos]);
        const name_bytes = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&entry.name)), 0);
        if (!std.mem.eql(u8, name_bytes, ".") and !std.mem.eql(u8, name_bytes, "..")) {
            for (subdirs) |sub| {
                var path_buf: [256]u8 = undefined;
                if (std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "/lib/modules/{s}/{s}/smoke_oot.ko", .{ name_bytes, sub })) |s| {
                    path_buf[s.len] = 0;
                    const p: [*:0]const u8 = @ptrCast(path_buf[0..s.len :0]);
                    if (loadModule(log_fd, p)) return;
                } else |_| {}
            }
        }
        pos += entry.reclen;
    }
    logMsg(log_fd, "boot-setup: smoke_oot.ko not loaded\n");
}

fn hasCmdlineFlag(flag: []const u8) bool {
    const open_rc = linux.openat(linux.AT.FDCWD, "/proc/cmdline", .{ .ACCMODE = .RDONLY, .CLOEXEC = true }, 0);
    const fd_signed: isize = @bitCast(open_rc);
    if (fd_signed < 0) return false;
    const fd: linux.fd_t = @intCast(fd_signed);
    defer _ = linux.close(fd);

    var buf: [4096]u8 = undefined;
    const n_rc = linux.read(fd, &buf, buf.len);
    const n_signed: isize = @bitCast(n_rc);
    if (n_signed <= 0) return false;
    const cmdline = buf[0..@intCast(n_signed)];
    return std.mem.indexOf(u8, cmdline, flag) != null;
}

fn getCmdlineParam(key: []const u8, out_buf: []u8) ?[*:0]const u8 {
    const open_rc = linux.openat(linux.AT.FDCWD, "/proc/cmdline", .{ .ACCMODE = .RDONLY, .CLOEXEC = true }, 0);
    const fd_signed: isize = @bitCast(open_rc);
    if (fd_signed < 0) return null;
    const fd: linux.fd_t = @intCast(fd_signed);
    defer _ = linux.close(fd);

    var buf: [4096]u8 = undefined;
    const n_rc = linux.read(fd, &buf, buf.len);
    const n_signed: isize = @bitCast(n_rc);
    if (n_signed <= 0) return null;
    const cmdline = buf[0..@intCast(n_signed)];

    var it = std.mem.tokenizeAny(u8, cmdline, " \t\r\n");
    while (it.next()) |tok| {
        if (std.mem.startsWith(u8, tok, key)) {
            const val = tok[key.len..];
            if (val.len > 0 and val.len < out_buf.len) {
                @memcpy(out_buf[0..val.len], val);
                out_buf[val.len] = 0;
                return @ptrCast(out_buf[0..val.len :0]);
            }
        }
    }
    return null;
}

pub fn main() void {
    _ = mountFs("proc", "/proc", "proc", 0);
    _ = mountFs("sysfs", "/sys", "sysfs", 0);
    _ = mountFs("devtmpfs", "/dev", "devtmpfs", 0);
    _ = mountFs("tmpfs", "/run", "tmpfs", 0);
    _ = mountFs("tmpfs", "/tmp", "tmpfs", 0);

    var log_fd: linux.fd_t = 1;
    const con_rc = linux.openat(linux.AT.FDCWD, "/dev/console", .{ .ACCMODE = .WRONLY, .CLOEXEC = true }, 0);
    const con_signed: isize = @bitCast(con_rc);
    if (con_signed >= 0) {
        log_fd = @intCast(con_signed);
    }

    logMsg(log_fd, "boot-setup: running under dinit PID 1\n");

    var persist_buf: [128]u8 = undefined;
    const persist_dev = getCmdlineParam("persist_dev=", &persist_buf) orelse "/dev/vda4";
    if (mountFs(persist_dev, "/persist", "ext4", 0)) {
        logMsg(log_fd, "MOUNTED_PERSIST_OK\n");
        _ = linux.unlinkat(linux.AT.FDCWD, "/persist/.boot_trial", 0);
    }

    tryLoadSmokeModule(log_fd);

    if (hasCmdlineFlag("ZIG_INIT_POWEROFF_TEST=1")) {
        logMsg(log_fd, "INIT_SMOKE_OK\n");
        _ = linux.sync();
        _ = linux.umount2("/persist", 0);
        _ = linux.reboot(.MAGIC1, .MAGIC2, .POWER_OFF, null);
    }
}
