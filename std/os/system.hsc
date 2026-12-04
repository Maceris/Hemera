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
}
