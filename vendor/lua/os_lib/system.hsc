package lua_os

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import time from "std:time"
import time_zones from "std:time_zones"

/*
 * The port's own: what loslib.c and liolib.c take from the C library and std:os doesn't offer yet, as the smallest
 * pieces over each system's own calls (std:os's where it has them). What std:os should offer in their place:
 *
 * - A file's position: seek and tell (sys_seek), for files and an error for pipes and consoles.
 * - The process's CPU time (sys_clock), as C's clock() gives it.
 * - The local time zone (local_offset): the offset from UTC, whether it's daylight saving time and the zone's name at
 *   an instant, as C's localtime gives them, from the system's settings (Windows) or TZ and /etc/localtime (elsewhere).
 * - A command run through the system's shell, sharing the caller's standard streams, with how it ended: exit code or
 *   signal (sys_system, C's system).
 * - A command run through the shell with a pipe to its standard input or from its standard output, waited on when the
 *   pipe is closed (sys_popen and sys_pclose, POSIX's popen and pclose).
 * - errno's numbers for an OsError (errno_of), or the error kept as the system's code, for luaL_fileresult's third
 *   result.
 */

// C's errno values, as glibc numbers them (Upstream: the C library's own, which differ between systems)

/** No such file or directory. */
ENOENT :: 2
/** Input/output error. */
EIO :: 5
/** Bad file descriptor: a read from a file not open for reading, or a write to one not open for writing. */
EBADF :: 9
/** Cannot allocate memory. */
ENOMEM :: 12
/** Permission denied. */
EACCES :: 13
/** File exists. */
EEXIST :: 17
/** Not a directory. */
ENOTDIR :: 20
/** Is a directory. */
EISDIR :: 21
/** Invalid argument. */
EINVAL :: 22
/** No space left on device: a write to a full disk (or Linux's /dev/full). */
ENOSPC :: 28
/** Illegal seek: a seek on a pipe or a terminal. */
ESPIPE :: 29
/** Broken pipe: a write to a pipe no one reads. */
EPIPE :: 32
/** Function not implemented. */
ENOSYS :: 38
/** Directory not empty. */
ENOTEMPTY :: 39
/** Wrong medium type. */
EMEDIUMTYPE :: 124

/**
 * The errno a C library would set for err, glibc's numbers.
 *
 * @return A positive errno: EIO for Other, whose system code isn't kept.
 */
errno_of :: fn(err : os.OsError) -> i32 {
    match err {
        case .NotFound => return ENOENT
        case .AccessDenied => return EACCES
        case .AlreadyExists => return EEXIST
        case .NotADirectory => return ENOTDIR
        case .IsADirectory => return EISDIR
        case .DirectoryNotEmpty => return ENOTEMPTY
        case .InvalidPath => return EINVAL
        case .InvalidName => return EINVAL
        case .OutOfMemory => return ENOMEM
        case .WrongType => return EMEDIUMTYPE
        case .Unsupported => return ENOSYS
        case .Other => return EIO
    }
}

/**
 * C's strerror for the errno values the port sets, worded as glibc's.
 *
 * @param en A positive errno.
 * @return The text, a constant; "Unknown error" for a number the port never sets.
 */
errno_text :: fn(en : i32) -> string {
    if en == ENOENT {
        return "No such file or directory"
    }
    else if en == EIO {
        return "Input/output error"
    }
    else if en == EBADF {
        return "Bad file descriptor"
    }
    else if en == ENOMEM {
        return "Cannot allocate memory"
    }
    else if en == EACCES {
        return "Permission denied"
    }
    else if en == EEXIST {
        return "File exists"
    }
    else if en == ENOTDIR {
        return "Not a directory"
    }
    else if en == EISDIR {
        return "Is a directory"
    }
    else if en == EINVAL {
        return "Invalid argument"
    }
    else if en == ENOSPC {
        return "No space left on device"
    }
    else if en == ESPIPE {
        return "Illegal seek"
    }
    else if en == EPIPE {
        return "Broken pipe"
    }
    else if en == ENOSYS {
        return "Function not implemented"
    }
    else if en == ENOTEMPTY {
        return "Directory not empty"
    }
    else if en == EMEDIUMTYPE {
        return "Wrong medium type"
    }
    return "Unknown error"
}

/** C's SEEK_SET, SEEK_CUR and SEEK_END: where sys_seek's offset counts from. */
SEEK_SET :: 0
SEEK_CUR :: 1
SEEK_END :: 2

/**
 * How a command run through the shell ended, as luaL_execresult takes it after l_inspectstat: what is "exit" or
 * "signal", stat the exit code or the signal's number; en is an errno when it couldn't be run at all (stat -1).
 */
ShellStatus :: struct {
    stat : i32,
    what : string,
    en : i32,
}

/** A command started with a pipe (sys_popen): the parent's end of the pipe, and the child to wait for. */
ShellPipe :: struct {
    /** The parent's end: read from for "r", written to for "w". */
    file : os.File,
    /** The child: its process handle on Windows, its process ID elsewhere. */
    child : u64,
}

/**
 * Starts a command through the shell, its standard output (reading) or input (writing) a pipe to the caller.
 *
 * @param command The command, as the shell takes it.
 * @param writing True for "w": the caller writes the command's standard input.
 * @return pipe The pipe's end and the child, when en is 0.
 * @return en 0 when it started; otherwise an errno (ENOSYS where there's no shell).
 */
// Upstream: none; liolib.c's l_popen, POSIX's popen
sys_popen :: fn(command : string, writing : bool) -> (pipe : ShellPipe, en : i32) {
    #if OS == .Windows {
        return windows_popen(command, writing)
    }
    #else_if OS == .Linux || OS == .Mac {
        return posix_popen(command, writing)
    }
    #else {
        return ShellPipe.{}, ENOSYS
    }
}

/**
 * Closes a pipe from sys_popen and waits for its command to end.
 *
 * @return How the command ended (l_pclose and l_inspectstat).
 */
// Upstream: none; liolib.c's l_pclose, POSIX's pclose
sys_pclose :: fn(pipe : ShellPipe) -> ShellStatus {
    os.close(pipe.file)
    #if OS == .Windows {
        return windows_wait(cast[rawptr](pipe.child))
    }
    #else_if OS == .Linux || OS == .Mac {
        return posix_wait(pipe.child)
    }
    #else {
        return ShellStatus.{stat = -1, what = "exit", en = ENOSYS}
    }
}

/**
 * Runs a command through the shell (cmd.exe /c on Windows, /bin/sh -c elsewhere), sharing the caller's standard
 * input, output and error, and waits for it to end.
 *
 * @param given The command, as the shell takes it; it ends at its first '\0', as C's string does.
 * @return How it ended (l_system, then l_inspectstat).
 */
// Upstream: none; loslib.c's l_system, C's system
sys_system :: fn(given : string) -> ShellStatus {
    command :: c_string(given)
    #if OS == .Windows {
        process, en :: windows_spawn(command, null, null, null)
        if en != 0 {
            return ShellStatus.{stat = -1, what = "exit", en = en}
        }
        return windows_wait(process)
    }
    #else_if OS == .Linux || OS == .Mac {
        child, en :: posix_spawn_shell(command, -1, -1)
        if en != 0 {
            return ShellStatus.{stat = -1, what = "exit", en = en}
        }
        return posix_wait(child)
    }
    #else {
        return ShellStatus.{stat = -1, what = "exit", en = ENOSYS}
    }
}

/**
 * Whether there's a shell to run commands with (C's system(NULL)): COMSPEC's program, or cmd.exe, on Windows;
 * /bin/sh elsewhere.
 */
sys_has_shell :: fn() -> bool {
    #if OS == .Windows {
        comspec :: windows_comspec()
        defer strings.free_string(comspec)
        return os.exists(comspec)
    }
    #else_if OS == .Linux || OS == .Mac {
        return os.exists("/bin/sh")
    }
    #else {
        return false
    }
}

/**
 * Moves an open file's position (C's fseek and ftell, past the stream's buffer).
 *
 * @param file A file std:os opened.
 * @param offset Bytes from where whence says, negative backwards.
 * @param whence SEEK_SET, SEEK_CUR or SEEK_END.
 * @return position The new position, in bytes from the start, when en is 0.
 * @return en 0 when it moved; otherwise an errno: ESPIPE for a pipe or a terminal, EINVAL for a position before the
 *     start.
 */
// Upstream: none; liolib.c's l_fseek and l_ftell over the C library's
sys_seek :: fn(file : os.File, offset : i64, whence : i32) -> (position : i64, en : i32) {
    #if OS == .Windows {
        if GetFileType(cast[rawptr](file.handle)) != FILE_TYPE_DISK {
            return 0, ESPIPE
        }
        position : i64 = 0
        if SetFilePointerEx(cast[rawptr](file.handle), offset, &position, cast[u32](whence)) == 0 {
            code :: os.GetLastError()
            // ERROR_NEGATIVE_SEEK
            if code == 131 {
                return 0, EINVAL
            }
            return 0, errno_of(os.error_of(code))
        }
        return position, 0
    }
    #else_if OS == .Linux {
        result :: runtime.linux_syscall(SYS_LSEEK, file.handle, cast[u64](offset), cast[u64](whence))
        if os.failed(result) {
            return 0, cast[i32](0 - result)
        }
        return cast[i64](result), 0
    }
    #else_if OS == .Mac {
        result :: c_lseek(cast[i32](file.handle), offset, whence)
        if result < 0 {
            return 0, os.errno_location()^
        }
        return result, 0
    }
    #else {
        return 0, ENOSYS
    }
}

/**
 * s as a C function taking it as a string sees it: up to its first '\0', or all of it when it has none.
 *
 * @return A view of s, from its start.
 */
// Upstream: none; a const char * ends at its '\0'
c_string :: fn(s : string) -> string {
    for i in 0..<s.count {
        if s[i] == '\0' {
            return s[0..<i]
        }
    }
    return s
}

/**
 * The process's standard input (0), output (1) or error (2) as a File, which mustn't be closed.
 *
 * @return file The file: descriptor which on Linux and macOS, GetStdHandle's handle on Windows.
 * @return ok False when the process has none (Windows: no console and no redirection) or the target has no such
 *     files; file is then the zero File.
 */
// Upstream: none; C's stdin, stdout and stderr
sys_standard_file :: fn(which : i32) -> (file : os.File, ok : bool) {
    #if OS == .Windows {
        handle :: os.GetStdHandle(
            if which == 0 { os.STD_INPUT_HANDLE } else if which == 1 { STD_OUTPUT_HANDLE } else { STD_ERROR_HANDLE }
        )
        if handle == null || cast[u64](handle) == os.INVALID_HANDLE {
            return os.File.{}, false
        }
        return os.File.{handle = cast[u64](handle)}, true
    }
    #else_if OS == .Linux || OS == .Mac {
        return os.File.{handle = cast[u64](which)}, true
    }
    #else {
        return os.File.{}, false
    }
}

/**
 * Whether file is a Windows console, which gives a typed line ending in "\r\n" (C's text mode reads it as "\n").
 *
 * @return False on other systems, whose terminals end a line in "\n" alone.
 */
// Upstream: none; the UCRT's text mode
sys_is_console :: fn(file : os.File) -> bool {
    #if OS == .Windows {
        mode : u32 = 0
        return os.GetConsoleMode(cast[rawptr](file.handle), &mode) != 0
    }
    #else {
        return false
    }
}

/**
 * Writes all of bytes to file, as C's stdio writes a buffer out (the system's write, again until all is written),
 * keeping the system's reason for a failure, which std:os's OsError doesn't (a full disk is Other there).
 *
 * @return 0 when all was written; otherwise an errno: ENOSPC for a full disk, EPIPE for a pipe no one reads, EBADF
 *     for a file not open for writing, EIO for what has no closer match.
 */
// Upstream: none; the C library's write
sys_write :: fn(file : os.File, bytes : string) -> i32 {
    done : usize = 0
    loop {
        if done >= bytes.count {
            break
        }
        rest :: bytes.count - done
        #if OS == .Windows {
            written : u32 = 0
            asked :: if rest > 0x4000_0000 { cast[usize](0x4000_0000) } else { rest }
            if os.WriteFile(
                cast[rawptr](file.handle),
                cast[rawptr](bytes.data) + done,
                cast[u32](asked),
                &written,
                null
            )
                == 0 {
                code :: os.GetLastError()
                // ERROR_HANDLE_DISK_FULL and ERROR_DISK_FULL; ERROR_BROKEN_PIPE and ERROR_NO_DATA; ERROR_INVALID_HANDLE
                if code == 39 || code == 112 {
                    return ENOSPC
                }
                if code == 109 || code == 232 {
                    return EPIPE
                }
                if code == 6 {
                    return EBADF
                }
                return errno_of(os.error_of(code))
            }
            if written == 0 {
                return EIO
            }
            done += cast[usize](written)
        }
        #else_if OS == .Linux {
            result :: runtime.linux_syscall(
                os.SYS_WRITE,
                file.handle,
                cast[u64](bytes.data) + cast[u64](done),
                cast[u64](rest)
            )
            if os.failed(result) {
                en :: cast[i32](0 - result)
                // EINTR: a signal came first
                if en == 4 {
                    continue
                }
                return en
            }
            if result == 0 {
                return EIO
            }
            done += cast[usize](result)
        }
        #else_if OS == .Mac {
            result :: os.c_write(cast[i32](file.handle), cast[rawptr](bytes.data) + done, rest)
            if result < 0 {
                en :: os.errno_location()^
                if en == 4 {
                    continue
                }
                return en
            }
            if result == 0 {
                return EIO
            }
            done += cast[usize](result)
        }
        #else {
            return ENOSYS
        }
    }
    return 0
}

/**
 * A new file open to read and write that the system deletes once it's closed (C's tmpfile): on Linux and macOS it's
 * deleted at once, as glibc's is, and lives on while open; on Windows it's opened to be deleted on close
 * (FILE_FLAG_DELETE_ON_CLOSE), so it also goes when the process ends without closing it, as the UCRT's goes at exit.
 *
 * @param folder Where it's made: the system's folder for temporary files when empty, the default (a test gives
 *     its own).
 * @return file The file, which the caller closes, when en is 0.
 * @return en 0, or an errno for why it couldn't be made.
 */
// Upstream: none; C's tmpfile
sys_tmpfile :: fn(folder := "") -> (file : os.File, en : i32) {
    made : os.TemporaryFile
    match os.make_temporary_file("lua", folder) {
        case Ok(temporary) => made = temporary
        case Error(error) => return os.File.{}, errno_of(error)
    }
    defer strings.free_string(made.path)
    #if OS == .Windows {
        units, path_error :: os.wide_path(made.path)
        if path_error != null {
            os.close(made.file)
            _ = os.delete_file(made.path)
            return os.File.{}, errno_of(path_error or_else .Other)
        }
        defer os.free_wide(units)
        // FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, sharing with the handle that made it until it's closed
        handle :: os.CreateFileW(
            cast[rawptr](units.data),
            os.GENERIC_READ | os.GENERIC_WRITE,
            os.FILE_SHARE_ALL,
            null,
            os.OPEN_EXISTING,
            0x100 | 0x0400_0000,
            null
        )
        code :: os.GetLastError()
        os.close(made.file)
        if cast[u64](handle) == os.INVALID_HANDLE {
            _ = os.delete_file(made.path)
            return os.File.{}, errno_of(os.error_of(code))
        }
        return os.File.{handle = cast[u64](handle)}, 0
    }
    #else {
        _ = os.delete_file(made.path)
        return made.file, 0
    }
}

/**
 * The CPU time the process has used, in seconds (C's clock() / CLOCKS_PER_SEC).
 *
 * Upstream: the C library's clock, which on Windows (the UCRT's) is wall time since the process started; here it's
 * CPU time everywhere, as POSIX's clock is: user and system time, every thread's.
 *
 * @return Seconds, from 0; -1 where it can't be read (C's (clock_t)-1).
 */
// Upstream: none; C's clock
sys_clock :: fn() -> f64 {
    #if OS == .Windows {
        creation : u64 = 0
        exited : u64 = 0
        kernel : u64 = 0
        user : u64 = 0
        if GetProcessTimes(GetCurrentProcess(), &creation, &exited, &kernel, &user) == 0 {
            return -1
        }
        // FILETIMEs count 100-nanosecond intervals
        return cast[f64](kernel + user) / 1.0e7
    }
    #else_if OS == .Linux {
        spec : TimeSpec
        if os.failed(runtime.linux_syscall(SYS_CLOCK_GETTIME, CLOCK_PROCESS_CPUTIME_ID, cast[u64](&spec))) {
            return -1
        }
        return cast[f64](spec.seconds) + cast[f64](spec.nanos) / 1.0e9
    }
    #else_if OS == .Mac {
        spec : TimeSpec
        if c_clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &spec) != 0 {
            return -1
        }
        return cast[f64](spec.seconds) + cast[f64](spec.nanos) / 1.0e9
    }
    #else {
        return -1
    }
}

/** POSIX's struct timespec. */
TimeSpec :: struct {
    seconds : i64,
    nanos : i64,
}

/** The most bytes of a time zone's name local_offset keeps. */
ZONE_NAME_BYTES :: 64

/** The local time zone at an instant: what C's localtime and strftime's %Z and %z take from it. */
LocalOffset :: struct {
    /** Seconds east of UTC: local time is UTC plus this. */
    offset : i64,
    /** Whether it's daylight saving time (tm_isdst), as the zone says: Europe/Dublin's is in winter, an hour behind. */
    isdst : bool,
    /** The zone's name or abbreviation (tm_zone, tzname), its first namelen bytes. */
    name : u8[ZONE_NAME_BYTES],
    namelen : usize,
    /**
     * Whether it comes from a TZ rule rather than a zone file (ZoneSource Rule or Fixed), which glibc applies to the
     * time's UTC date: then localtime fails, as glibc's, when the UTC year doesn't fit an int, even if the local year
     * does.
     */
    from_rule : bool,
}

/** Where a TimeZoneCache's zone comes from. */
ZoneSource :: enum {
    /** A fixed offset and name (TimeZoneCache.fixed_offset and name): UTC, or what a TZ that didn't parse gave. */
    Fixed,
    /** A zone file, parsed into TimeZoneCache.zone. */
    File,
    /** A POSIX rule from TZ, as "EST5EDT,M3.2.0,M11.1.0", in TimeZoneCache.rule. */
    Rule,
}

/**
 * A state's local time zone as last read, so the zone file is read once rather than at every os.date and os.time
 * (glibc's tzset state): read again only when TZ's value changes, as glibc's tzset does. Also mktime's guess. Lives
 * in a userdata in the state's registry (loslib.hsc's time_zone_cache), and is freed with free_time_zone_cache.
 *
 * Upstream: the C library's, one for the whole process; here one for each state. On Windows the zone comes from the
 * system at every call, and only mktime_offset is used.
 */
TimeZoneCache :: struct {
    /** Whether a zone was read: false until the first call, which reads it. */
    loaded : bool,
    /** Whether TZ was set when the zone was read; tz is its value then (owned, freed with the cache). */
    tz_set : bool,
    tz : string,
    /** Which of the fields below the zone is. */
    source : ZoneSource,
    /** The parsed zone file, with source File (owned: freed with the cache). */
    zone : time_zones.Zone,
    /** The rule, with source Rule. */
    rule : time_zones.Rule,
    /** Seconds east of UTC, with source Fixed. */
    fixed_offset : i64,
    /** The name, with source Fixed: its first namelen bytes. */
    name : u8[ZONE_NAME_BYTES],
    namelen : usize,
    /**
     * mktime's first guess at how far UTC is ahead of the local time asked for, in seconds: what it was at the last
     * mktime's result (glibc's localtime_offset), 0 before the first. In a spring-forward gap, it decides which side
     * the result falls on, as glibc's does.
     */
    mktime_offset : i64,
}

/** Frees what cache owns (its TZ value and zone), leaving it unread, as a new one. */
free_time_zone_cache :: fn(cache : ptr[mut TimeZoneCache]) {
    if cache.tz_set {
        strings.free_string(cache.tz)
    }
    if cache.loaded && cache.source == .File {
        time_zones.free_zone(&cache.zone)
    }
    cache.loaded = false
    cache.tz_set = false
    cache.tz = ""
    cache.source = .Fixed
}

/** Sets o's name to text, cut to ZONE_NAME_BYTES. */
set_zone_name :: fn(o : ptr[mut LocalOffset], text : string) {
    n : usize = 0
    for byte in string_bytes(text) {
        if n >= ZONE_NAME_BYTES {
            break
        }
        o.name[n] = byte
        n += 1
    }
    o.namelen = n
}

/**
 * The local time zone at the instant t (C's localtime, past its conversion to fields): on Windows the system's zone,
 * with its daylight saving rule for t's year (outside 1601 to 30827, standard time); elsewhere TZ when it's set (a
 * zone file's name or path, or a POSIX rule) and /etc/localtime when it isn't, read into cache once and again only
 * when TZ's value changes, as glibc's tzset (refresh_time_zone).
 *
 * @param cache The state's zone as last read; read again first when TZ changed. Unused on Windows.
 * @param t Seconds since the epoch, as l_localtime bounds them (|t| <= MOST_TIME), so t plus an offset can't overflow.
 * @return The offset there; on Windows UTC, named "UTC", when the system's zone can't be read.
 */
// Upstream: none; C's localtime_r
local_offset :: fn(cache : ptr[mut TimeZoneCache], t : i64) -> LocalOffset {
    result := LocalOffset.{}
    set_zone_name(&result, "UTC")
    #if OS == .Windows {
        info : TimeZoneInformation
        if GetTimeZoneInformation(&info) == 0xffffffff {
            return result
        }
        standard :: -cast[i64](info.bias) * 60
        result.offset = standard
        hasdst :: info.daylight_date.month != 0 && info.daylight_bias != 0
        set_wide_name(&result, info.standard_name[..])
        moment :: time.utc(time.Instant.{seconds = t, nanos = 0})
        if moment.year < 1601 || moment.year > 30827 {
            return result
        }
        utc_time := SystemTime.{
            year = cast[u16](moment.year),
            month = cast[u16](moment.month),
            day_of_week = 0,
            day = cast[u16](moment.day),
            hour = cast[u16](moment.hour),
            minute = cast[u16](moment.minute),
            second = cast[u16](moment.second),
            milliseconds = 0,
        }
        local_time := SystemTime.{}
        if SystemTimeToTzSpecificLocalTime(null, &utc_time, &local_time) == 0 {
            return result
        }
        local_seconds :: time.days_from_civil(
            cast[i64](local_time.year),
            cast[int](local_time.month),
            cast[int](local_time.day)
        )
            * time.SECONDS_PER_DAY
            + cast[i64](local_time.hour) * 3600
            + cast[i64](local_time.minute) * 60
            + cast[i64](local_time.second)
        result.offset = local_seconds - t
        if hasdst && result.offset != standard {
            result.isdst = true
            set_wide_name(&result, info.daylight_name[..])
        }
        return result
    }
    #else {
        refresh_time_zone(cache)
        match cache.source {
            case .File => {
                offset, dst, abbreviation :: time_zones.offset_of(&cache.zone, time.Instant.{seconds = t, nanos = 0})
                result.offset = cast[i64](offset)
                result.isdst = dst
                set_zone_name(&result, abbreviation)
            }
            case .Rule => {
                rule := &cache.rule
                dst :: rule_is_dst(rule, t)
                result.offset = cast[i64](if dst { rule.daylight_offset } else { rule.standard_offset })
                result.isdst = dst
                if dst {
                    set_zone_name(&result, string_of(&rule.daylight[0], min(rule.daylight_bytes, rule.daylight.count)))
                }
                else {
                    set_zone_name(&result, string_of(&rule.standard[0], min(rule.standard_bytes, rule.standard.count)))
                }
            }
            case .Fixed => {
                result.offset = cache.fixed_offset
                set_zone_name(&result, string_of(&cache.name[0], cache.namelen))
            }
        }
        result.from_rule = cache.source != .File
        return result
    }
}

/** Where zone files are when TZ names one by a relative path (glibc's TZDIR). */
ZONE_FOLDER :: "/usr/share/zoneinfo"

/** The zone file used when TZ isn't set (glibc's TZDEFAULT). */
DEFAULT_ZONE :: "/etc/localtime"

/**
 * Reads the local time zone into cache again if TZ's value isn't the one it was read with, or it was never read
 * (glibc's tzset_internal): TZ set to "" is "Universal"; a ':' before it is dropped; then it names a zone file, by its
 * path or under ZONE_FOLDER, or is a POSIX rule; unset, the zone is DEFAULT_ZONE's. When neither reads, it's UTC,
 * named "UTC", for an unset, ":" or DEFAULT_ZONE TZ, and otherwise what glibc makes of the rule's start: the name, when
 * it has at least 3 letters (or is in <>), and the offset after it, if there is one (TZ=garbage is UTC named
 * "garbage", TZ=Foo/Bar UTC named "Foo", TZ=ab UTC named "").
 *
 * The zone file isn't checked for changes while TZ stays the same (glibc stats it at each mktime when TZ is unset).
 */
// Upstream: none; glibc's tzset_internal and __tzfile_read
refresh_time_zone :: fn(cache : ptr[mut TimeZoneCache]) {
    value := ""
    set := false
    match os.get_environment("TZ") {
        case Ok(found) => {
            value = found
            set = true
        }
        case Error(_) => {}
    }
    if cache.loaded && set == cache.tz_set && (!set || value == cache.tz) {
        if set {
            strings.free_string(value)
        }
        return void
    }
    free_time_zone_cache(cache)
    cache.loaded = true
    cache.tz_set = set
    cache.tz = value
    cache.source = .Fixed
    cache.fixed_offset = 0
    cache.namelen = 0
    tz := DEFAULT_ZONE
    if set {
        tz = if value.count == 0 { "Universal" } else { value }
        if tz.count > 0 && tz[0] == ':' {
            tz = tz[1..]
        }
    }
    if tz.count > 0 && read_zone_file(cache, tz) {
        return void
    }
    if tz.count == 0 || tz == DEFAULT_ZONE {
        set_fixed_name(cache, "UTC")
        return void
    }
    match time_zones.parse_rule(string_bytes(tz)) {
        case Some(rule) => {
            cache.rule = rule
            cache.source = .Rule
        }
        case None => {
            // Upstream: glibc keeps what parsed of the rule's start, standard time's name and offset
            at : usize = 0
            name : u8[time_zones.NAME_BYTES]
            match time_zones.name_at(string_bytes(tz), &at, &name) {
                case Some(count) => {
                    set_fixed_name(cache, string_of(&name[0], min(count, name.count)))
                    match time_zones.offset_at(string_bytes(tz), &at) {
                        case Some(west) => cache.fixed_offset = -cast[i64](west)
                        case None => {}
                    }
                }
                case None => {}
            }
        }
    }
}

/** Reads the zone file tz names (a path, or a name under ZONE_FOLDER) into cache: whether it read and parsed. */
read_zone_file :: fn(cache : ptr[mut TimeZoneCache], tz : string) -> bool {
    path := tz
    joined := !(tz.count > 0 && tz[0] == '/')
    if joined {
        path = strings.format("%/%", ZONE_FOLDER, tz) or_else ""
    }
    defer {
        if joined {
            strings.free_string(path)
        }
    }
    match os.read_entire_file(path) {
        case Ok(bytes) => {
            defer strings.free_string(bytes)
            match time_zones.parse_zone(string_bytes(bytes)) {
                case Ok(parsed) => {
                    cache.zone = parsed
                    cache.source = .File
                    return true
                }
                case Error(_) => return false
            }
        }
        case Error(_) => return false
    }
}

/** Sets cache's fixed zone's name to text, cut to ZONE_NAME_BYTES. */
set_fixed_name :: fn(cache : ptr[mut TimeZoneCache], text : string) {
    n : usize = 0
    for byte in string_bytes(text) {
        if n >= ZONE_NAME_BYTES {
            break
        }
        cache.name[n] = byte
        n += 1
    }
    cache.namelen = n
}

/**
 * Whether t is in daylight saving time under a TZ rule, as glibc's __tz_compute decides it: the year's changes are
 * those of t's year in UTC, and for a year before 1971 they're placed in 1970 (glibc's compute_change starts every such
 * year at the epoch), so before 1970 a northern rule is never in daylight saving time and a southern one (ending
 * earlier in the year than it starts) always is.
 *
 * @param t Seconds since the epoch, |t| <= MOST_TIME.
 */
// Upstream: none; glibc's compute_change and __tz_compute
rule_is_dst :: fn(rule : ptr[time_zones.Rule], t : i64) -> bool {
    if !rule.has_dst {
        return false
    }
    year, month, day :: time.civil_from_days(time.floor_divide(t, time.SECONDS_PER_DAY))
    january_first :: time.days_from_civil(year, 1, 1) * time.SECONDS_PER_DAY
    base : i64 = if year > 1970 { january_first } else { 0 }
    // Each change in UTC: its local time, less the offset of the time before it
    starts :: time_zones.rule_moment(&rule.start, year) - january_first + base - cast[i64](rule.standard_offset)
    ends :: time_zones.rule_moment(&rule.end, year) - january_first + base - cast[i64](rule.daylight_offset)
    if starts > ends {
        return t < ends || t >= starts
    }
    return t >= starts && t < ends
}

#if OS == .Windows {
    /** SetFilePointerEx: moves a file's position. */
    SetFilePointerEx #foreign(os.KERNEL32) : fn(
        file : rawptr,
        distance : i64,
        position : ptr[mut i64],
        method : u32
    ) -> i32 : ---
    /** GetFileType: FILE_TYPE_DISK for a file, FILE_TYPE_CHAR for a console, FILE_TYPE_PIPE for a pipe. */
    GetFileType #foreign(os.KERNEL32) : fn(file : rawptr) -> u32 : ---
    /** GetCurrentProcess: the pseudo-handle of the calling process, which isn't closed. */
    GetCurrentProcess #foreign(os.KERNEL32) : fn() -> rawptr : ---
    /** GetProcessTimes: a process's times, as FILETIMEs (100-nanosecond intervals). */
    GetProcessTimes #foreign(os.KERNEL32) : fn(
        process : rawptr,
        creation : ptr[mut u64],
        exited : ptr[mut u64],
        kernel : ptr[mut u64],
        user : ptr[mut u64]
    ) -> i32 : ---
    /** GetTimeZoneInformation: the system's time zone; 0xffffffff on failure. */
    GetTimeZoneInformation #foreign(os.KERNEL32) : fn(information : ptr[mut TimeZoneInformation]) -> u32 : ---
    /** SystemTimeToTzSpecificLocalTime: a UTC time in a zone (null for the system's), its rules for that year. */
    SystemTimeToTzSpecificLocalTime #foreign(os.KERNEL32) : fn(
        zone : rawptr,
        utc : ptr[SystemTime],
        local : ptr[mut SystemTime]
    ) -> i32 : ---
    /** DuplicateHandle: copies a handle, here to make an inheritable one of a standard handle. */
    DuplicateHandle #foreign(os.KERNEL32) : fn(
        source_process : rawptr,
        source : rawptr,
        target_process : rawptr,
        target : ptr[mut rawptr],
        access : u32,
        inherit : i32,
        options : u32
    ) -> i32 : ---

    /** GetFileType's result for a file on disk. */
    FILE_TYPE_DISK : u32 : 1
    /** DuplicateHandle's option to give the copy the source's access. */
    DUPLICATE_SAME_ACCESS : u32 : 2
    /** GetStdHandle's standard output, (DWORD)-11, and standard error, (DWORD)-12. */
    STD_OUTPUT_HANDLE : u32 : 0xfffffff5
    STD_ERROR_HANDLE : u32 : 0xfffffff4

    /** SYSTEMTIME. */
    SystemTime :: struct {
        year         : u16,
        month        : u16,
        day_of_week  : u16,
        day          : u16,
        hour         : u16,
        minute       : u16,
        second       : u16,
        milliseconds : u16,
    }

    /** TIME_ZONE_INFORMATION; biases are minutes west of UTC. */
    TimeZoneInformation :: struct {
        bias          : i32,
        standard_name : u16[32],
        standard_date : SystemTime,
        standard_bias : i32,
        daylight_name : u16[32],
        daylight_date : SystemTime,
        daylight_bias : i32,
    }

    /** Sets o's name to a zone name from TIME_ZONE_INFORMATION, UTF-16 ending at its first 0. */
    set_wide_name :: fn(o : ptr[mut LocalOffset], units : u16[]) {
        count := os.wide_length(units)
        if count > units.count {
            count = units.count
        }
        none : mut u8[]
        length :: runtime.utf16_to_utf8(units[..<count], none)
        if length <= ZONE_NAME_BYTES {
            o.namelen = runtime.utf16_to_utf8(units[..<count], o.name[..<length])
        }
    }

    /** The shell: COMSPEC's program, or cmd.exe in the system's folder without it; the caller frees it. */
    windows_comspec :: fn() -> string {
        match os.get_environment("COMSPEC") {
            case Ok(value) => {
                if value.count > 0 {
                    return value
                }
            }
            case Error(_) => {}
        }
        return strings.clone("C:\\Windows\\System32\\cmd.exe") or_else ""
    }

    /**
     * Starts `"<COMSPEC>" /c command` (as the UCRT's system and _popen do), inheriting the caller's handles, with the
     * standard handles given or, for null ones, the caller's own.
     *
     * @return process The process's handle, which windows_wait closes.
     * @return en 0, or an errno for why it couldn't start.
     */
    windows_spawn :: fn(
        command : string,
        input #escaping : rawptr,
        output #escaping : rawptr,
        error #escaping : rawptr
    ) -> (process : rawptr, en : i32) {
        comspec :: windows_comspec()
        defer strings.free_string(comspec)
        line := ""
        match strings.format("\"%\" /c %", comspec, command) {
            case Ok(joined) => line = joined
            case Error(_) => return null, ENOMEM
        }
        defer strings.free_string(line)
        application, app_error :: os.wide_path(comspec)
        if app_error != null {
            return null, errno_of(app_error or_else .Other)
        }
        defer os.free_wide(application)
        units :: os.wide(line)
        if units.count == 0 {
            return null, ENOMEM
        }
        defer os.free_wide(units)
        startup := os.StartupInfo.{}
        startup.size = cast[u32](size_of(os.StartupInfo))
        // Handles made for the child, closed once it has them
        made : rawptr[3]
        if input != null || output != null || error != null {
            startup.flags = os.STARTF_USESTDHANDLES
            given : rawptr[3]
            given[0] = input
            given[1] = output
            given[2] = error
            which : u32[3]
            which[0] = os.STD_INPUT_HANDLE
            which[1] = STD_OUTPUT_HANDLE
            which[2] = STD_ERROR_HANDLE
            for i in 0..<3 {
                if given[i] == null {
                    // The caller's own, as an inheritable copy
                    own :: os.GetStdHandle(which[i])
                    copy : rawptr = null
                    if own != null
                        && cast[u64](own) != os.INVALID_HANDLE
                        && DuplicateHandle(
                            GetCurrentProcess(),
                            own,
                            GetCurrentProcess(),
                            &copy,
                            0,
                            1,
                            DUPLICATE_SAME_ACCESS
                        )
                            != 0 {
                        made[i] = copy
                        given[i] = copy
                    }
                }
            }
            startup.standard_input = given[0]
            startup.standard_output = given[1]
            startup.standard_error = given[2]
        }
        information := os.ProcessInformation.{}
        started :: os.CreateProcessW(
            cast[rawptr](application.data),
            cast[rawptr](units.data),
            null,
            null,
            1,
            0,
            null,
            null,
            cast[rawptr](&startup),
            cast[rawptr](&information)
        )
        code :: if started == 0 { os.GetLastError() } else { 0 }
        for handle in made {
            if handle != null {
                os.CloseHandle(handle)
            }
        }
        if started == 0 {
            return null, errno_of(os.error_of(code))
        }
        os.CloseHandle(information.thread)
        return information.process, 0
    }

    /** Waits for a process windows_spawn started, closes its handle, and gives its exit code as "exit". */
    windows_wait :: fn(process : rawptr) -> ShellStatus {
        _ = os.WaitForSingleObject(process, os.INFINITE)
        code : u32 = 0
        got :: os.GetExitCodeProcess(process, &code)
        os.CloseHandle(process)
        if got == 0 {
            return ShellStatus.{stat = -1, what = "exit", en = ECHILD_WINDOWS}
        }
        // Upstream: the UCRT's system returns the exit code as an int, and Windows has no l_inspectstat
        return ShellStatus.{stat = cast[i32](code), what = "exit", en = 0}
    }

    /** The errno for a child whose status can't be had (ECHILD). */
    ECHILD_WINDOWS :: 10

    /** sys_popen on Windows, over CreatePipe and windows_spawn (the UCRT's _popen). */
    windows_popen :: fn(command : string, writing : bool) -> (pipe : ShellPipe, en : i32) {
        attributes := os.SecurityAttributes.{
            length = cast[u32](size_of(os.SecurityAttributes)),
            descriptor = null,
            inherit_handle = 1,
        }
        reading_end : rawptr = null
        writing_end : rawptr = null
        if os.CreatePipe(&reading_end, &writing_end, cast[rawptr](&attributes), 0) == 0 {
            return ShellPipe.{}, errno_of(os.error_of(os.GetLastError()))
        }
        mine :: if writing { writing_end } else { reading_end }
        theirs :: if writing { reading_end } else { writing_end }
        _ = os.SetHandleInformation(mine, os.HANDLE_FLAG_INHERIT, 0)
        process : rawptr = null
        en : i32 = 0
        if writing {
            process, en = windows_spawn(command, theirs, null, null)
        }
        else {
            process, en = windows_spawn(command, null, theirs, null)
        }
        os.CloseHandle(theirs)
        if en != 0 {
            os.CloseHandle(mine)
            return ShellPipe.{}, en
        }
        return ShellPipe.{file = os.File.{handle = cast[u64](mine)}, child = cast[u64](process)}, 0
    }
}

#if OS == .Linux && TARGET_ARCH == .x86_64 {
    /** lseek's system call number on x86-64. */
    SYS_LSEEK : u64 : 8
    /** clock_gettime's system call number on x86-64. */
    SYS_CLOCK_GETTIME : u64 : 228
}
#else_if OS == .Linux {
    /** lseek's system call number in the generic table (AArch64, RISC-V). */
    SYS_LSEEK : u64 : 62
    /** clock_gettime's system call number in the generic table. */
    SYS_CLOCK_GETTIME : u64 : 113
}

#if OS == .Linux {
    /** The clock of the process's CPU time. */
    CLOCK_PROCESS_CPUTIME_ID : u64 : 2

    /**
     * Starts /bin/sh -c command in a forked child, with fd 0 (input) or 1 (output) a pipe's end when they aren't -1.
     *
     * @return child The child's process ID; en 0, or an errno when it couldn't be forked.
     */
    posix_spawn_shell :: fn(command : string, input : i32, output : i32) -> (child : u64, en : i32) {
        made : u8[..][]
        defer {
            for bytes in made {
                runtime.free_array(bytes)
            }
            runtime.array_free(&made)
        }
        arguments : rawptr[4]
        arguments[0] = os.c_copy(&made, "sh")
        arguments[1] = os.c_copy(&made, "-c")
        arguments[2] = os.c_copy(&made, command)
        arguments[3] = null
        shell :: os.c_copy(&made, "/bin/sh")
        if arguments[0] == null || arguments[1] == null || arguments[2] == null || shell == null {
            return 0, ENOMEM
        }
        environment :: intrinsics.process_state().environment_pointers
        child :: os.linux_fork()
        if os.failed(child) {
            return 0, cast[i32](0 - child)
        }
        if child == 0 {
            // The child: system calls only
            if input >= 0 && input != 0 {
                _ = os.linux_dup2(cast[u64](input), 0)
            }
            if output >= 0 && output != 1 {
                _ = os.linux_dup2(cast[u64](output), 1)
            }
            _ = runtime.linux_syscall(os.SYS_EXECVE, cast[u64](shell), cast[u64](&arguments[0]), cast[u64](environment))
            _ = runtime.linux_syscall(os.SYS_EXIT_GROUP, 127)
        }
        return child, 0
    }

    /** Waits for a child, giving how it ended (l_inspectstat over wait4's status). */
    posix_wait :: fn(child : u64) -> ShellStatus {
        status : i32 = 0
        loop {
            result :: runtime.linux_syscall(os.SYS_WAIT4, child, cast[u64](&status), 0, 0)
            if os.failed(result) {
                if 0 - result == os.EINTR {
                    continue
                }
                return ShellStatus.{stat = -1, what = "exit", en = cast[i32](0 - result)}
            }
            break
        }
        return inspect_status(status)
    }

    /** Makes a pipe, both ends closed on exec: fds[0] reads, fds[1] writes; an errno, or 0. */
    posix_pipe :: fn(fds : ptr[mut i32[2]]) -> i32 {
        result :: runtime.linux_syscall(os.SYS_PIPE2, cast[u64](&fds[0]), os.O_CLOEXEC)
        if os.failed(result) {
            return cast[i32](0 - result)
        }
        return 0
    }

    /** Closes a descriptor. */
    posix_close :: fn(fd : i32) {
        _ = runtime.linux_syscall(os.SYS_CLOSE, cast[u64](fd))
    }
}

#if OS == .Mac {
    /** lseek(2). */
    c_lseek #foreign(os.LIBSYSTEM) #link_name("lseek") : fn(descriptor : i32, offset : i64, whence : i32) -> i64 : ---
    /** clock_gettime(3). */
    c_clock_gettime #foreign(os.LIBSYSTEM) #link_name("clock_gettime") : fn(
        clock : u32,
        spec : ptr[mut TimeSpec]
    ) -> i32 : ---

    /** The clock of the process's CPU time on macOS. */
    CLOCK_PROCESS_CPUTIME_ID : u32 : 12

    /** posix_spawn_shell on macOS, over libSystem's fork and execve. */
    posix_spawn_shell :: fn(command : string, input : i32, output : i32) -> (child : u64, en : i32) {
        made : u8[..][]
        defer {
            for bytes in made {
                runtime.free_array(bytes)
            }
            runtime.array_free(&made)
        }
        arguments : rawptr[4]
        arguments[0] = os.c_copy(&made, "sh")
        arguments[1] = os.c_copy(&made, "-c")
        arguments[2] = os.c_copy(&made, command)
        arguments[3] = null
        shell :: os.c_copy(&made, "/bin/sh")
        if arguments[0] == null || arguments[1] == null || arguments[2] == null || shell == null {
            return 0, ENOMEM
        }
        environment :: intrinsics.process_state().environment_pointers
        child :: os.c_fork()
        if child < 0 {
            return 0, os.errno_location()^
        }
        if child == 0 {
            if input >= 0 && input != 0 {
                _ = os.c_dup2(input, 0)
            }
            if output >= 0 && output != 1 {
                _ = os.c_dup2(output, 1)
            }
            _ = os.c_execve(shell, cast[rawptr](&arguments[0]), environment)
            os.c_exit(127)
        }
        return cast[u64](child), 0
    }

    /** Waits for a child, giving how it ended (l_inspectstat over waitpid's status). */
    posix_wait :: fn(child : u64) -> ShellStatus {
        status : i32 = 0
        loop {
            if os.c_waitpid(cast[i32](child), &status, 0) >= 0 {
                break
            }
            en :: os.errno_location()^
            if cast[u64](en) != os.EINTR {
                return ShellStatus.{stat = -1, what = "exit", en = en}
            }
        }
        return inspect_status(status)
    }

    /** Makes a pipe, both ends closed on exec: fds[0] reads, fds[1] writes; an errno, or 0. */
    posix_pipe :: fn(fds : ptr[mut i32[2]]) -> i32 {
        if !os.make_pipe(&fds[0]) {
            return os.errno_location()^
        }
        return 0
    }

    /** Closes a descriptor. */
    posix_close :: fn(fd : i32) {
        _ = os.c_close(fd)
    }
}

#if OS == .Linux || OS == .Mac {
    /**
     * How a child ended, from its wait status (lauxlib.c's l_inspectstat): "exit" and the code, or "signal" and the
     * signal's number.
     */
    inspect_status :: fn(status : i32) -> ShellStatus {
        if (status & 0x7f) == 0 {
            // WIFEXITED
            return ShellStatus.{stat = (status >> 8) & 0xff, what = "exit", en = 0}
        }
        if ((status & 0x7f) + 1) >> 1 > 0 {
            // WIFSIGNALED
            return ShellStatus.{stat = status & 0x7f, what = "signal", en = 0}
        }
        return ShellStatus.{stat = status, what = "exit", en = 0}
    }

    /** sys_popen on Linux and macOS: a pipe, then sh -c with one end as its input or output (POSIX's popen). */
    posix_popen :: fn(command : string, writing : bool) -> (pipe : ShellPipe, en : i32) {
        fds : i32[2]
        made :: posix_pipe(&fds)
        if made != 0 {
            return ShellPipe.{}, made
        }
        mine :: if writing { fds[1] } else { fds[0] }
        theirs :: if writing { fds[0] } else { fds[1] }
        child : u64 = 0
        en : i32 = 0
        if writing {
            child, en = posix_spawn_shell(command, theirs, -1)
        }
        else {
            child, en = posix_spawn_shell(command, -1, theirs)
        }
        posix_close(theirs)
        if en != 0 {
            posix_close(mine)
            return ShellPipe.{}, en
        }
        return ShellPipe.{file = os.File.{handle = cast[u64](mine)}, child = child}, 0
    }
}
