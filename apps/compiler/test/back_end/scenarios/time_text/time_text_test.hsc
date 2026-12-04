/*
 * std/time's durations, stopwatch and RFC 3339: durations made from each unit, counted and compared, written and read
 * back as Go writes them; a stopwatch on a clock the test moves by hand; and RFC 3339 text written in UTC and in
 * offsets, read back, and refused where it's malformed or out of range.
 */
package time_text_test

import runtime from "base:runtime"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import time from "std:time"

/** The first count bytes of buffer as a string; "" when count is past its end. */
written :: fn(buffer : u8[], count : usize) -> string {
    if count > buffer.count {
        return ""
    }
    return string_of_bytes(buffer[0..<count])
}

/** A duration as append_duration writes it, in buffer. */
duration_text :: fn(duration : time.Duration, buffer : mut u8[]) -> string {
    text := text_buffer.make(buffer)
    time.append_duration(&text, duration)
    return written(buffer, text.count)
}

/** An instant as append_rfc3339 writes it, in buffer; "refused" when it gives false. */
rfc3339_text :: fn(t : time.Instant, buffer : mut u8[], offset := 0, digits := -1) -> string {
    text := text_buffer.make(buffer)
    if !time.append_rfc3339(&text, t, offset, digits) {
        return "refused"
    }
    return written(buffer, text.count)
}

makes_and_counts_durations #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, time.from_nanoseconds(1_500_000_000), time.Duration.{1, 500_000_000}, "nanoseconds")
    testing.expect_eq(t, time.from_nanoseconds(-1), time.Duration.{-1, 999_999_999}, "a negative one rounds down")
    testing.expect_eq(t, time.from_microseconds(-1_500_000), time.Duration.{-2, 500_000_000}, "microseconds")
    testing.expect_eq(t, time.from_milliseconds(2_250), time.Duration.{2, 250_000_000}, "milliseconds")
    testing.expect_eq(t, time.from_seconds(7), time.Duration.{7, 0}, "seconds")
    testing.expect_eq(t, time.from_minutes(-2), time.Duration.{-120, 0}, "minutes")
    testing.expect_eq(t, time.from_hours(3), time.Duration.{10_800, 0}, "hours")
    testing.expect_eq(t, time.total_nanoseconds(time.Duration.{-2, 500_000_000}), -1_500_000_000, "back to nanoseconds")
    most :: time.from_nanoseconds(9_223_372_036_854_775_807)
    least :: time.from_nanoseconds(-9_223_372_036_854_775_807 - 1)
    testing.expect_eq(t, time.total_nanoseconds(most), 9_223_372_036_854_775_807, "i64's largest")
    testing.expect_eq(t, time.total_nanoseconds(least), -9_223_372_036_854_775_807 - 1, "and its smallest")
    testing.expect_eq(t, time.total_nanoseconds(time.add_durations(most, time.from_nanoseconds(1))), null, "past it")
    testing.expect_eq(t, time.total_nanoseconds(time.from_seconds(-9_223_372_037)), null, "and before")
    testing.expect_eq(t, time.total_milliseconds(time.from_microseconds(-1_500)), -2, "milliseconds round down")
    testing.expect_eq(t, time.seconds_f64(time.from_milliseconds(-250)), -0.25, "as a float")
    sum :: time.add_durations(time.Duration.{1, 600_000_000}, time.Duration.{2, 700_000_000})
    testing.expect_eq(t, sum, time.Duration.{4, 300_000_000}, "added, the nanos carried")
    difference :: time.subtract_durations(time.Duration.{1, 200_000_000}, time.Duration.{2, 700_000_000})
    testing.expect_eq(t, difference, time.Duration.{-2, 500_000_000}, "subtracted, below 0")
    testing.expect_eq(t, time.compare_durations(time.from_milliseconds(-1), time.from_seconds(0)), -1, "shorter")
    testing.expect_eq(t, time.compare_durations(time.from_seconds(2), time.from_milliseconds(2_000)), 0, "equal")
    testing.expect_eq(t, time.compare_durations(time.from_nanoseconds(2), time.from_nanoseconds(1)), 1, "longer")
    return .Ok
}

writes_durations #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[64]
    testing.expect_eq(t, duration_text(time.from_seconds(0), buffer[0..<64]), "0s", "none")
    testing.expect_eq(t, duration_text(time.from_nanoseconds(12), buffer[0..<64]), "12ns", "nanoseconds")
    testing.expect_eq(t, duration_text(time.from_nanoseconds(1_500), buffer[0..<64]), "1.5us", "microseconds")
    testing.expect_eq(t, duration_text(time.from_microseconds(250), buffer[0..<64]), "250us", "whole microseconds")
    testing.expect_eq(t, duration_text(time.from_nanoseconds(1_000_001), buffer[0..<64]), "1.000001ms", "milliseconds")
    testing.expect_eq(t, duration_text(time.from_milliseconds(1_500), buffer[0..<64]), "1.5s", "seconds")
    testing.expect_eq(t, duration_text(time.from_milliseconds(90_250), buffer[0..<64]), "1m30.25s", "minutes")
    testing.expect_eq(t, duration_text(time.from_hours(1), buffer[0..<64]), "1h0m0s", "an hour")
    testing.expect_eq(t, duration_text(time.from_seconds(3_723), buffer[0..<64]), "1h2m3s", "each unit")
    testing.expect_eq(t, duration_text(time.from_milliseconds(-1_500), buffer[0..<64]), "-1.5s", "negative")
    testing.expect_eq(t, duration_text(time.from_nanoseconds(-1), buffer[0..<64]), "-1ns", "a nanosecond back")
    least :: time.from_nanoseconds(-9_223_372_036_854_775_807 - 1)
    testing.expect_eq(t, duration_text(least, buffer[0..<64]), "-2562047h47m16.854775808s", "the most negative")
    return .Ok
}

reads_durations #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, time.parse_duration("1h30m"), .Ok(time.from_minutes(90)), "hours and minutes")
    testing.expect_eq(t, time.parse_duration("-1.5s"), .Ok(time.from_milliseconds(-1_500)), "a negative fraction")
    testing.expect_eq(t, time.parse_duration("+250ms"), .Ok(time.from_milliseconds(250)), "a plus sign")
    testing.expect_eq(t, time.parse_duration("0"), .Ok(time.from_seconds(0)), "a bare 0")
    testing.expect_eq(t, time.parse_duration(".5us"), .Ok(time.from_nanoseconds(500)), "no whole part")
    testing.expect_eq(t, time.parse_duration("3\u{b5}s"), .Ok(time.from_microseconds(3)), "the micro sign")
    testing.expect_eq(t, time.parse_duration("3\u{3bc}s"), .Ok(time.from_microseconds(3)), "the Greek mu")
    testing.expect_eq(t, time.parse_duration("1.0000000019s"), .Ok(time.from_nanoseconds(1_000_000_001)), "past nanoseconds, cut")
    testing.expect_eq(t, time.parse_duration("2h45m30.5s"), .Ok(time.from_milliseconds(9_930_500)), "three parts")
    testing.expect_eq(t, time.parse_duration("2562047h47m16.854775807s"), .Ok(time.from_nanoseconds(9_223_372_036_854_775_807)), "the most")
    testing.expect_eq(t, time.parse_duration("2562047h47m16.854775808s"), .Error(.OutOfRange), "past it")
    testing.expect_eq(t, time.parse_duration("99999999999999999999ns"), .Error(.OutOfRange), "too many digits")
    for bad in string.["", "-", "5", "1x", "1.s5", "h", "1h 2m", ".s", "0s0", "1hm"] {
        testing.expect_eq(t, time.parse_duration(bad), .Error(.Malformed), "malformed")
    }
    buffer : u8[64]
    for each in i64.[0, 1, 999, 1_500, 2_000_000, 61_000_000_000, -3_600_000_000_001] {
        duration :: time.from_nanoseconds(each)
        testing.expect_eq(t, time.parse_duration(duration_text(duration, buffer[0..<64])), .Ok(duration), "read back")
    }
    return .Ok
}

/** A clock the test moves: its data points at the monotonic nanoseconds it reads. */
hand_monotonic :: fn(data : mut rawptr) -> runtime.MonotonicTime {
    return cast[runtime.MonotonicTime](cast[ptr[i64]](data)^)
}

/** The hand clock's wall time, which it doesn't have. */
hand_wall :: fn(data : mut rawptr) -> Result[time.Instant, runtime.ClockError] {
    return .Error(.Unavailable)
}

times_with_a_stopwatch #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    // On the heap, since a context can't point into the stack
    reading :: runtime.new(i64)
    defer runtime.free(reading)
    reading^ = 1_000
    clock :: runtime.new(runtime.Clock)
    defer runtime.free(clock)
    clock^ = runtime.Clock.{data = cast[mut rawptr](reading), monotonic = hand_monotonic, wall = hand_wall}
    push_context hand_clock (clock = clock) {
        watch := time.start_stopwatch()
        reading^ += 500
        testing.expect_eq(t, time.stopwatch_elapsed(&watch), time.from_nanoseconds(500), "counting")
        testing.expect_eq(t, time.stop_stopwatch(&watch), time.from_nanoseconds(500), "stopped")
        reading^ += 10_000
        testing.expect_eq(t, time.stopwatch_elapsed(&watch), time.from_nanoseconds(500), "not counting while stopped")
        time.resume_stopwatch(&watch)
        reading^ += 250
        testing.expect_eq(t, time.stopwatch_elapsed(&watch), time.from_nanoseconds(750), "counting on from its count")
        time.resume_stopwatch(&watch)
        testing.expect_eq(t, time.stopwatch_elapsed(&watch), time.from_nanoseconds(750), "resuming a running one: nothing")
        testing.expect_eq(t, time.restart_stopwatch(&watch), time.from_nanoseconds(750), "a lap")
        reading^ += 2_000_000_000
        testing.expect_eq(t, time.stopwatch_elapsed(&watch), time.from_seconds(2), "from 0 after it")
        reading^ -= 5
        testing.expect_eq(t, time.stopwatch_elapsed(&watch), time.from_nanoseconds(1_999_999_995), "a clock going back")
    }
    return .Ok
}

writes_rfc3339 #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[64]
    moment :: time.Instant.{1_796_290_200, 0}
    testing.expect_eq(t, rfc3339_text(moment, buffer[0..<64]), "2026-12-03T09:30:00Z", "UTC")
    testing.expect_eq(t, rfc3339_text(moment, buffer[0..<64], 330), "2026-12-03T15:00:00+05:30", "an offset east")
    testing.expect_eq(t, rfc3339_text(moment, buffer[0..<64], -600), "2026-12-02T23:30:00-10:00", "west, the day before")
    fraction :: time.Instant.{1_796_290_200, 250_000_000}
    testing.expect_eq(t, rfc3339_text(fraction, buffer[0..<64]), "2026-12-03T09:30:00.25Z", "a fraction as needed")
    testing.expect_eq(t, rfc3339_text(fraction, buffer[0..<64], 0, 3), "2026-12-03T09:30:00.250Z", "three digits")
    testing.expect_eq(t, rfc3339_text(fraction, buffer[0..<64], 0, 0), "2026-12-03T09:30:00Z", "none")
    late :: time.Instant.{0, 999_999_999}
    testing.expect_eq(t, rfc3339_text(late, buffer[0..<64], 0, 1), "1970-01-01T00:00:00.9Z", "cut, not rounded")
    testing.expect_eq(t, rfc3339_text(late, buffer[0..<64]), "1970-01-01T00:00:00.999999999Z", "every digit")
    testing.expect_eq(t, rfc3339_text(time.Instant.{-62_135_596_800, 0}, buffer[0..<64]), "0001-01-01T00:00:00Z", "year 1")
    testing.expect_eq(t, rfc3339_text(time.Instant.{253_402_300_800, 0}, buffer[0..<64]), "refused", "year 10000")
    testing.expect_eq(t, rfc3339_text(moment, buffer[0..<64], 24 * 60), "refused", "an offset of a day")
    testing.expect_eq(t, rfc3339_text(moment, buffer[0..<64], 0, 10), "refused", "ten digits")
    return .Ok
}

reads_rfc3339 #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    moment :: time.Instant.{1_796_290_200, 0}
    utc :: time.Rfc3339Time.{instant = moment, offset_minutes = 0}
    testing.expect_eq(t, time.parse_rfc3339("2026-12-03T09:30:00Z"), .Ok(utc), "UTC")
    testing.expect_eq(t, time.parse_rfc3339("2026-12-03t09:30:00z"), .Ok(utc), "lowercase")
    testing.expect_eq(t, time.parse_rfc3339("2026-12-03 09:30:00Z"), .Ok(utc), "a space")
    east :: time.Rfc3339Time.{instant = moment, offset_minutes = 330}
    testing.expect_eq(t, time.parse_rfc3339("2026-12-03T15:00:00+05:30"), .Ok(east), "an offset east")
    west :: time.Rfc3339Time.{instant = moment, offset_minutes = -600}
    testing.expect_eq(t, time.parse_rfc3339("2026-12-02T23:30:00-10:00"), .Ok(west), "and west")
    testing.expect_eq(t, time.parse_rfc3339("2026-12-03T09:30:00-00:00"), .Ok(utc), "-00:00 as UTC")
    fraction :: time.Rfc3339Time.{instant = time.Instant.{1_796_290_200, 250_000_000}, offset_minutes = 0}
    testing.expect_eq(t, time.parse_rfc3339("2026-12-03T09:30:00.25Z"), .Ok(fraction), "a fraction")
    testing.expect_eq(t, time.parse_rfc3339("2026-12-03T09:30:00.2500000009Z"), .Ok(fraction), "past nanoseconds, cut")
    leap :: time.Rfc3339Time.{instant = time.Instant.{1_709_164_800, 0}, offset_minutes = 0}
    testing.expect_eq(t, time.parse_rfc3339("2024-02-29T00:00:00Z"), .Ok(leap), "a leap day")
    for bad in string.[
        "", "2026-12-03", "2026-12-03T09:30:00", "2026-12-03T09:30Z", "2026/12/03T09:30:00Z", "2026-12-03X09:30:00Z",
        "2026-12-03T09:30:00.Z", "2026-12-03T09:30:00+0530", "2026-12-03T09:30:00Z ", "2026-1-03T09:30:00Z",
        "+2026-12-03T09:30:00Z",
    ] {
        testing.expect_eq(t, time.parse_rfc3339(bad), .Error(.Malformed), "malformed")
    }
    for far in string.[
        "2026-13-01T00:00:00Z", "2026-00-01T00:00:00Z", "2026-04-31T00:00:00Z", "2023-02-29T00:00:00Z",
        "2026-12-03T24:00:00Z", "2026-12-03T23:60:00Z", "2026-12-31T23:59:60Z", "2026-12-03T09:30:00+24:00",
        "2026-12-03T09:30:00+05:60",
    ] {
        testing.expect_eq(t, time.parse_rfc3339(far), .Error(.OutOfRange), "out of range")
    }
    buffer : u8[64]
    for each in time.Instant.[time.Instant.{0, 0}, time.Instant.{-1, 5}, time.Instant.{951_782_400, 123_456_789}] {
        for offset in int.[0, 330, -45] {
            text :: rfc3339_text(each, buffer[0..<64], offset)
            testing.expect_eq(t, time.parse_rfc3339(text), .Ok(time.Rfc3339Time.{instant = each, offset_minutes = offset}), "read back")
        }
    }
    return .Ok
}
