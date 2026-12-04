package os

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * The machine the process runs on: pausing a thread for a while, and how many CPUs it has. Each system's side is at
 * the end of this file.
 */

/**
 * Pause the calling thread for at least a duration; the others go on.
 *
 * It may pause for longer, as the system's timers and scheduling allow: on Windows a high-resolution timer when the
 * system has one (Windows 10, 1803 and later), else Sleep's milliseconds, rounded up; on Linux clock_nanosleep on the
 * monotonic clock, carried on after a signal; on SlopOS a port_wait to a deadline on the monotonic clock.
 *
 * @param duration How long, at least; 0 or negative returns at once. Where there's no system to wait with, like
 *     OS == .None, it returns at once whatever the duration.
 */
sleep :: fn(duration : runtime.Duration) {
    if duration.seconds < 0 || (duration.seconds == 0 && duration.nanos == 0) {
        return void
    }
    system_sleep(duration)
}

/**
 * Pause the calling thread for at least a number of milliseconds, as sleep does.
 *
 * @param milliseconds How long, at least; 0 returns at once.
 */
sleep_milliseconds :: fn(milliseconds : u64) {
    sleep(runtime.Duration.{
        seconds = cast[i64](milliseconds / 1000),
        nanos = cast[u32]((milliseconds % 1000) * 1_000_000),
    })
}

/**
 * Count the CPUs the process can run threads on: how many run at once, for sizing a pool of threads.
 *
 * @return At least 1: on Windows the active processors in every group; on Linux those in the process's affinity
 *     mask, so fewer than the machine has when it's limited, as by taskset; on SlopOS every CPU the system has; 1 where
 *     there's no system to ask, like OS == .None, or when asking fails.
 */
cpu_count :: fn() -> usize {
    count :: system_cpu_count()
    if count == 0 {
        return 1
    }
    return count
}

#if OS == .Windows {
    CreateWaitableTimerExW #foreign(KERNEL32) : fn(
        attributes : rawptr,
        name : rawptr,
        flags : u32,
        access : u32
    ) -> rawptr : ---
    SetWaitableTimer #foreign(KERNEL32) : fn(
        timer : rawptr,
        due : ptr[i64],
        period : i32,
        completion : rawptr,
        argument : rawptr,
        resume : i32
    ) -> i32 : ---
    GetActiveProcessorCount #foreign(KERNEL32) : fn(group : u16) -> u32 : ---

    /** CreateWaitableTimerExW's flag for a timer as precise as the hardware allows, from Windows 10, 1803. */
    CREATE_WAITABLE_TIMER_HIGH_RESOLUTION : u32 : 2
    /** The access a timer needs to be set and waited on: TIMER_ALL_ACCESS. */
    TIMER_ALL_ACCESS : u32 : 0x1f0003
    /** GetActiveProcessorCount's group for every group at once. */
    ALL_PROCESSOR_GROUPS : u16 : 0xffff

    /**
     * Pause for a duration with a high-resolution waitable timer, or Sleep when there's none.
     *
     * @param duration How long, more than 0.
     */
    system_sleep :: fn(duration : runtime.Duration) {
        // In 100-nanosecond ticks, rounded up; negative is relative to now
        seconds :: if duration.seconds > 900_000_000_000 { cast[i64](900_000_000_000) } else { duration.seconds }
        ticks :: seconds * 10_000_000 + cast[i64]((duration.nanos + 99) / 100)
        timer :: CreateWaitableTimerExW(null, null, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS)
        if timer != null {
            due := 0 - ticks
            if SetWaitableTimer(timer, &due, 0, null, null, 0) != 0 {
                WaitForSingleObject(timer, INFINITE)
                CloseHandle(timer)
                return void
            }
            CloseHandle(timer)
        }
        // Milliseconds, rounded up, in waits short of INFINITE
        left := (cast[u64](ticks) + 9_999) / 10_000
        loop {
            if left == 0 {
                break
            }
            step :: if left > 0xffff_fff0 { cast[u64](0xffff_fff0) } else { left }
            Sleep(cast[u32](step))
            left -= step
        }
    }

    /**
     * Count the active processors in every processor group.
     *
     * @return Their count; 0 when GetActiveProcessorCount fails.
     */
    system_cpu_count :: fn() -> usize {
        return cast[usize](GetActiveProcessorCount(ALL_PROCESSOR_GROUPS))
    }

    GetTempPathW #foreign(KERNEL32) : fn(size : u32, buffer : rawptr) -> u32 : ---
    SetEnvironmentVariableW #foreign(KERNEL32) : fn(name : rawptr, value : rawptr) -> i32 : ---
    GetEnvironmentStringsW #foreign(KERNEL32) : fn() -> rawptr : ---
    FreeEnvironmentStringsW #foreign(KERNEL32) : fn(block : rawptr) -> i32 : ---

    /**
     * Set or remove an environment variable, with SetEnvironmentVariableW.
     *
     * @param name The name, checked by environment.hsc.
     * @param value The value, checked; not used when removing.
     * @param setting Whether it's set to value, or removed.
     * @return Null once it's done; OutOfMemory if a conversion couldn't be allocated; SetEnvironmentVariableW's error
     *     (error_of), apart from removing one that isn't set, which is fine.
     */
    system_set_environment :: fn(name : string, value : string, setting : bool) -> OsError? {
        name_units :: wide(name)
        if name_units.count == 0 {
            return OsError.OutOfMemory
        }
        defer free_wide(name_units)
        if !setting {
            if SetEnvironmentVariableW(cast[rawptr](name_units.data), null) == 0 {
                code :: GetLastError()
                if code != ERROR_ENVVAR_NOT_FOUND {
                    return error_of(code)
                }
            }
            return null
        }
        value_units :: wide(value)
        if value_units.count == 0 {
            return OsError.OutOfMemory
        }
        defer free_wide(value_units)
        if SetEnvironmentVariableW(cast[rawptr](name_units.data), cast[rawptr](value_units.data)) == 0 {
            return last_error()
        }
        return null
    }

    /**
     * List the environment's variables, from GetEnvironmentStringsW's block: NAME=value strings, each ended by a 0,
     * and another 0 after the last.
     *
     * @param listing Where they're added, grown from context.allocator.
     * @param allocator Where names and values are allocated from.
     * @return Null, or OutOfMemory, or Other when there's no block.
     */
    system_list_environment :: fn(listing : ptr[mut EnvironmentVariable[..]], allocator : runtime.Allocator) -> OsError? {
        block :: GetEnvironmentStringsW()
        if block == null {
            return OsError.Other
        }
        defer FreeEnvironmentStringsW(block)
        at : usize = 0
        loop {
            start :: cast[ptr[u16]](block + at * 2)
            length : usize = 0
            loop {
                if cast[ptr[u16]](block + (at + length) * 2)^ == 0 {
                    break
                }
                length += 1
            }
            if length == 0 {
                return null
            }
            entry, error :: narrow(cast[rawptr](start), length, context.allocator)
            if error != null {
                return error
            }
            added :: add_environment_entry(listing, entry, allocator)
            if entry.count > 0 {
                runtime.free_array(string_bytes(entry), context.allocator)
            }
            if added != null {
                return added
            }
            at += length + 1
        }
    }
    GetFileAttributesExW #foreign(KERNEL32) : fn(name : rawptr, level : u32, data : rawptr) -> i32 : ---

    /**
     * Seconds from 1601-01-01, where FILETIME counts from, to 1970-01-01, the Unix epoch Instant counts from.
     */
    FILETIME_EPOCH_SECONDS : i64 : 11_644_473_600

    /**
     * Find what's at a path, with GetFileAttributesExW's WIN32_FILE_ATTRIBUTE_DATA: its attributes, three FILETIMEs
     * and its size's high and low halves, as nine u32s.
     *
     * @param path The path.
     * @return found Its kind, size and last write time; a zeroed Metadata on failure.
     * @return error InvalidPath or OutOfMemory from the path's conversion; GetFileAttributesExW's error (error_of),
     *     like NotFound; or null.
     */
    system_metadata :: fn(path : string) -> (found : Metadata, error : OsError?) {
        units, path_error :: wide_path(path)
        if path_error != null {
            return Metadata.{}, path_error
        }
        defer free_wide(units)
        data : u32[9]
        if GetFileAttributesExW(cast[rawptr](units.data), 0, cast[rawptr](&data[0])) == 0 {
            return Metadata.{}, last_error()
        }
        folder :: data[0] & FILE_ATTRIBUTE_DIRECTORY != 0
        // 100-nanosecond ticks since 1601
        ticks :: (cast[u64](data[6]) << 32) | cast[u64](data[5])
        written :: runtime.Instant.{
            seconds = cast[i64](ticks / 10_000_000) - FILETIME_EPOCH_SECONDS,
            nanos = cast[u32](ticks % 10_000_000) * 100,
        }
        return Metadata.{
            kind = if folder { PathKind.DIRECTORY } else { PathKind.FILE },
            size = if folder { cast[u64](0) } else { (cast[u64](data[7]) << 32) | cast[u64](data[8]) },
            modified = written,
        }, null
    }

    /**
     * Give the folder for temporary files, with GetTempPathW: TMP, TEMP or USERPROFILE as they're set, or the
     * Windows folder, its separator at the end left out.
     *
     * @param allocator Where the path is allocated from.
     * @return path The path, which the caller owns; "", owning nothing, on failure.
     * @return error OutOfMemory when a buffer or the path couldn't be allocated; GetTempPathW's error; or null.
     */
    system_temporary_directory :: fn(allocator : runtime.Allocator) -> (path #unrestricted : string, error : OsError?) {
        loop {
            needed :: GetTempPathW(0, null)
            if needed == 0 {
                return "", last_error()
            }
            buffer, buffer_error :: runtime.new_array(u16, cast[usize](needed), context.allocator)
            if buffer_error != null {
                return "", OsError.OutOfMemory
            }
            length := GetTempPathW(needed, cast[rawptr](buffer.data))
            if length > 0 && length < needed {
                // C:\Users\me\AppData\Local\Temp\, without the last \ unless it's a root's, like C:\
                if length > 3 && cast[usize](length) <= buffer.count && buffer[cast[usize](length) - 1] == 0x5c {
                    length -= 1
                }
                path, error :: narrow(cast[rawptr](buffer.data), cast[usize](length), allocator)
                free_wide(buffer)
                return path, error
            }
            free_wide(buffer)
            if length == 0 {
                return "", last_error()
            }
        }
    }
}
#else_if OS == .Linux && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64 || TARGET_ARCH == .riscv64) {
    #if TARGET_ARCH == .x86_64 {
        /** The system call number of sched_getaffinity on x86-64. */
        SYS_SCHED_GETAFFINITY : u64 : 204
        /** The system call number of clock_nanosleep on x86-64. */
        SYS_CLOCK_NANOSLEEP : u64 : 230
    }
    #else {
        /** The system call number of sched_getaffinity in the generic table, AArch64's and RISC-V's. */
        SYS_SCHED_GETAFFINITY : u64 : 123
        /** The system call number of clock_nanosleep in the generic table. */
        SYS_CLOCK_NANOSLEEP : u64 : 115
    }
    /** The clock that counts from boot and is never set, CLOCK_MONOTONIC. */
    CLOCK_MONOTONIC : u64 : 1
    /** The error a call stopped by a signal gives, EINTR, negated as the kernel returns it. */
    EINTR_RESULT : u64 : 0xffff_ffff_ffff_fffc

    /** A struct timespec: seconds and nanoseconds. */
    Timespec :: struct {
        seconds : i64,
        nanoseconds : i64,
    }

    /**
     * Pause for a duration with clock_nanosleep on the monotonic clock, carrying on with what's left after a signal.
     *
     * @param duration How long, more than 0.
     */
    system_sleep :: fn(duration : runtime.Duration) {
        wanted := Timespec.{seconds = duration.seconds, nanoseconds = cast[i64](duration.nanos)}
        left := Timespec.{}
        loop {
            result :: runtime.linux_syscall(SYS_CLOCK_NANOSLEEP, CLOCK_MONOTONIC, 0, cast[u64](&wanted), cast[u64](&left))
            if result != EINTR_RESULT {
                return void
            }
            wanted = left
        }
    }

    /**
     * Give the process's standard input, descriptor 0.
     *
     * @return file Descriptor 0, whether or not it's open: reading a closed one fails then.
     * @return error Always null.
     */
    system_standard_input :: fn() -> (file : File, error : OsError?) {
        return File.{handle = 0}, null
    }

    /**
     * Count the CPUs in the process's affinity mask, with sched_getaffinity.
     *
     * @return Their count; 0 when sched_getaffinity fails.
     */
    system_cpu_count :: fn() -> usize {
        // Room for 4096 CPUs
        mask : u64[64]
        written :: runtime.linux_syscall(SYS_SCHED_GETAFFINITY, 0, cast[u64](size_of(u64[64])), cast[u64](&mask[0]))
        if failed(written) {
            return 0
        }
        count : usize = 0
        for word, index in mask {
            if cast[u64](index) * 8 < written {
                count += cast[usize](intrinsics.count_ones(word))
            }
        }
        return count
    }

    /** Which of Stat's words holds st_size, in both struct stat layouts. */
    STAT_SIZE_WORD :: 6
    /** Which holds st_mtime's seconds; the next its nanoseconds. */
    STAT_MODIFIED_WORD :: 11

    /**
     * Find what's at a path, with newfstatat, following links.
     *
     * @param path The path, at most PATH_BUFFER_SIZE - 1 bytes.
     * @return found Its kind, size and modification time; a zeroed Metadata on failure.
     * @return error InvalidPath for a path too long or holding a 0 byte; newfstatat's error (error_of), like NotFound;
     *     or null.
     */
    system_metadata :: fn(path : string) -> (found : Metadata, error : OsError?) {
        buffer : u8[PATH_BUFFER_SIZE]
        if !terminated(path, buffer) {
            return Metadata.{}, OsError.InvalidPath
        }
        status : Stat
        result :: runtime.linux_syscall(SYS_NEWFSTATAT, AT_FDCWD, cast[u64](&buffer[0]), cast[u64](&status), 0)
        if failed(result) {
            return Metadata.{}, error_of(result)
        }
        folder :: cast[u32](status.words[STAT_MODE_WORD] & 0xffff_ffff) & S_IFMT == S_IFDIR
        written :: runtime.Instant.{
            seconds = cast[i64](status.words[STAT_MODIFIED_WORD]),
            nanos = cast[u32](status.words[STAT_MODIFIED_WORD + 1] % 1_000_000_000),
        }
        return Metadata.{
            kind = if folder { PathKind.DIRECTORY } else { PathKind.FILE },
            size = if folder { cast[u64](0) } else { status.words[STAT_SIZE_WORD] },
            modified = written,
        }, null
    }

    /**
     * Find whether an environment entry, NAME=value, is a name's.
     *
     * @param entry The entry, a 0-terminated string.
     * @param name The name.
     * @return Whether the entry starts with name and an '='.
     */
    entry_is_named :: fn(entry : rawptr, name : string) -> bool {
        for character, index in name {
            if cast[ptr[u8]](entry + index)^ != cast[u8](character) {
                return false
            }
        }
        return cast[ptr[u8]](entry + name.count)^ == cast[u8]('=')
    }

    /**
     * Set or remove an environment variable: a new envp, the process state's environment_pointers, with every entry
     * but name's, then name's new one when setting. The new list and entry come from runtime.PAGES_ALLOCATOR, as the
     * environment lasts as long as the process, and the old list is left, as another thread may be reading it.
     *
     * @param name The name, checked by environment.hsc.
     * @param value The value, checked; not used when removing.
     * @param setting Whether it's set to value, or removed.
     * @return Null once it's done, or OutOfMemory.
     */
    system_set_environment :: fn(name : string, value : string, setting : bool) -> OsError? {
        state :: intrinsics.process_state()
        old :: state.environment_pointers
        count : usize = 0
        if old != null {
            loop {
                if cast[ptr[rawptr]](old + count * 8)^ == null {
                    break
                }
                count += 1
            }
        }
        pointers, list_error :: runtime.new_array(rawptr, count + 2, runtime.PAGES_ALLOCATOR)
        if list_error != null {
            return OsError.OutOfMemory
        }
        kept : usize = 0
        for index in 0..<count {
            entry :: cast[ptr[rawptr]](old + index * 8)^
            if !entry_is_named(entry, name) && kept < pointers.count {
                pointers[kept] = entry
                kept += 1
            }
        }
        if setting {
            // NAME=value and its 0
            text, text_error :: runtime.new_array(u8, name.count + value.count + 2, runtime.PAGES_ALLOCATOR)
            if text_error != null {
                runtime.free_array(pointers, runtime.PAGES_ALLOCATOR)
                return OsError.OutOfMemory
            }
            for character, index in name {
                if index < text.count {
                    text[index] = cast[u8](character)
                }
            }
            if name.count < text.count {
                text[name.count] = cast[u8]('=')
            }
            for character, index in value {
                at :: name.count + 1 + index
                if at < text.count {
                    text[at] = cast[u8](character)
                }
            }
            if kept < pointers.count {
                pointers[kept] = cast[rawptr](text.data)
                kept += 1
            }
        }
        if kept < pointers.count {
            pointers[kept] = null
        }
        state.environment_pointers = cast[rawptr](pointers.data)
        return null
    }

    /**
     * List the environment's variables, from the process state's environment_pointers.
     *
     * @param listing Where they're added, grown from context.allocator.
     * @param allocator Where names and values are allocated from.
     * @return Null, or OutOfMemory.
     */
    system_list_environment :: fn(listing : ptr[mut EnvironmentVariable[..]], allocator : runtime.Allocator) -> OsError? {
        pointers :: intrinsics.process_state().environment_pointers
        if pointers == null {
            return null
        }
        index : usize = 0
        loop {
            entry :: cast[ptr[rawptr]](pointers + index * 8)^
            if entry == null {
                return null
            }
            index += 1
            text :: runtime.cstring_view(entry, runtime.ARGUMENT_TEXT_LIMIT) or_continue
            error :: add_environment_entry(listing, text, allocator)
            if error != null {
                return error
            }
        }
    }

    /**
     * Give the folder for temporary files: TMPDIR when it's set and not empty, or /tmp.
     *
     * @param allocator Where the path is allocated from.
     * @return path The path, which the caller owns.
     * @return error OutOfMemory when it couldn't be allocated, or null.
     */
    system_temporary_directory :: fn(allocator : runtime.Allocator) -> (path #unrestricted : string, error : OsError?) {
        value, error :: system_get_environment("TMPDIR", allocator)
        if error == null && value.count > 0 {
            return value, null
        }
        if error == .OutOfMemory {
            return "", error
        }
        return copy_string("/tmp", allocator)
    }
}
#else_if OS == .SlopOS {
    import slop_os from "std:os/slop_os"

    /**
     * Pause for a duration with a port_wait to a deadline, on a port of its own that nothing is bound to.
     *
     * @param duration How long, more than 0.
     */
    system_sleep :: fn(duration : runtime.Duration) {
        now :: slop_os.clock_monotonic() or_return void
        nanoseconds :: cast[u64](duration.seconds) * 1_000_000_000 + cast[u64](duration.nanos)
        deadline := now + nanoseconds
        if deadline < now || deadline == slop_os.NO_DEADLINE {
            deadline = slop_os.NO_DEADLINE - 1
        }
        port :: slop_os.port_create(slop_os.startup_block().budget) or_return void
        packets : slop_os.Packet[1]
        loop {
            // Nothing is bound to it, so only the deadline ends the wait
            waited :: slop_os.port_wait(port, packets, deadline) or_break
            if waited == 0 {
                break
            }
        }
        _ = slop_os.handle_close(cast[slop_os.Handle](port))
    }

    /**
     * Refuse standard input, which SlopOS's programs don't have: a terminal is a protocol of its own.
     *
     * @return file The zero File.
     * @return error Always Unsupported.
     */
    system_standard_input :: fn() -> (file : File, error : OsError?) {
        return File.{}, OsError.Unsupported
    }

    /**
     * Count the CPUs the system has, from the startup block.
     *
     * @return Their count.
     */
    system_cpu_count :: fn() -> usize {
        return cast[usize](slop_os.startup_block().cpu_count)
    }

    /**
     * Find what's at a path beneath the working directory: its kind, and a file's size, from opening it to read.
     *
     * @param path The path, beneath the working directory.
     * @return found Its kind and size, with no modification time, which SlopOS's files don't keep; a zeroed Metadata
     *     on failure.
     * @return error InvalidPath for a path that isn't beneath; NotFound when nothing is there; the open's or the
     *     size's error; or null.
     */
    system_metadata :: fn(path : string) -> (found : Metadata, error : OsError?) {
        if !is_beneath(path) {
            return Metadata.{}, OsError.InvalidPath
        }
        kind :: system_path_kind(path)
        if kind == .NOTHING {
            return Metadata.{}, OsError.NotFound
        }
        if kind == .DIRECTORY {
            return Metadata.{kind = .DIRECTORY}, null
        }
        file, open_error :: system_open(path, .READ)
        if open_error != null {
            return Metadata.{}, open_error
        }
        defer system_close(file)
        size, size_error :: system_file_size(file)
        if size_error != null {
            return Metadata.{}, size_error
        }
        return Metadata.{kind = .FILE, size = size}, null
    }

    /**
     * Refuse to set or remove an environment variable, as there's no environment.
     *
     * @param name The name, which isn't looked at.
     * @param value The value, which isn't looked at.
     * @param setting Whether it was to be set.
     * @return Always Unsupported.
     */
    system_set_environment :: fn(name : string, value : string, setting : bool) -> OsError? {
        return OsError.Unsupported
    }

    /**
     * Refuse to list the environment, as there's none.
     *
     * @param listing The list, left empty.
     * @param allocator Where names would be allocated from; nothing is.
     * @return Always Unsupported.
     */
    system_list_environment :: fn(listing : ptr[mut EnvironmentVariable[..]], allocator : runtime.Allocator) -> OsError? {
        return OsError.Unsupported
    }

    /**
     * Refuse a folder for temporary files: a SlopOS program has paths only beneath the folders it was given.
     *
     * @param allocator Where the path would be allocated from; nothing is.
     * @return path "".
     * @return error Always Unsupported.
     */
    system_temporary_directory :: fn(allocator : runtime.Allocator) -> (path #unrestricted : string, error : OsError?) {
        return "", OsError.Unsupported
    }
}
#else {
    /**
     * Return at once, as there's no system to wait with.
     *
     * @param duration How long it would have been.
     */
    system_sleep :: fn(duration : runtime.Duration) {}

    /**
     * Refuse standard input, as there's no system to give it.
     *
     * @return file The zero File.
     * @return error Always Unsupported.
     */
    system_standard_input :: fn() -> (file : File, error : OsError?) {
        return File.{}, OsError.Unsupported
    }

    /**
     * Say there's one CPU, as there's no system to ask.
     *
     * @return 1.
     */
    system_cpu_count :: fn() -> usize {
        return 1
    }

    /**
     * Refuse to look at a path, as there's no file system.
     *
     * @param path The path, which isn't looked at.
     * @return found A zeroed Metadata.
     * @return error Always Unsupported.
     */
    system_metadata :: fn(path : string) -> (found : Metadata, error : OsError?) {
        return Metadata.{}, OsError.Unsupported
    }

    /**
     * Refuse to set or remove an environment variable, as there's no environment.
     *
     * @param name The name, which isn't looked at.
     * @param value The value, which isn't looked at.
     * @param setting Whether it was to be set.
     * @return Always Unsupported.
     */
    system_set_environment :: fn(name : string, value : string, setting : bool) -> OsError? {
        return OsError.Unsupported
    }

    /**
     * Refuse to list the environment, as there's none.
     *
     * @param listing The list, left empty.
     * @param allocator Where names would be allocated from; nothing is.
     * @return Always Unsupported.
     */
    system_list_environment :: fn(listing : ptr[mut EnvironmentVariable[..]], allocator : runtime.Allocator) -> OsError? {
        return OsError.Unsupported
    }

    /**
     * Refuse a folder for temporary files, as there's no file system.
     *
     * @param allocator Where the path would be allocated from; nothing is.
     * @return path "".
     * @return error Always Unsupported.
     */
    system_temporary_directory :: fn(allocator : runtime.Allocator) -> (path #unrestricted : string, error : OsError?) {
        return "", OsError.Unsupported
    }
}
