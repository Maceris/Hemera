package time

import runtime from "base:runtime"
import text_buffer from "std:text_buffer"

/** Why text couldn't be read as a duration or a time. */
TextError :: enum {
    /** It isn't in the form asked for: a character out of place, a part missing, or text left over. */
    Malformed,
    /**
     * It's in the form, but a value is out of range: a month 13, a 31st of April, or a duration past i64's nanoseconds.
     */
    OutOfRange,
}

/** Nanoseconds in a microsecond. */
NANOSECONDS_PER_MICROSECOND : i64 : 1_000
/** Nanoseconds in a millisecond. */
NANOSECONDS_PER_MILLISECOND : i64 : 1_000_000
/** Nanoseconds in a minute. */
NANOSECONDS_PER_MINUTE : i64 : 60_000_000_000
/** Nanoseconds in an hour. */
NANOSECONDS_PER_HOUR : i64 : 3_600_000_000_000

/**
 * Make a duration of a number of nanoseconds.
 *
 * @param count The nanoseconds, of either sign: i64's range is about 292 years each way.
 * @return The duration, its seconds rounded down so its nanos are 0 to 999,999,999.
 */
from_nanoseconds :: fn(count : i64) -> Duration {
    whole :: floor_divide(count, runtime.NANOSECONDS_PER_SECOND)
    return Duration.{whole, cast[u32](count - whole * runtime.NANOSECONDS_PER_SECOND)}
}

/**
 * Make a duration of a number of microseconds.
 *
 * @param count The microseconds, of either sign; any i64 fits.
 * @return The duration, its seconds rounded down so its nanos are 0 to 999,999,999.
 */
from_microseconds :: fn(count : i64) -> Duration {
    whole :: floor_divide(count, 1_000_000)
    return Duration.{whole, cast[u32]((count - whole * 1_000_000) * NANOSECONDS_PER_MICROSECOND)}
}

/**
 * Make a duration of a number of milliseconds.
 *
 * @param count The milliseconds, of either sign; any i64 fits.
 * @return The duration, its seconds rounded down so its nanos are 0 to 999,999,999.
 */
from_milliseconds :: fn(count : i64) -> Duration {
    whole :: floor_divide(count, 1_000)
    return Duration.{whole, cast[u32]((count - whole * 1_000) * NANOSECONDS_PER_MILLISECOND)}
}

/**
 * Make a duration of a number of seconds.
 *
 * @param count The seconds, of either sign; any i64 fits.
 * @return The duration, with no nanos.
 */
from_seconds :: fn(count : i64) -> Duration {
    return Duration.{count, 0}
}

/**
 * Make a duration of a number of minutes.
 *
 * @param count The minutes, of either sign; its seconds have to fit an i64, so up to about 1.5 * 10^17 each way.
 * @return The duration, with no nanos.
 */
from_minutes :: fn(count : i64) -> Duration {
    return Duration.{count * 60, 0}
}

/**
 * Make a duration of a number of hours.
 *
 * @param count The hours, of either sign; its seconds have to fit an i64, so up to about 2.5 * 10^15 each way.
 * @return The duration, with no nanos.
 */
from_hours :: fn(count : i64) -> Duration {
    return Duration.{count * 3600, 0}
}

/**
 * Count a duration's nanoseconds.
 *
 * @param duration The duration.
 * @return Its nanoseconds; null when they don't fit an i64, past about 292 years either way.
 */
total_nanoseconds :: fn(duration : Duration) -> i64? {
    // i64's range in seconds is -9,223,372,036.854775808 to 9,223,372,036.854775807
    if duration.seconds > -9_223_372_037 && duration.seconds < 9_223_372_036 {
        return duration.seconds * runtime.NANOSECONDS_PER_SECOND + cast[i64](duration.nanos)
    }
    if duration.seconds == 9_223_372_036 && duration.nanos <= 854_775_807 {
        return duration.seconds * runtime.NANOSECONDS_PER_SECOND + cast[i64](duration.nanos)
    }
    if duration.seconds == -9_223_372_037 && duration.nanos >= 145_224_192 {
        return (duration.seconds + 1) * runtime.NANOSECONDS_PER_SECOND
            + (cast[i64](duration.nanos) - runtime.NANOSECONDS_PER_SECOND)
    }
    return null
}

/**
 * Count a duration's whole milliseconds, rounded down: -1.5 ms is -2.
 *
 * @param duration The duration; its seconds times 1,000 has to fit an i64, so up to about 292 million years.
 * @return Its milliseconds.
 */
total_milliseconds :: fn(duration : Duration) -> i64 {
    return duration.seconds * 1_000 + cast[i64](duration.nanos) / NANOSECONDS_PER_MILLISECOND
}

/**
 * Give a duration in seconds as a float, for arithmetic and display where nanoseconds needn't be exact.
 *
 * @param duration The duration.
 * @return Its seconds with their fraction, which an f64 holds to the nanosecond for about 104 days either way, and more
 *     roughly beyond.
 */
seconds_f64 :: fn(duration : Duration) -> f64 {
    return cast[f64](duration.seconds) + cast[f64](duration.nanos) / 1_000_000_000.0
}

/**
 * Add two durations.
 *
 * @param a The first.
 * @param b The second.
 * @return Their sum, its nanos 0 to 999,999,999. Overflowing its seconds isn't checked.
 */
add_durations :: fn(a : Duration, b : Duration) -> Duration {
    nanos :: a.nanos + b.nanos
    if nanos >= 1_000_000_000 {
        return Duration.{a.seconds + b.seconds + 1, nanos - 1_000_000_000}
    }
    return Duration.{a.seconds + b.seconds, nanos}
}

/**
 * Subtract one duration from another.
 *
 * @param a The duration subtracted from.
 * @param b The duration subtracted.
 * @return a - b, its nanos 0 to 999,999,999. Overflowing its seconds isn't checked.
 */
subtract_durations :: fn(a : Duration, b : Duration) -> Duration {
    if a.nanos >= b.nanos {
        return Duration.{a.seconds - b.seconds, a.nanos - b.nanos}
    }
    return Duration.{a.seconds - b.seconds - 1, a.nanos + 1_000_000_000 - b.nanos}
}

/**
 * Compare two durations.
 *
 * @param a The duration asked about.
 * @param b The duration it's compared to.
 * @return -1 when a is shorter (or more negative), 0 when they're equal, 1 when it's longer.
 */
compare_durations :: fn(a : Duration, b : Duration) -> int {
    if a.seconds != b.seconds {
        return if a.seconds < b.seconds { -1 } else { 1 }
    }
    if a.nanos != b.nanos {
        return if a.nanos < b.nanos { -1 } else { 1 }
    }
    return 0
}

/**
 * Append a duration as text, as Go writes one: hours, minutes and seconds from a second up ("1h2m3.5s", "1h0m0s",
 * "1m30.25s"), and one unit below it ("1.5ms", "250us", "12ns"), with a '-' in front of a negative one and
 * "0s" for none. Fractions have no trailing zeros. parse_duration reads it back.
 *
 * @param text Where it's appended; what doesn't fit is cut off, as TextBuffer does.
 * @param duration The duration; any fits.
 */
append_duration :: fn(text : ptr[mut text_buffer.TextBuffer], duration : Duration) {
    // The magnitude, as whole seconds and nanoseconds, in u64 so the most negative duration has one
    whole := cast[u64](duration.seconds)
    nanos := cast[u64](duration.nanos)
    if duration.seconds < 0 {
        text_buffer.append(text, "-")
        whole = 0 - whole
        if nanos > 0 {
            whole -= 1
            nanos = 1_000_000_000 - nanos
        }
    }
    if whole == 0 {
        if nanos == 0 {
            text_buffer.append(text, "0s")
        }
        else if nanos < 1_000 {
            text_buffer.append_unsigned(text, nanos)
            text_buffer.append(text, "ns")
        }
        else if nanos < 1_000_000 {
            append_with_fraction(text, nanos / 1_000, nanos % 1_000, 3)
            text_buffer.append(text, "us")
        }
        else {
            append_with_fraction(text, nanos / 1_000_000, nanos % 1_000_000, 6)
            text_buffer.append(text, "ms")
        }
        return void
    }
    if whole >= 3600 {
        text_buffer.append_unsigned(text, whole / 3600)
        text_buffer.append(text, "h")
    }
    if whole >= 60 {
        text_buffer.append_unsigned(text, whole / 60 % 60)
        text_buffer.append(text, "m")
    }
    append_with_fraction(text, whole % 60, nanos, 9)
    text_buffer.append(text, "s")
}

/**
 * Append a whole number and its fraction, with the fraction's trailing zeros dropped and no '.' for none.
 *
 * @param text Where it's appended.
 * @param whole The whole part.
 * @param fraction The fraction, as a count of 10^-digits.
 * @param digits How many decimal places fraction has, 1 to 9.
 */
append_with_fraction :: fn(text : ptr[mut text_buffer.TextBuffer], whole : u64, fraction : u64, digits : usize) {
    text_buffer.append_unsigned(text, whole)
    if fraction == 0 {
        return void
    }
    shown := fraction
    places := digits
    loop {
        shown /= 10
        places -= 1
    }
    while shown % 10 == 0
    text_buffer.append(text, ".")
    text_buffer.append_unsigned(text, shown, 10, places)
}

/** A unit parse_duration knows, and its length in nanoseconds. */
DurationUnit :: struct {
    /** How it's written. */
    name : string,
    /** Its nanoseconds. */
    nanoseconds : u64,
}

/** The units parse_duration knows, longer names first so "ms" isn't read as "m". */
DURATION_UNITS :: DurationUnit.[
    DurationUnit.{name = "ns", nanoseconds = 1},
    DurationUnit.{name = "us", nanoseconds = 1_000},
    DurationUnit.{name = "\u{b5}s", nanoseconds = 1_000},
    DurationUnit.{name = "\u{3bc}s", nanoseconds = 1_000},
    DurationUnit.{name = "ms", nanoseconds = 1_000_000},
    DurationUnit.{name = "s", nanoseconds = 1_000_000_000},
    DurationUnit.{name = "m", nanoseconds = 60_000_000_000},
    DurationUnit.{name = "h", nanoseconds = 3_600_000_000_000}
]

/** The most nanoseconds parse_duration gives, either way: i64's largest. */
MOST_PARSED_NANOSECONDS : u64 : 9_223_372_036_854_775_807

/**
 * Read a duration written as Go writes one: an optional sign, then one or more numbers, each with an optional
 * fraction and a unit (h, m, s, ms, us, µs or μs, ns), as "1h30m", "-1.5s", "250ms" or "2h45m30.5s"; "0" alone is
 * none. append_duration's text reads back as the same duration.
 *
 * @param text The text, with nothing around it.
 * @return The duration; a fraction past the nanosecond is rounded down.
 * @error Malformed It isn't in that form: empty, a number without a unit, an unknown unit, or something else.
 * @error OutOfRange It's longer than i64's nanoseconds, about 292 years.
 */
parse_duration :: fn(text : string) -> Result[Duration, TextError] {
    bytes :: string_bytes(text)
    at : usize = 0
    negative := false
    if at < bytes.count && (bytes[at] == cast[u8]('-') || bytes[at] == cast[u8]('+')) {
        negative = bytes[at] == cast[u8]('-')
        at += 1
    }
    if at + 1 == bytes.count && bytes[at] == cast[u8]('0') {
        return .Ok(Duration.{0, 0})
    }
    if at >= bytes.count {
        return .Error(.Malformed)
    }
    total : u64 = 0
    loop {
        // The number: digits, then maybe a '.' and more
        whole : u64 = 0
        whole_digits : usize = 0
        too_big := false
        loop {
            digit :: cast[u64](bytes[at] - cast[u8]('0'))
            if whole > (MOST_PARSED_NANOSECONDS - digit) / 10 {
                too_big = true
            }
            else {
                whole = whole * 10 + digit
            }
            whole_digits += 1
            at += 1
        }
        while at < bytes.count && is_digit_byte(bytes[at])
        fraction : u64 = 0
        scale : f64 = 1.0
        fraction_digits : usize = 0
        if at < bytes.count && bytes[at] == cast[u8]('.') {
            at += 1
            loop {
                // Past 18 digits the rest can't change a nanosecond, so they're read but not kept
                if fraction_digits < 18 {
                    fraction = fraction * 10 + cast[u64](bytes[at] - cast[u8]('0'))
                    scale *= 10.0
                }
                fraction_digits += 1
                at += 1
            }
            while at < bytes.count && is_digit_byte(bytes[at])
        }
        if whole_digits == 0 && fraction_digits == 0 {
            return .Error(.Malformed)
        }
        // The unit
        unit : u64 = 0
        for each in DURATION_UNITS {
            if has_bytes_at(bytes, at, each.name) {
                unit = each.nanoseconds
                at += each.name.count
                break
            }
        }
        if unit == 0 {
            return .Error(.Malformed)
        }
        if too_big || whole > MOST_PARSED_NANOSECONDS / unit {
            return .Error(.OutOfRange)
        }
        part := whole * unit
        if fraction > 0 {
            part += cast[u64](cast[f64](fraction) * (cast[f64](unit) / scale))
        }
        if part > MOST_PARSED_NANOSECONDS - total {
            return .Error(.OutOfRange)
        }
        total += part
    }
    while at < bytes.count
    count :: cast[i64](total)
    return .Ok(from_nanoseconds(if negative { -count } else { count }))
}

/**
 * Tell whether a byte is an ASCII digit.
 *
 * @param byte The byte.
 * @return Whether it's '0' to '9'.
 */
is_digit_byte :: fn(byte : u8) -> bool {
    return byte >= cast[u8]('0') && byte <= cast[u8]('9')
}

/**
 * Tell whether bytes hold a string's bytes at an index.
 *
 * @param bytes The bytes looked in.
 * @param at Where the string would start; past the end gives false.
 * @param wanted The string.
 * @return Whether bytes[at..] starts with wanted's bytes.
 */
has_bytes_at :: fn(bytes : u8[], at : usize, wanted : string) -> bool {
    wanted_bytes :: string_bytes(wanted)
    if at > bytes.count || bytes.count - at < wanted_bytes.count {
        return false
    }
    for byte, index in wanted_bytes {
        place :: at + index
        if place >= bytes.count || bytes[place] != byte {
            return false
        }
    }
    return true
}
