package time

import runtime from "base:runtime"

/**
 * A stopwatch on context.clock's monotonic time: it counts while running, keeps its count while stopped, and can be
 * read either way.
 *
 *     watch := time.start_stopwatch()
 *     load_everything()
 *     took :: time.stopwatch_elapsed(&watch)
 *
 * It's a value, read where it's used; every function reads context.clock, so it has to be the same clock throughout.
 */
Stopwatch :: struct {
    /** When it was last started or resumed; meaningful only while running. */
    started : runtime.MonotonicTime,
    /** The nanoseconds it counted before then, never negative. */
    counted : i64,
    /** Whether it's counting now. */
    running : bool,
}

/**
 * Make a stopwatch that's counting from now.
 *
 * @return The stopwatch, running, at 0.
 */
start_stopwatch :: fn() -> Stopwatch {
    return Stopwatch.{started = monotonic(), counted = 0, running = true}
}

/**
 * Read how long a stopwatch has counted, without stopping it.
 *
 * @param watch The stopwatch; only read.
 * @return Its count: what it counted before, plus the time since it was last started while it's running. Never
 *     negative.
 */
stopwatch_elapsed :: fn(watch : ptr[Stopwatch]) -> Duration {
    return from_nanoseconds(stopwatch_nanoseconds(watch))
}

/**
 * Stop a stopwatch, keeping its count; stopping one that's stopped changes nothing.
 *
 * @param watch The stopwatch.
 * @return Its count, as stopwatch_elapsed gives it.
 */
stop_stopwatch :: fn(watch : ptr[mut Stopwatch]) -> Duration {
    watch.counted = stopwatch_nanoseconds(watch)
    watch.running = false
    return from_nanoseconds(watch.counted)
}

/**
 * Start a stopped stopwatch counting again, from its count; resuming one that's running changes nothing.
 *
 * @param watch The stopwatch.
 */
resume_stopwatch :: fn(watch : ptr[mut Stopwatch]) {
    if !watch.running {
        watch.started = monotonic()
        watch.running = true
    }
}

/**
 * Take a stopwatch's count and start it again from 0, running, as for a lap.
 *
 * @param watch The stopwatch, running at 0 afterwards whether it was running or not.
 * @return Its count before, as stopwatch_elapsed gives it.
 */
restart_stopwatch :: fn(watch : ptr[mut Stopwatch]) -> Duration {
    now :: monotonic()
    counted := watch.counted
    if watch.running {
        counted += nanoseconds_from(watch.started, now)
    }
    watch.started = now
    watch.counted = 0
    watch.running = true
    return from_nanoseconds(counted)
}

/**
 * Count a stopwatch's nanoseconds.
 *
 * @param watch The stopwatch.
 * @return What it counted before, plus the time since it was started while it's running.
 */
stopwatch_nanoseconds :: fn(watch : ptr[Stopwatch]) -> i64 {
    if !watch.running {
        return watch.counted
    }
    return watch.counted + nanoseconds_from(watch.started, monotonic())
}

/**
 * Count the nanoseconds from one monotonic reading to a later one.
 *
 * @param start The earlier reading.
 * @param end The later reading, from the same clock.
 * @return end - start; 0 if end reads as earlier, which a monotonic clock never should.
 */
nanoseconds_from :: fn(start : runtime.MonotonicTime, end : runtime.MonotonicTime) -> i64 {
    difference :: cast[i64](end) - cast[i64](start)
    return if difference > 0 { difference } else { 0 }
}
