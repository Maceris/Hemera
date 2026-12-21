package lua_os

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import os from "std:os"
import time from "std:time"
import lua from "vendor:lua"

/*
 * loslib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard Operating System library
 *
 * Upstream's differences, each marked where it is:
 * - strftime, gmtime, localtime and mktime are the port's own (C's, in the C locale, as glibc gives them), over
 *   std:time's calendar and system.hsc's local time zone; LUA_STRFTIMEOPTIONS is the C99 list on every platform, so
 *   os.date takes the same conversions everywhere (upstream's Windows build takes fewer). mktime and difftime follow
 *   glibc's results on every platform, the zone being the system's on Windows.
 * - setlocale knows only the "C" locale (and "", the native one, which is "C" here).
 * - clock is CPU time on every platform (system.hsc's sys_clock).
 */

/** Whether all of loslib.c is ported. */
LOSLIB_PORTED :: true

/*
 ** {==================================================================
 ** List of valid conversion specifiers for the 'strftime' function;
 ** options are grouped by length; group of length 2 start with '||'.
 ** ===================================================================
 */
// Upstream: the C99 list, which upstream's Windows build replaces with a shorter one; strftime here is the port's own
LUA_STRFTIMEOPTIONS :: "aAbBcCdDeFgGhHIjmMnprRStTuUVwWxXyYzZ%||EcECExEXEyEYOdOeOHOIOmOMOSOuOUOVOwOWOy"

/* }================================================================== */

/*
 * Upstream: l_timet is lua_Integer (LUA_NUMTIME is off): l_pushtime pushes an integer, l_gettime checks one.
 */

/** os.execute([command]): the command's results (luaL_execresult); without one, whether there's a shell. */
// Upstream: a lua_CFunction; its type is that function type's
os_execute :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    cmd := lua.luaL_optstring(L, 1, null)?
    if cmd is_some {
        // Upstream: none; the streams are flushed so the command's output comes after what was written before
        cf_flushall(L)?
        status := sys_system(cmd or_else "") // Upstream: l_system
        return lua.luaL_execresult(L, status.stat, status.what, status.en, errno_text(status.en))
    }
    else {
        lua.lua_pushboolean(L, if sys_has_shell() { 1 } else { 0 }) // true if there is a shell
        return .Ok(1)
    }
}

/** os.remove(filename): true, or fail, "filename: reason" and errno. Removes a file or an empty folder, as C's. */
// Upstream: a lua_CFunction; its type is that function type's
os_remove :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    filename := c_string(lua.luaL_checkstring(L, 1)?) // Upstream: C's string ends at its first '\0'
    // Upstream: C's remove, which removes an empty folder too
    error := if os.is_directory(filename) { os.remove_directory(filename) } else { os.delete_file(filename) }
    en : i32 = if error is_some { errno_of(error or_else .Other) } else { 0 }
    return lua.luaL_fileresult(L, if error is_none { 1 } else { 0 }, filename, en, errno_text(en))
}

/** os.rename(from, to): true, or fail, a message and errno. */
// Upstream: a lua_CFunction; its type is that function type's
os_rename :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    fromname := c_string(lua.luaL_checkstring(L, 1)?) // Upstream: C's strings end at their first '\0'
    toname := c_string(lua.luaL_checkstring(L, 2)?)
    error := os.rename(fromname, toname)
    en : i32 = if error is_some { errno_of(error or_else .Other) } else { 0 }
    return lua.luaL_fileresult(L, if error is_none { 1 } else { 0 }, null, en, errno_text(en))
}

/**
 * os.tmpname(): the name of a new, empty file, made so no one else gets it; raises "unable to generate a unique
 * filename" when none can be made.
 *
 * Upstream: mkstemp's "/tmp/lua_XXXXXX" on POSIX, tmpnam on Windows; here std:os's make_temporary_file, in the system's
 * folder for temporary files, named "lua-" and 16 hex digits.
 */
// Upstream: a lua_CFunction; its type is that function type's
os_tmpname :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    buff : u8[LUA_TMPNAMBUFSIZE]
    n := lua_tmpnam(buff[..])
    if n == 0 {
        return lua.luaL_error(L, "unable to generate a unique filename")
    }
    _ = lua.lua_pushlstring(L, string_of(&buff[0], n), n)?
    return .Ok(1)
}

/** Room for lua_tmpnam's name: the temporary folder's path, then "/lua_XXXXXX". */
// Upstream: 32, for "/tmp/lua_XXXXXX"; Windows' temporary folder is longer
LUA_TMPNAMBUFSIZE :: 512

/** mkstemp's letters for a template's X's. */
TMPNAM_LETTERS :: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"

/**
 * lua_tmpnam as upstream's POSIX one: a file made with mkstemp's "/tmp/lua_XXXXXX" template (made new, so it's never
 * another's, and closed), its name in buff.
 *
 * Upstream: on Windows, C's tmpnam; here Windows' temporary folder (std:os's temporary_directory) with the same
 * "lua_XXXXXX" name, so the name has upstream's shape everywhere (no '-', which lua.c's -l would cut at).
 *
 * @return How many bytes of buff the name takes; 0 when no file could be made.
 */
lua_tmpnam :: fn(buff : mut u8[]) -> usize {
    folder := "/tmp"
    owned := false
    #if OS == .Windows {
        match os.temporary_directory() {
            case Ok(found) => {
                folder = found
                owned = true
            }
            case Error(_) => return 0
        }
    }
    defer {
        if owned {
            runtime.free_array(string_bytes(folder))
        }
    }
    prefix :: "/lua_"
    n := folder.count + prefix.count + 6
    if n > buff.count || buff.count == 0 {
        return 0
    }
    for ch, i in string_bytes(folder) {
        if i < buff.count {
            buff[i] = ch
        }
    }
    for ch, i in string_bytes(prefix) {
        if folder.count + i < buff.count {
            buff[folder.count + i] = ch
        }
    }
    for try in 0..<100 {
        random : u8[6]
        context.random.fill(context.random.data, random[..])
        for byte, i in random {
            at := folder.count + prefix.count + i
            if at < buff.count {
                letter := cast[usize](byte) % TMPNAM_LETTERS.count
                if letter < TMPNAM_LETTERS.count {
                    buff[at] = cast[u8](TMPNAM_LETTERS[letter])
                }
            }
        }
        match os.open(string_of(&buff[0], n), .CREATE_NEW) {
            case Ok(file) => {
                os.close(file) // Upstream: lua_tmpnam's close(e)
                return n
            }
            case Error(error) => {
                if error != .AlreadyExists {
                    return 0
                }
            }
        }
    }
    return 0
}

/** os.getenv(varname): the variable's value, or nil when it isn't set. */
// Upstream: a lua_CFunction; its type is that function type's
os_getenv :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    name := c_string(lua.luaL_checkstring(L, 1)?) // Upstream: C's string ends at its first '\0'
    if !push_environment(L, name)? {
        lua.lua_pushnil(L) // if NULL push nil
    }
    return .Ok(1)
}

/** Pushes the environment variable name's value and gives true; gives false, pushing nothing, when it isn't set. */
// Upstream: none; lua_pushstring(L, getenv(name))
push_environment :: fn(L : ptr[mut lua.lua_State], name : string) -> Result[bool, lua.Thrown] {
    match os.get_environment(name) {
        case Ok(value) => {
            defer {
                if value.count > 0 {
                    runtime.free_array(string_bytes(value))
                }
            }
            _ = lua.lua_pushstring(L, value)?
            return .Ok(true)
        }
        case Error(_) => return .Ok(false)
    }
}

/** os.clock(): the CPU time the program has used, in seconds. */
// Upstream: a lua_CFunction; its type is that function type's
os_clock :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.lua_pushnumber(L, sys_clock()) // Upstream: (lua_Number)clock()/(lua_Number)CLOCKS_PER_SEC
    return .Ok(1)
}

/*
 ** {======================================================
 ** Time/Date operations
 ** { year=%Y, month=%m, day=%d, hour=%H, min=%M, sec=%S,
 **   wday=%w+1, yday=%j, isdst=? }
 ** =======================================================
 */

/** C's struct tm, with glibc's tm_gmtoff and tm_zone. */
Tm :: struct {
    tm_sec  : i32,
    tm_min  : i32,
    tm_hour : i32,
    tm_mday : i32,
    /** 0 to 11. */
    tm_mon : i32,
    /** Years since 1900. */
    tm_year : i32,
    /** 0 (Sunday) to 6. */
    tm_wday : i32,
    /** 0 to 365. */
    tm_yday : i32,
    /** Positive for daylight saving time, 0 for standard, negative for unknown. */
    tm_isdst : i32,
    /** Seconds east of UTC (glibc's tm_gmtoff). */
    tm_gmtoff : i64,
    /** The zone's abbreviation or name (tm_zone), its first zonelen bytes. */
    zone : u8[ZONE_NAME_BYTES],
    zonelen : usize,
}

/**
 * The most seconds from the epoch, either way, l_breaktime converts: a bound past every time whose year fits tm_year
 * (an int), 2147485547-12-31 23:59:59 UTC being 67768036191676799, so the year's own check decides, and small enough
 * that a time plus a zone's offset can't overflow.
 */
MOST_TIME : i64 : 0x0100_0000_0000_0000

/**
 * t's date and time at offset seconds east of UTC, its zone named name (C's gmtime and localtime, past the offset).
 *
 * @return The fields, or null when the year doesn't fit tm_year (an int), as C's gmtime and localtime fail.
 */
// Upstream: none; C's gmtime_r and localtime_r
l_breaktime :: fn(t : i64, offset : i64, name : string) -> Tm? {
    if t > MOST_TIME || t < -MOST_TIME {
        return null
    }
    local := t + offset
    days := time.floor_divide(local, time.SECONDS_PER_DAY)
    of_day := local - days * time.SECONDS_PER_DAY
    year, month, day :: time.civil_from_days(days)
    if year - 1900 > 0x7fff_ffff || year - 1900 < -0x8000_0000 {
        return null
    }
    tm := Tm.{}
    tm.tm_year = cast[i32](year - 1900)
    tm.tm_mon = cast[i32](month - 1)
    tm.tm_mday = cast[i32](day)
    tm.tm_hour = cast[i32](of_day / 3600)
    tm.tm_min = cast[i32](of_day / 60 % 60)
    tm.tm_sec = cast[i32](of_day % 60)
    tm.tm_wday = cast[i32](days + 4 - time.floor_divide(days + 4, 7) * 7) // 1970-01-01 was a Thursday
    tm.tm_yday = cast[i32](days - time.days_from_civil(year, 1, 1))
    tm.tm_gmtoff = offset
    n : usize = 0
    for byte in string_bytes(name) {
        if n >= ZONE_NAME_BYTES {
            break
        }
        tm.zone[n] = byte
        n += 1
    }
    tm.zonelen = n
    return tm
}

/** C's gmtime: t in UTC, its zone "GMT" as glibc names it; null when the year doesn't fit an int. */
l_gmtime :: fn(t : i64) -> Tm? {
    return l_breaktime(t, 0, "GMT")
}

/**
 * C's localtime: t in the local time zone (system.hsc's local_offset, over cache); null when the year doesn't fit an
 * int.
 */
l_localtime :: fn(cache : ptr[mut TimeZoneCache], t : i64) -> Tm? {
    if t > MOST_TIME || t < -MOST_TIME {
        return null
    }
    zone := local_offset(cache, t)
    if zone.from_rule && l_gmtime(t) is_none {
        return null // Upstream: glibc's __tz_compute breaks the time down in UTC first
    }
    made := l_breaktime(t, zone.offset, string_of(&zone.name[0], zone.namelen)) or_return null
    tm := made
    tm.tm_isdst = if zone.isdst { 1 } else { 0 }
    return tm
}

/** Seconds from the epoch to year (since 1900) and day yday (0 for January 1st, any value) at hour:min:sec, as UTC. */
// Upstream: none; glibc's ydhms_diff against the epoch
local_seconds :: fn(year : i64, yday : i64, hour : i64, min : i64, sec : i64) -> i64 {
    return (time.days_from_civil(year + 1900, 1, 1) + yday) * time.SECONDS_PER_DAY + hour * 3600 + min * 60 + sec
}

/** tm's date and time read as UTC: seconds from the epoch, local time's (t plus tm_gmtoff for a localtime result). */
tm_seconds :: fn(tm : ptr[Tm]) -> i64 {
    return local_seconds(
        cast[i64](tm.tm_year),
        cast[i64](tm.tm_yday),
        cast[i64](tm.tm_hour),
        cast[i64](tm.tm_min),
        cast[i64](tm.tm_sec)
    )
}

/**
 * localtime of t^, or, when t^'s year doesn't fit an int, of the convertible time nearest it toward 0, which t^ becomes
 * (glibc's ranged_convert, by bisection); null when there's none.
 */
// Upstream: none; glibc's ranged_convert
ranged_localtime :: fn(cache : ptr[mut TimeZoneCache], t : ptr[mut i64]) -> Tm? {
    found := l_localtime(cache, t^)
    if found is_some {
        return found
    }
    bad := t^
    ok : i64 = 0
    oktm : Tm? = null
    loop {
        // The average, rounded up, without overflow (glibc's long_int_avg)
        mid := (ok >> 1) + (bad >> 1) + ((ok | bad) & 1)
        if mid == ok || mid == bad {
            break
        }
        converted := l_localtime(cache, mid)
        if converted is_some {
            ok = mid
            oktm = converted
        }
        else {
            bad = mid
        }
    }
    if oktm is_some {
        t^ = ok
    }
    return oktm
}

/** Whether the tm_isdst values a and b differ, both known (glibc's isdst_differ). */
isdst_differ :: fn(a : i32, b : i32) -> bool {
    return (a == 0) != (b == 0) && a >= 0 && b >= 0
}

/**
 * How far apart, in seconds, mktime's probes for a time with the tm_isdst asked for are (glibc's stride): less than the
 * shortest daylight saving time, or standard time between two, the time zone database has.
 */
MKTIME_STRIDE : i64 : 601200

/**
 * How far either way mktime probes for a time with the tm_isdst asked for: glibc's duration_max (457243200, the
 * longest stretch of daylight saving or standard time the time zone database has whose difference isn't an hour) / 2
 * + stride, about 7.3 years.
 */
MKTIME_PROBE_BOUND : i64 : 457243200 / 2 + MKTIME_STRIDE

/**
 * C's mktime, as glibc's (2.41): the time ts's local date and time is, which ts gets back normalized (a month of 12 is
 * next year's January, a day of 0 the month before's last), with its weekday and day of the year. Fields out of range
 * are wall-clock time (an hour of 25 is the next day's 1:00), except seconds outside 0 to 59, which are elapsed time
 * added after: {hour=1, min=59, sec=60} on the night clocks go forward is 3:00, not the 2:00 that isn't.
 *
 * tm_isdst says what's asked for: negative, whatever the zone says; 0 standard time, positive daylight saving time.
 * When the zone says otherwise at that time, it's read with the offset of the nearest time within MKTIME_PROBE_BOUND
 * that does (an hour off without one: in UTC, {isdst=true} is an hour earlier). A time in a spring-forward gap is
 * read with the offset on one side of it, so it's a time on the other: with tm_isdst asked for, the side whose
 * tm_isdst isn't it (no result when neither is); with none, the side in daylight saving time (New York's 2:30 is 3:30
 * EDT, Dublin's 1:30 is 0:30 GMT), or, when both sides' tm_isdst are the same, the side the search from the last
 * mktime's offset (cache.mktime_offset) comes back to first. A time in a fall-back fold is the one tm_isdst says, or
 * the one the search from the last offset reaches first.
 *
 * @param cache The state's time zone, and the guess this mktime starts from and leaves for the next.
 * @return The time, or -1 when it can't be represented (its year past an int) or isn't found, as C's.
 */
// Upstream: none; C's mktime (glibc's __mktime_internal, its algorithm)
l_mktime :: fn(cache : ptr[mut TimeZoneCache], ts : ptr[mut Tm]) -> i64 {
    sec := cast[i64](ts.tm_sec)
    min := cast[i64](ts.tm_min)
    hour := cast[i64](ts.tm_hour)
    mon := cast[i64](ts.tm_mon)
    isdst := ts.tm_isdst
    // The month in range, and the year with it; the other fields needn't be
    mon_years := time.floor_divide(mon, 12)
    year := cast[i64](ts.tm_year) + mon_years // since 1900
    month := mon - mon_years * 12
    yday := time.days_from_civil(year + 1900, cast[int](month + 1), 1)
        - time.days_from_civil(year + 1900, 1, 1)
        + cast[i64](ts.tm_mday)
        - 1
    // Seconds out of range are added at the end, as elapsed time, since every minute needn't have 60
    sec_requested := sec
    if sec < 0 {
        sec = 0
    }
    if sec > 59 {
        sec = 59
    }
    requested := local_seconds(year, yday, hour, min, sec)
    // First guess: the offset the last mktime found
    t0 := requested + cache.mktime_offset
    t := t0
    t1 := t0
    t2 := t0
    dst2 := false // whether t2's tm_isdst is set
    remaining_probes := 6
    tm := Tm.{}
    found := false // Upstream: glibc's goto offset_found
    loop {
        converted := ranged_localtime(cache, &t) or_return -1
        tm = converted
        dt := requested - tm_seconds(&tm)
        if dt == 0 {
            break
        }
        preferred := if isdst < 0 { !dst2 || tm.tm_isdst != 0 } else { (isdst != 0) != (tm.tm_isdst != 0) }
        if t == t1 && t != t2 && preferred {
            /*
             * Oscillating between two times: the time asked for is in a spring-forward gap dt long. Take one dt away
             * from it, as glibc 2.41 does: with a tm_isdst asked for, the time whose tm_isdst isn't it (no result when
             * both are); with none, the one whose tm_isdst is set, or where the oscillation first comes back when
             * both times' tm_isdst are the same
             */
            found = true
            break
        }
        remaining_probes -= 1
        if remaining_probes == 0 {
            return -1
        }
        t1 = t2
        t2 = t
        t += dt
        dst2 = tm.tm_isdst != 0
    }
    if !found && isdst_differ(isdst, tm.tm_isdst) {
        /*
         * tm_isdst isn't the one asked for: read the time with the offset of the nearest time, probed both ways,
         * that has it; failing that, assume daylight saving time is an hour ahead
         */
        dst_difference : i64 = (if isdst == 0 { 1 } else { 0 }) - (if tm.tm_isdst == 0 { 1 } else { 0 })
        delta := MKTIME_STRIDE
        loop {
            if delta >= MKTIME_PROBE_BOUND || found {
                break
            }
            for direction in i64.[-1, 1] {
                ot := t + delta * direction
                otm := ranged_localtime(cache, &ot) or_return -1
                if !isdst_differ(isdst, otm.tm_isdst) {
                    // The time asked for, at that time's offset
                    gt := ot + requested - tm_seconds(&otm)
                    match l_localtime(cache, gt) {
                        case Some(gtm) => {
                            t = gt
                            tm = gtm
                            found = true
                            break
                        }
                        case None => {}
                    }
                }
            }
            delta += MKTIME_STRIDE
        }
        if !found {
            t += 3600 * dst_difference
            tm = l_localtime(cache, t) or_return -1
        }
    }
    // Upstream: glibc's offset_found
    cache.mktime_offset = t - requested
    if sec_requested != cast[i64](tm.tm_sec) {
        // The seconds asked for, as elapsed time
        t += sec_requested - sec
        tm = l_localtime(cache, t) or_return -1
    }
    ts^ = tm
    return t
}

/*
 ** About the overflow check: an overflow cannot occur when time
 ** is represented by a lua_Integer, because either lua_Integer is
 ** large enough to represent all int fields or it is not large enough
 ** to represent a time that cause a field to overflow.  However, if
 ** times are represented as doubles and lua_Integer is int, then the
 ** time 0x1.e1853b0d184f6p+55 would cause an overflow when adding 1900
 ** to compute the year.
 */
/** Sets field key of the table on the top to value + delta. */
setfield :: fn(L : ptr[mut lua.lua_State], key : string, value : i32, delta : i32) -> Result[void, lua.Thrown] {
    // Upstream: the overflow check is only for LUA_NUMTIME with an int-sized lua_Integer, neither of which is so here
    lua.lua_pushinteger(L, cast[lua.lua_Integer](value) + cast[lua.lua_Integer](delta))
    lua.lua_setfield(L, -2, key)?
    return .Ok
}

/** Sets field key of the table on the top to value as a boolean; nothing when value is negative (undefined). */
setboolfield :: fn(L : ptr[mut lua.lua_State], key : string, value : i32) -> Result[void, lua.Thrown] {
    if value < 0 {
        // undefined?
        return .Ok // does not set field
    }
    lua.lua_pushboolean(L, value)
    lua.lua_setfield(L, -2, key)?
    return .Ok
}

/*
 ** Set all fields from structure 'tm' in the table on top of the stack
 */
/** Sets the date table's fields on the top from stm. */
setallfields :: fn(L : ptr[mut lua.lua_State], stm : ptr[Tm]) -> Result[void, lua.Thrown] {
    setfield(L, "year", stm.tm_year, 1900)?
    setfield(L, "month", stm.tm_mon, 1)?
    setfield(L, "day", stm.tm_mday, 0)?
    setfield(L, "hour", stm.tm_hour, 0)?
    setfield(L, "min", stm.tm_min, 0)?
    setfield(L, "sec", stm.tm_sec, 0)?
    setfield(L, "yday", stm.tm_yday, 1)?
    setfield(L, "wday", stm.tm_wday, 1)?
    setboolfield(L, "isdst", stm.tm_isdst)?
    return .Ok
}

/** Field key of the table on the top as a boolean: 1 or 0, or -1 when it's nil. */
getboolfield :: fn(L : ptr[mut lua.lua_State], key : string) -> Result[i32, lua.Thrown] {
    res : i32 = if lua.lua_getfield(L, -1, key)? == lua.LUA_TNIL { -1 } else { lua.lua_toboolean(L, -1) }
    lua.lua_pop(L, 1)?
    return .Ok(res)
}

/** C's INT_MAX and INT_MIN. */
INT_MAX : i64 : 0x7fff_ffff
INT_MIN : i64 : -0x8000_0000

/**
 * Field key of the table on the top, minus delta: d when it's absent; raises when it isn't an integer, when it's absent
 * and d is negative (no default), or when it doesn't fit an int.
 */
getfield :: fn(L : ptr[mut lua.lua_State], key : string, d : i32, delta : i32) -> Result[i32, lua.Thrown] {
    isnum : i32 = 0
    t := lua.lua_getfield(L, -1, key)? // get field and its type
    res := lua.lua_tointegerx(L, -1, &isnum)
    if isnum == 0 {
        // field is not an integer?
        if intrinsics.unlikely(t != lua.LUA_TNIL) {
            // some other value?
            return lua.luaL_error(L, "field '%s' is not an integer", key)
        }
        else if intrinsics.unlikely(d < 0) {
            // absent field; no default?
            return lua.luaL_error(L, "field '%s' missing in date table", key)
        }
        res = cast[lua.lua_Integer](d)
    }
    else {
        fits := if res >= 0 { res - cast[i64](delta) <= INT_MAX } else { INT_MIN + cast[i64](delta) <= res }
        if !fits {
            return lua.luaL_error(L, "field '%s' is out-of-bound", key)
        }
        res -= cast[lua.lua_Integer](delta)
    }
    lua.lua_pop(L, 1)?
    return .Ok(cast[i32](res))
}

/**
 * Checks the conversion at the start of conv (after its '%') against LUA_STRFTIMEOPTIONS and copies it to buff, with
 * a '\0' after it.
 *
 * @param convlen How many bytes conv has.
 * @return How many bytes of conv it is (Upstream: conv + that). Raises "invalid conversion specifier '%...'".
 */
checkoption :: fn(
    L : ptr[mut lua.lua_State],
    conv : string,
    convlen : usize,
    buff : mut u8[]
) -> Result[usize, lua.Thrown] {
    option := LUA_STRFTIMEOPTIONS
    oplen : usize = 1 // length of options being checked
    at : usize = 0
    loop {
        if at >= option.count || oplen > convlen {
            break
        }
        if option[at] == '|' {
            // next block?
            oplen += 1 // will check options with next length (+1)
            at += oplen // Upstream: the loop's option += oplen, past the bars
            continue
        }
        if same_bytes(option, at, conv, oplen) {
            // match?
            for i in 0..<oplen {
                if i < buff.count && i < conv.count {
                    buff[i] = cast[u8](conv[i]) // copy valid option to buffer
                }
            }
            if oplen < buff.count {
                buff[oplen] = '\0'
            }
            return .Ok(oplen) // return next item
        }
        at += oplen
    }
    _ = lua.luaL_argerror(L, 1, lua.lua_pushfstring(L, "invalid conversion specifier '%%%s'", conv)?)?
    return .Ok(0) // to avoid warnings
}

/** Whether option's oplen bytes from at are conv's first oplen (memcmp(conv, option, oplen) == 0). */
same_bytes :: fn(option : string, at : usize, conv : string, oplen : usize) -> bool {
    if oplen > conv.count || at > option.count || oplen > option.count - at {
        return false
    }
    for i in 0..<oplen {
        if at + i >= option.count || i >= conv.count || option[at + i] != conv[i] {
            return false
        }
    }
    return true
}

/** The time argument at arg (l_checktime): an integer, which time_t (64 bits here) always holds. */
l_checktime :: fn(L : ptr[mut lua.lua_State], arg : i32) -> Result[i64, lua.Thrown] {
    t := lua.luaL_checkinteger(L, arg)? // l_gettime
    // Upstream: luaL_argcheck((time_t)t == t, arg, "time out-of-bounds"), always true with both 64 bits
    return .Ok(cast[i64](t))
}

/* maximum size for an individual 'strftime' item */
SIZETIMEFMT :: 250

/**
 * os.date([format [, time]]): time (now by default) formatted as format says (strftime's conversions, "%c" by
 * default), in UTC when format starts with '!'; "*t" (or "!*t") gives a table of its fields.
 */
// Upstream: a lua_CFunction; its type is that function type's
os_date :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    slen : usize = 0
    s := lua.luaL_optlstring(L, 1, "%c", &slen)? or_else "%c"
    t : i64 = 0
    if lua.lua_isnoneornil(L, 2) {
        t = now_seconds() // Upstream: luaL_opt(L, l_checktime, 2, time(NULL))
    }
    else {
        t = l_checktime(L, 2)?
    }
    at : usize = 0
    stm : Tm? = null
    if s.count > 0 && s[0] == '!' {
        // UTC?
        stm = l_gmtime(t)
        at += 1 // skip '!'
    }
    else {
        stm = l_localtime(time_zone_cache(L)?, t)
    }
    if stm is_none {
        // invalid date?
        return lua.luaL_error(L, "date result cannot be represented in this installation")
    }
    tm := stm or_else Tm.{}
    // Upstream: strcmp(s, "*t"), which stops at a '\0'
    if lua.cstr_string(string_bytes(s[at..])) == "*t" {
        lua.lua_createtable(L, 0, 9)? // 9 = number of fields
        setallfields(L, &tm)?
    }
    else {
        cc : u8[4] // buffer for individual conversion specifiers
        b : lua.luaL_Buffer = ---
        cc[0] = '%'
        lua.luaL_buffinit(L, &b)
        loop {
            if at >= s.count {
                break
            }
            if s[at] != '%' {
                // not a conversion specifier?
                lua.luaL_addchar(&b, cast[u8](s[at]))?
                at += 1
            }
            else {
                buff := lua.luaL_prepbuffsize(&b, SIZETIMEFMT)?
                at += 1 // skip '%'
                /* copy specifier to 'cc' */
                n := checkoption(L, s[at..], s.count - at, cc[1..])?
                at += n
                reslen := l_strftime(buff, string_of(&cc[1], n), &tm)
                lua.luaL_addsize(&b, reslen)
            }
        }
        lua.luaL_pushresult(&b)?
    }
    return .Ok(1)
}

/** C's time(NULL): the current time in seconds since the epoch; 0 when the clock can't be read. */
now_seconds :: fn() -> i64 {
    match time.now() {
        case Ok(instant) => return instant.seconds
        case Error(_) => return 0 // Upstream: (time_t)-1
    }
}

/**
 * os.time([table]): now, or the time the table's local date and time is (its fields normalized in place, as C's
 * mktime does); raises when a field is wrong or the result can't be represented.
 */
// Upstream: a lua_CFunction; its type is that function type's
os_time :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    t : i64 = 0
    if lua.lua_isnoneornil(L, 1) {
        // called without args?
        t = now_seconds() // get current time
    }
    else {
        ts := Tm.{}
        lua.luaL_checktype(L, 1, lua.LUA_TTABLE)?
        lua.lua_settop(L, 1)? // make sure table is at the top
        ts.tm_year = getfield(L, "year", -1, 1900)?
        ts.tm_mon = getfield(L, "month", -1, 1)?
        ts.tm_mday = getfield(L, "day", -1, 0)?
        ts.tm_hour = getfield(L, "hour", 12, 0)?
        ts.tm_min = getfield(L, "min", 0, 0)?
        ts.tm_sec = getfield(L, "sec", 0, 0)?
        ts.tm_isdst = getboolfield(L, "isdst")?
        t = l_mktime(time_zone_cache(L)?, &ts)
        setallfields(L, &ts)? // update fields with normalized values
    }
    if t == -1 {
        // Upstream: also (time_t)(l_timet)t != t, which can't happen with both 64 bits
        return lua.luaL_error(L, "time result cannot be represented in this installation")
    }
    lua.lua_pushinteger(L, cast[lua.lua_Integer](t)) // l_pushtime
    return .Ok(1)
}

/** os.difftime(t2, t1): t2 - t1 in seconds, as a float. */
// Upstream: a lua_CFunction; its type is that function type's
os_difftime :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    t1 := l_checktime(L, 1)?
    t2 := l_checktime(L, 2)?
    lua.lua_pushnumber(L, l_difftime(t1, t2))
    return .Ok(1)
}

/**
 * C's difftime, as glibc's: time1 - time0 in seconds, the exact difference rounded once to the nearest float, so
 * difftime(2^53 + 1, 2^53) is 1.0 and difftime(maxinteger, mininteger) 2^64. (The UCRT's gives 0 for a negative time.)
 */
// Upstream: none; C's difftime
l_difftime :: fn(time1 : i64, time0 : i64) -> f64 {
    // The difference's magnitude, below 2^64, is exact as a u64 (wrapping subtraction)
    if time1 >= time0 {
        return cast[f64](cast[u64](time1) - cast[u64](time0))
    }
    return -cast[f64](cast[u64](time0) - cast[u64](time1))
}

/** The registry's key for the state's TimeZoneCache (time_zone_cache). */
TIME_ZONE_CACHE :: "_LOSLIB_timezone"

/**
 * L's local time zone as last read and mktime's guess (system.hsc's TimeZoneCache), in a userdata in the registry made
 * the first time, which frees what it holds when it's collected. Raises a memory error.
 *
 * Upstream: the C library's time zone state, one for the process, outside the state's allocator; here one for each
 * state, its zone outside the state's allocator too.
 */
time_zone_cache :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut TimeZoneCache], lua.Thrown] {
    if lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, TIME_ZONE_CACHE)? == lua.LUA_TUSERDATA {
        cache := cast[ptr[mut TimeZoneCache]](lua.lua_touserdata(L, -1))
        lua.lua_pop(L, 1)?
        return .Ok(cache)
    }
    lua.lua_pop(L, 1)?
    cache := cast[ptr[mut TimeZoneCache]]((lua.lua_newuserdatauv(L, size_of(TimeZoneCache), 0)?).data)
    cache^ = TimeZoneCache.{}
    lua.lua_createtable(L, 0, 1)?
    lua.lua_pushcfunction(L, time_zone_cache_gc)
    lua.lua_setfield(L, -2, "__gc")?
    _ = lua.lua_setmetatable(L, -2)?
    lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, TIME_ZONE_CACHE)?
    return .Ok(cache)
}

/**
 * The TimeZoneCache userdata's __gc: frees what the cache holds. Does nothing when index 1 isn't the state's cache
 * (registry[TIME_ZONE_CACHE]): a binary chunk can reach this function through a register a C function left (lverify's
 * header) and call it with any value.
 */
// Upstream: none; a lua_CFunction
time_zone_cache_gc :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    cache := lua.lua_touserdata(L, 1)
    _ = lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, TIME_ZONE_CACHE)?
    ours := lua.lua_touserdata(L, -1)
    lua.lua_pop(L, 1)?
    if cache != null && cache == ours {
        free_time_zone_cache(cast[ptr[mut TimeZoneCache]](cache))
    }
    return .Ok(0)
}

/* }====================================================== */

/** os.setlocale's categories: "all", "collate", "ctype", "monetary", "numeric", "time". */
CATNAMES :: string.["all", "collate", "ctype", "monetary", "numeric", "time"]

/**
 * os.setlocale([locale [, category]]): the locale's name after setting it, or fail when it can't be set.
 *
 * Upstream: C's setlocale, which knows the system's locales. Here there's only "C": nil queries it, "C" and "POSIX"
 * set it, and "" (the native locale) is "C" too; any other gives fail, as an unknown locale does in C.
 */
// Upstream: a lua_CFunction; its type is that function type's
os_setlocale :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    l := lua.luaL_optstring(L, 1, null)?
    _ = lua.luaL_checkoption(L, 2, "all", CATNAMES[..])?
    name := l or_else "C"
    if name == "" || name == "C" || name == "POSIX" {
        _ = lua.lua_pushstring(L, "C")?
    }
    else {
        lua.lua_pushnil(L)
    }
    return .Ok(1)
}

/** C's EXIT_SUCCESS and EXIT_FAILURE. */
EXIT_SUCCESS :: 0
EXIT_FAILURE :: 1

/**
 * os.exit([code [, close]]): ends the program with code (true for success, false for failure, 0 by default), closing
 * the state first when close is true. Open files are flushed, as C's exit does.
 */
// Upstream: a lua_CFunction; its type is that function type's
os_exit :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    status : i32 = 0
    if lua.lua_isboolean(L, 1) {
        status = if lua.lua_toboolean(L, 1) != 0 { EXIT_SUCCESS } else { EXIT_FAILURE }
    }
    else {
        status = cast[i32](lua.luaL_optinteger(L, 1, EXIT_SUCCESS)?)
    }
    // Upstream: C's exit flushes every stream; the write function's buffer is the port's stdout
    g := lua.G(L)
    isprocess := is_process_write(g.writef)
    ud := g.ud_write
    if lua.lua_toboolean(L, 2) != 0 {
        lua.lua_close(L)
    }
    else {
        cf_flushall(L)?
    }
    if isprocess {
        process_flush(cast[ptr[mut ProcessOutput]](ud))
    }
    os.exit(cast[u32](status)) // 'if' to avoid warnings for unreachable 'return'
}

syslib :: lua.luaL_Reg.[
    .{name = "clock", func = os_clock},
    .{name = "date", func = os_date},
    .{name = "difftime", func = os_difftime},
    .{name = "execute", func = os_execute},
    .{name = "exit", func = os_exit},
    .{name = "getenv", func = os_getenv},
    .{name = "remove", func = os_remove},
    .{name = "rename", func = os_rename},
    .{name = "setlocale", func = os_setlocale},
    .{name = "time", func = os_time},
    .{name = "tmpname", func = os_tmpname}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/* }====================================================== */

/** Opens the os library: its table. */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_os :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.luaL_newlib(L, syslib[..])?
    return .Ok(1)
}

/*
 ** {======================================================
 ** strftime, the port's own (Upstream: the C library's)
 ** =======================================================
 */

/** The days' names, Sunday first, as the C locale gives them. */
DAY_NAMES :: string.["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
/** The months' names, January first, as the C locale gives them. */
MONTH_NAMES :: string.[
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December"
]

/** Where l_strftime writes: a buffer, and how much of it is used. */
TimeOut :: struct #scoped {
    buff : mut u8[],
    n : usize,
    /** Whether something didn't fit (then strftime gives 0). */
    full : bool,
}

/** A day's or month's name's first three bytes, as %a and %b give them. */
abbreviated :: fn(name : string) -> string {
    if name.count < 3 {
        return name
    }
    return name[..<3]
}

/** Adds s to out. */
put_text :: fn(out : ptr[mut TimeOut], s : string) {
    for byte in string_bytes(s) {
        if out.n >= out.buff.count {
            out.full = true
            return void
        }
        out.buff[out.n] = byte
        out.n += 1
    }
}

/** Adds v in decimal, at least width characters, padded on the left with pad ('0' or ' '); negative with a '-'. */
put_number :: fn(out : ptr[mut TimeOut], v : i64, width : usize, pad : u8) {
    digits : u8[24]
    count : usize = 0
    negative := v < 0
    u := if negative { cast[u64](0) - cast[u64](v) } else { cast[u64](v) }
    loop #at_least_once {
        if count < digits.count {
            digits[count] = cast[u8]('0') + cast[u8](u % 10)
        }
        count += 1
        u /= 10
    }
    while u != 0
    if negative {
        put_text(out, "-")
    }
    shown := count + (if negative { 1 } else { 0 })
    single : u8[1]
    single[0] = pad
    for i in shown..<width {
        put_text(out, string_of(&single[0], 1))
    }
    for i in 0..<count {
        at := count - 1 - i
        if at < digits.count {
            put_text(out, string_of(&digits[at], 1))
        }
    }
}

/** tm's ISO 8601 week-numbering year and week (%G and %V): week 1 holds the year's first Thursday. */
iso_week :: fn(tm : ptr[Tm]) -> (year : i64, week : i64) {
    year := cast[i64](tm.tm_year) + 1900
    wd := cast[i64]((tm.tm_wday + 6) % 7) // Monday is 0
    week := (cast[i64](tm.tm_yday) - wd + 10) / 7
    if week < 1 {
        year -= 1
        week = iso_weeks(year)
    }
    else if week > iso_weeks(year) {
        year += 1
        week = 1
    }
    return year, week
}

/** The weekday-ish number iso_weeks tests: 4 when year ends on a Thursday. */
iso_p :: fn(y : i64) -> i64 {
    v := y + time.floor_divide(y, 4) - time.floor_divide(y, 100) + time.floor_divide(y, 400)
    return v - time.floor_divide(v, 7) * 7
}

/** How many ISO 8601 weeks year has: 52 or 53. */
iso_weeks :: fn(year : i64) -> i64 {
    if iso_p(year) == 4 || iso_p(year - 1) == 3 {
        return 53
    }
    return 52
}

/** The last two digits of year, 0 to 99, as %y gives them (floored, so year -5 is 95). */
year_digits :: fn(year : i64) -> i64 {
    return year - time.floor_divide(year, 100) * 100
}

/**
 * C's strftime for one conversion, conv (its letter, after an optional 'E' or 'O' modifier, which changes nothing in
 * the C locale), of tm, into buff, as glibc gives it in the C locale.
 *
 * @return How many bytes it wrote; 0 when it didn't fit, as C's.
 */
// Upstream: none; C's strftime(buff, SIZETIMEFMT, cc, stm)
l_strftime :: fn(buff : mut u8[], conv : string, tm : ptr[Tm]) -> usize {
    out := TimeOut.{buff = buff[..<min(buff.count, SIZETIMEFMT)], n = 0, full = false}
    if conv.count == 0 {
        return 0
    }
    letter := conv[conv.count - 1]
    year := cast[i64](tm.tm_year) + 1900
    hour12 := if tm.tm_hour % 12 == 0 { 12 } else { tm.tm_hour % 12 }
    day_name := DAY_NAMES[cast[usize](tm.tm_wday) % 7]
    month_name := MONTH_NAMES[cast[usize](tm.tm_mon) % 12]
    switch letter {
        case 'a': put_text(&out, abbreviated(day_name))
        case 'A': put_text(&out, day_name)
        case 'b': put_text(&out, abbreviated(month_name))
        case 'h': put_text(&out, abbreviated(month_name))
        case 'B': put_text(&out, month_name)
        case 'c':
            // "%a %b %e %H:%M:%S %Y"
            put_text(&out, abbreviated(day_name))
            put_text(&out, " ")
            put_text(&out, abbreviated(month_name))
            put_text(&out, " ")
            put_number(&out, cast[i64](tm.tm_mday), 2, ' ')
            put_text(&out, " ")
            put_clock(&out, tm)
            put_text(&out, " ")
            put_number(&out, year, 1, '0')
        case 'C': put_number(&out, time.floor_divide(year, 100), 1, '0')
        case 'd': put_number(&out, cast[i64](tm.tm_mday), 2, '0')
        case 'D': put_date(&out, tm) // "%m/%d/%y"
        case 'x': put_date(&out, tm)
        case 'e': put_number(&out, cast[i64](tm.tm_mday), 2, ' ')
        case 'F':
            // "%Y-%m-%d"
            put_number(&out, year, 1, '0')
            put_text(&out, "-")
            put_number(&out, cast[i64](tm.tm_mon) + 1, 2, '0')
            put_text(&out, "-")
            put_number(&out, cast[i64](tm.tm_mday), 2, '0')
        case 'g':
            iso_year, week :: iso_week(tm)
            put_number(&out, year_digits(iso_year), 2, '0')
        case 'G':
            iso_year, week :: iso_week(tm)
            put_number(&out, iso_year, 1, '0')
        case 'H': put_number(&out, cast[i64](tm.tm_hour), 2, '0')
        case 'I': put_number(&out, cast[i64](hour12), 2, '0')
        case 'j': put_number(&out, cast[i64](tm.tm_yday) + 1, 3, '0')
        case 'm': put_number(&out, cast[i64](tm.tm_mon) + 1, 2, '0')
        case 'M': put_number(&out, cast[i64](tm.tm_min), 2, '0')
        case 'n': put_text(&out, "\n")
        case 'p': put_text(&out, if tm.tm_hour >= 12 { "PM" } else { "AM" })
        case 'r':
            // "%I:%M:%S %p"
            put_number(&out, cast[i64](hour12), 2, '0')
            put_text(&out, ":")
            put_number(&out, cast[i64](tm.tm_min), 2, '0')
            put_text(&out, ":")
            put_number(&out, cast[i64](tm.tm_sec), 2, '0')
            put_text(&out, if tm.tm_hour >= 12 { " PM" } else { " AM" })
        case 'R':
            // "%H:%M"
            put_number(&out, cast[i64](tm.tm_hour), 2, '0')
            put_text(&out, ":")
            put_number(&out, cast[i64](tm.tm_min), 2, '0')
        case 'S': put_number(&out, cast[i64](tm.tm_sec), 2, '0')
        case 't': put_text(&out, "\t")
        case 'T': put_clock(&out, tm) // "%H:%M:%S"
        case 'X': put_clock(&out, tm)
        case 'u': put_number(&out, if tm.tm_wday == 0 { 7 } else { cast[i64](tm.tm_wday) }, 1, '0')
        case 'U': put_number(&out, (cast[i64](tm.tm_yday) + 7 - cast[i64](tm.tm_wday)) / 7, 2, '0')
        case 'V':
            iso_year, week :: iso_week(tm)
            put_number(&out, week, 2, '0')
        case 'w': put_number(&out, cast[i64](tm.tm_wday), 1, '0')
        case 'W': put_number(&out, (cast[i64](tm.tm_yday) + 7 - cast[i64]((tm.tm_wday + 6) % 7)) / 7, 2, '0')
        case 'y': put_number(&out, year_digits(year), 2, '0')
        case 'Y': put_number(&out, year, 1, '0')
        case 'z':
            // +hhmm
            offset := tm.tm_gmtoff
            put_text(&out, if offset < 0 { "-" } else { "+" })
            minutes := (if offset < 0 { -offset } else { offset }) / 60
            put_number(&out, minutes / 60 * 100 + minutes % 60, 4, '0')
        case 'Z': put_text(&out, string_of(&tm.zone[0], tm.zonelen))
        case '%': put_text(&out, "%")
        case _: {}
    }
    if out.full {
        return 0
    }
    return out.n
}

/** Adds tm's "%H:%M:%S". */
put_clock :: fn(out : ptr[mut TimeOut], tm : ptr[Tm]) {
    put_number(out, cast[i64](tm.tm_hour), 2, '0')
    put_text(out, ":")
    put_number(out, cast[i64](tm.tm_min), 2, '0')
    put_text(out, ":")
    put_number(out, cast[i64](tm.tm_sec), 2, '0')
}

/** Adds tm's "%m/%d/%y". */
put_date :: fn(out : ptr[mut TimeOut], tm : ptr[Tm]) {
    put_number(out, cast[i64](tm.tm_mon) + 1, 2, '0')
    put_text(out, "/")
    put_number(out, cast[i64](tm.tm_mday), 2, '0')
    put_text(out, "/")
    put_number(out, year_digits(cast[i64](tm.tm_year) + 1900), 2, '0')
}

/* }====================================================== */
