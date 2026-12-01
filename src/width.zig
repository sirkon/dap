//! Internal terminal-width helpers. Not part of the public `dap` surface.
//!
//! Widths are measured in terminal columns, not bytes: East Asian wide and
//! fullwidth code points take two columns, combining marks and zero-width
//! forms take none, and everything else takes one.

const std = @import("std");
const builtin = @import("builtin");

/// Ranges whose code points occupy no terminal column: control code points
/// (handled before the table), combining marks and zero-width forms.
const zero_width = [_][2]u21{
    .{ 0x0300, 0x036F },
    .{ 0x1AB0, 0x1AFF },
    .{ 0x1DC0, 0x1DFF },
    .{ 0x200B, 0x200F },
    .{ 0x2060, 0x2064 },
    .{ 0x20D0, 0x20FF },
    .{ 0xFE20, 0xFE2F },
    .{ 0xFEFF, 0xFEFF },
};

/// EastAsianWidth W/F ranges: code points that occupy two terminal columns.
const double_width = [_][2]u21{
    .{ 0x1100, 0x115F },
    .{ 0x2E80, 0x303E },
    .{ 0x3041, 0x33FF },
    .{ 0x3400, 0x4DBF },
    .{ 0x4E00, 0x9FFF },
    .{ 0xA000, 0xA4CF },
    .{ 0xA960, 0xA97F },
    .{ 0xAC00, 0xD7A3 },
    .{ 0xF900, 0xFAFF },
    .{ 0xFE10, 0xFE19 },
    .{ 0xFE30, 0xFE6F },
    .{ 0xFF00, 0xFF60 },
    .{ 0xFFE0, 0xFFE6 },
    .{ 0x1B000, 0x1B001 },
    .{ 0x1F300, 0x1F64F },
    .{ 0x1F900, 0x1F9FF },
    .{ 0x20000, 0x2FFFD },
    .{ 0x30000, 0x3FFFD },
};

/// Width of `s` in terminal columns. Malformed or truncated UTF-8 contributes
/// one column per offending byte and never errors.
pub fn visualWidth(s: []const u8) usize {
    var total: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        const len = std.unicode.utf8ByteSequenceLength(s[i]) catch {
            total += 1;
            i += 1;
            continue;
        };
        if (i + len > s.len) {
            total += 1;
            i += 1;
            continue;
        }
        const cp = std.unicode.utf8Decode(s[i .. i + len]) catch {
            total += 1;
            i += 1;
            continue;
        };
        total += codepointWidth(cp);
        i += len;
    }
    return total;
}

/// Width of one code point: 0, 1 or 2 columns.
pub fn codepointWidth(cp: u21) usize {
    if (cp < 0x20 or cp == 0x7F) return 0;
    for (zero_width) |range| {
        if (cp >= range[0] and cp <= range[1]) return 0;
    }
    for (double_width) |range| {
        if (cp >= range[0] and cp <= range[1]) return 2;
    }
    return 1;
}

/// Terminal width of `file`, or `null` when the sink has no width: not a
/// terminal, a failed query, or a zero column count.
pub fn terminalColumns(file: std.Io.File) ?usize {
    return switch (builtin.os.tag) {
        .linux => linuxColumns(file.handle),
        .windows => win_console.columns(file.handle),
        else => c_console.columns(file.handle),
    };
}

fn linuxColumns(fd: std.posix.fd_t) ?usize {
    var ws: std.posix.winsize = undefined;
    const rc = std.os.linux.ioctl(fd, std.os.linux.T.IOCGWINSZ, @intFromPtr(&ws));
    if (std.os.linux.errno(rc) != .SUCCESS) return null;
    return if (ws.col == 0) null else @as(usize, ws.col);
}

/// The libc-backed query, used on every POSIX target except Linux. Targets
/// whose `std.c.T` has no `IOCGWINSZ` (wasi, emscripten) report no width.
const c_has_winsize = @typeInfo(std.c.T) == .@"struct" and @hasDecl(std.c.T, "IOCGWINSZ");

const c_console = if (c_has_winsize) struct {
    fn columns(fd: std.posix.fd_t) ?usize {
        var ws: std.posix.winsize = undefined;
        const request: c_int = @intCast(std.c.T.IOCGWINSZ);
        if (std.c.ioctl(fd, request, @as(usize, @intFromPtr(&ws))) == -1) return null;
        return if (ws.col == 0) null else @as(usize, ws.col);
    }
} else struct {
    fn columns(fd: std.posix.fd_t) ?usize {
        _ = fd;
        return null;
    }
};

/// `std` has no `GetConsoleScreenBufferInfo`, so the binding lives here.
const win_console = if (builtin.os.tag == .windows) struct {
    const win = std.os.windows;

    const ConsoleScreenBufferInfo = extern struct {
        size: win.COORD,
        cursor: win.COORD,
        attributes: win.WORD,
        window: extern struct {
            left: i16,
            top: i16,
            right: i16,
            bottom: i16,
        },
        max_window: win.COORD,
    };

    extern "kernel32" fn GetConsoleScreenBufferInfo(
        h: win.HANDLE,
        info: *ConsoleScreenBufferInfo,
    ) callconv(.winapi) win.BOOL;

    fn columns(handle: win.HANDLE) ?usize {
        var info: ConsoleScreenBufferInfo = undefined;
        if (GetConsoleScreenBufferInfo(handle, &info) == .FALSE) return null;
        const span = @as(i32, info.window.right) - @as(i32, info.window.left) + 1;
        if (span > 0) return @intCast(span);
        const size = @as(i32, info.size.X);
        return if (size > 0) @intCast(size) else null;
    }
} else struct {
    fn columns(handle: std.Io.File.Handle) ?usize {
        _ = handle;
        return null;
    }
};

test "terminalColumns reports no error for a non-terminal sink" {
    // A missing or inconsistent terminal is reported as "no width", never as
    // an error, so the renderer keeps its configured width.
    if (terminalColumns(std.Io.File.stdin())) |cols| {
        try std.testing.expect(cols > 0);
    }
}

fn expectCodepoint(cp: u21, expected: usize) !void {
    try std.testing.expectEqual(expected, codepointWidth(cp));
}

test "visualWidth ascii" {
    try std.testing.expectEqual(@as(usize, 0), visualWidth(""));
    try std.testing.expectEqual(@as(usize, 5), visualWidth("hello"));
    try std.testing.expectEqual(@as(usize, 10), visualWidth("-h, --help"));
}

test "visualWidth wide and narrow multibyte" {
    try std.testing.expectEqual(@as(usize, 6), visualWidth("日本語"));
    try std.testing.expectEqual(@as(usize, 5), visualWidth("héllo"));
    try std.testing.expectEqual(@as(usize, 2), visualWidth("。"));
    try std.testing.expectEqual(@as(usize, 2), visualWidth("Ａ"));
    try std.testing.expectEqual(@as(usize, 2), visualWidth("😀"));
}

test "visualWidth combining and zero width" {
    try std.testing.expectEqual(@as(usize, 1), visualWidth("a\u{0301}"));
    try std.testing.expectEqual(@as(usize, 2), visualWidth("日\u{0301}"));
    try std.testing.expectEqual(@as(usize, 0), visualWidth("\u{200B}"));
    try std.testing.expectEqual(@as(usize, 0), visualWidth("\t"));
}

test "visualWidth malformed utf8" {
    try std.testing.expectEqual(@as(usize, 1), visualWidth("\xff"));
    try std.testing.expectEqual(@as(usize, 3), visualWidth("a\xffb"));
    try std.testing.expectEqual(@as(usize, 2), visualWidth("\xe3\x81"));
    try std.testing.expectEqual(@as(usize, 1), visualWidth("\x80"));
}

test "codepointWidth control points" {
    try expectCodepoint(0x00, 0);
    try expectCodepoint(0x1F, 0);
    try expectCodepoint(0x20, 1);
    try expectCodepoint(0x7E, 1);
    try expectCodepoint(0x7F, 0);
    try expectCodepoint(0xA0, 1);
}

test "codepointWidth zero width ranges" {
    try expectCodepoint(0x0300, 0);
    try expectCodepoint(0x02FF, 1);
    try expectCodepoint(0x036F, 0);
    try expectCodepoint(0x0370, 1);

    try expectCodepoint(0x1AB0, 0);
    try expectCodepoint(0x1AAF, 1);
    try expectCodepoint(0x1AFF, 0);
    try expectCodepoint(0x1B00, 1);

    try expectCodepoint(0x1DC0, 0);
    try expectCodepoint(0x1DBF, 1);
    try expectCodepoint(0x1DFF, 0);
    try expectCodepoint(0x1E00, 1);

    try expectCodepoint(0x200B, 0);
    try expectCodepoint(0x200A, 1);
    try expectCodepoint(0x200F, 0);
    try expectCodepoint(0x2010, 1);

    try expectCodepoint(0x2060, 0);
    try expectCodepoint(0x205F, 1);
    try expectCodepoint(0x2064, 0);
    try expectCodepoint(0x2065, 1);

    try expectCodepoint(0x20D0, 0);
    try expectCodepoint(0x20CF, 1);
    try expectCodepoint(0x20FF, 0);
    try expectCodepoint(0x2100, 1);

    try expectCodepoint(0xFE20, 0);
    try expectCodepoint(0xFE1F, 1);
    try expectCodepoint(0xFE2F, 0);
    try expectCodepoint(0xFE30, 2);

    try expectCodepoint(0xFEFF, 0);
    try expectCodepoint(0xFEFE, 1);
    try expectCodepoint(0xFF00, 2);
}

test "codepointWidth double width ranges" {
    try expectCodepoint(0x1100, 2);
    try expectCodepoint(0x10FF, 1);
    try expectCodepoint(0x115F, 2);
    try expectCodepoint(0x1160, 1);

    try expectCodepoint(0x2E80, 2);
    try expectCodepoint(0x2E7F, 1);
    try expectCodepoint(0x303E, 2);
    try expectCodepoint(0x303F, 1);

    try expectCodepoint(0x3041, 2);
    try expectCodepoint(0x3040, 1);
    try expectCodepoint(0x33FF, 2);
    try expectCodepoint(0x3400, 2);

    try expectCodepoint(0x4DBF, 2);
    try expectCodepoint(0x4DC0, 1);
    try expectCodepoint(0x4E00, 2);
    try expectCodepoint(0x4DFF, 1);
    try expectCodepoint(0x9FFF, 2);
    try expectCodepoint(0xA000, 2);

    try expectCodepoint(0xA4CF, 2);
    try expectCodepoint(0xA4D0, 1);
    try expectCodepoint(0xA960, 2);
    try expectCodepoint(0xA95F, 1);
    try expectCodepoint(0xA97F, 2);
    try expectCodepoint(0xA980, 1);

    try expectCodepoint(0xAC00, 2);
    try expectCodepoint(0xABFF, 1);
    try expectCodepoint(0xD7A3, 2);
    try expectCodepoint(0xD7A4, 1);

    try expectCodepoint(0xF900, 2);
    try expectCodepoint(0xF8FF, 1);
    try expectCodepoint(0xFAFF, 2);
    try expectCodepoint(0xFB00, 1);

    try expectCodepoint(0xFE10, 2);
    try expectCodepoint(0xFE0F, 1);
    try expectCodepoint(0xFE19, 2);
    try expectCodepoint(0xFE1A, 1);
    try expectCodepoint(0xFE30, 2);
    try expectCodepoint(0xFE6F, 2);
    try expectCodepoint(0xFE70, 1);

    try expectCodepoint(0xFF00, 2);
    try expectCodepoint(0xFF60, 2);
    try expectCodepoint(0xFF61, 1);
    try expectCodepoint(0xFFE0, 2);
    try expectCodepoint(0xFFDF, 1);
    try expectCodepoint(0xFFE6, 2);
    try expectCodepoint(0xFFE7, 1);

    try expectCodepoint(0x1B000, 2);
    try expectCodepoint(0x1AFFF, 1);
    try expectCodepoint(0x1B001, 2);
    try expectCodepoint(0x1B002, 1);

    try expectCodepoint(0x1F300, 2);
    try expectCodepoint(0x1F2FF, 1);
    try expectCodepoint(0x1F64F, 2);
    try expectCodepoint(0x1F650, 1);
    try expectCodepoint(0x1F900, 2);
    try expectCodepoint(0x1F8FF, 1);
    try expectCodepoint(0x1F9FF, 2);
    try expectCodepoint(0x1FA00, 1);

    try expectCodepoint(0x20000, 2);
    try expectCodepoint(0x1FFFF, 1);
    try expectCodepoint(0x2FFFD, 2);
    try expectCodepoint(0x2FFFE, 1);
    try expectCodepoint(0x30000, 2);
    try expectCodepoint(0x3FFFD, 2);
    try expectCodepoint(0x3FFFE, 1);
}
