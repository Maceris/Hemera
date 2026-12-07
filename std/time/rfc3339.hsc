package time

import text_buffer from "std:text_buffer"

/**
 * Tell whether a year is a leap year on the proleptic Gregorian calendar.
 *
 * @param year The year, astronomically numbered, so 0 (1 BC) is one.
 * @return Whether February has 29 days in it: every fourth year, but not centuries that 400 doesn't divide.
 */
is_leap_year :: fn(year : i64) -> bool {
    return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

/**
 * Count a month's days.
 *
 * @param year The year, for February.
 * @param month The month, 1 to 12.
 * @return 28 to 31; 0 for a month outside 1 to 12.
 */
days_in_month :: fn(year : i64, month : int) -> int {
    if month == 2 {
        return if is_leap_year(year) { 29 } else { 28 }
    }
    if month == 4 || month == 6 || month == 9 || month == 11 {
        return 30
    }
    if month >= 1 && month <= 12 {
        return 31
    }
    return 0
}

/** The most minutes an RFC 3339 offset has either way, 23:59. */
MOST_OFFSET_MINUTES :: 23 * 60 + 59

/**
 * Append an instant as RFC 3339 text: "2026-12-03T09:30:00Z", or in another offset's local time
 * "2026-12-03T15:00:00.25+05:30".
 *
 * @param text Where it's appended; what doesn't fit is cut off, as TextBuffer does.
 * @param t The instant.
 * @param offset_minutes The offset from UTC the text is written in, in minutes, -23:59 to +23:59; 0, the default,
 *     writes UTC with a 'Z'.
 * @param fraction_digits How many digits of the second's fraction: 0 to 9 write that many, cut short rather than
 *     rounded, and none with 0; -1, the default, writes as many as it takes, with no trailing zeros, and none for a
 *     whole second.
 * @return Whether it was appended: false, with nothing appended, for an offset or digits out of range, or a year in
 *     that offset outside 0 to 9999, which RFC 3339 can't write.
 */
append_rfc3339 :: fn(
    text : ptr[mut text_buffer.TextBuffer],
    t : Instant,
    offset_minutes := 0,
    fraction_digits := -1
) -> bool {
    if offset_minutes < -MOST_OFFSET_MINUTES || offset_minutes > MOST_OFFSET_MINUTES {
        return false
    }
    if fraction_digits < -1 || fraction_digits > 9 {
        return false
    }
    moment :: utc(add(t, from_minutes(cast[i64](offset_minutes))))
    if moment.year < 0 || moment.year > 9999 {
        return false
    }
    text_buffer.append_unsigned(text, cast[u64](moment.year), 10, 4)
    text_buffer.append(text, "-")
    text_buffer.append_unsigned(text, cast[u64](moment.month), 10, 2)
    text_buffer.append(text, "-")
    text_buffer.append_unsigned(text, cast[u64](moment.day), 10, 2)
    text_buffer.append(text, "T")
    text_buffer.append_unsigned(text, cast[u64](moment.hour), 10, 2)
    text_buffer.append(text, ":")
    text_buffer.append_unsigned(text, cast[u64](moment.minute), 10, 2)
    text_buffer.append(text, ":")
    text_buffer.append_unsigned(text, cast[u64](moment.second), 10, 2)
    nanos :: cast[u64](moment.nanosecond)
    if fraction_digits == -1 {
        if nanos > 0 {
            shown := nanos
            places : usize = 9
            loop {
                shown /= 10
                places -= 1
            }
            while shown % 10 == 0
            text_buffer.append(text, ".")
            text_buffer.append_unsigned(text, shown, 10, places)
        }
    }
    else if fraction_digits > 0 {
        shown := nanos
        for drop in 0..<(9 - fraction_digits) {
            shown /= 10
        }
        text_buffer.append(text, ".")
        text_buffer.append_unsigned(text, shown, 10, cast[usize](fraction_digits))
    }
    if offset_minutes == 0 {
        text_buffer.append(text, "Z")
    }
    else {
        text_buffer.append(text, if offset_minutes < 0 { "-" } else { "+" })
        size :: if offset_minutes < 0 { -offset_minutes } else { offset_minutes }
        text_buffer.append_unsigned(text, cast[u64](size / 60), 10, 2)
        text_buffer.append(text, ":")
        text_buffer.append_unsigned(text, cast[u64](size % 60), 10, 2)
    }
    return true
}

/** An instant read from RFC 3339 text, and the offset it was written in. */
Rfc3339Time :: struct {
    /** The instant, in UTC. */
    instant : Instant,
    /** The text's offset from UTC in minutes, -23:59 to +23:59; 0 for 'Z' and for "+00:00" and "-00:00" alike. */
    offset_minutes : int,
}

/**
 * Read RFC 3339 text, as "2026-12-03T09:30:00Z" or "2026-12-03t15:00:00.25+05:30": a date, 'T' (or 't' or a space,
 * as RFC 3339 allows), a time to the second with an optional fraction, and 'Z' (or 'z') or an offset.
 *
 * @param text The text, with nothing around it.
 * @return The instant and the offset it was written in. A fraction past the nanosecond is cut short.
 * @error Malformed It isn't in that form: a digit missing, a separator wrong, or text left over.
 * @error OutOfRange A field is out of its range: a month outside 1 to 12, a day past the month's end, an hour past 23,
 *     a minute past 59, an offset past 23:59, or a second past 59, since a leap second has no instant.
 */
parse_rfc3339 :: fn(text : string) -> Result[Rfc3339Time, TextError] {
    bytes :: string_bytes(text)
    // The fixed part: YYYY-MM-DDTHH:MM:SS, 19 bytes
    if bytes.count < 20 {
        return .Error(.Malformed)
    }
    year :: digits_at(bytes, 0, 4) or_return .Error(.Malformed)
    month :: digits_at(bytes, 5, 2) or_return .Error(.Malformed)
    day :: digits_at(bytes, 8, 2) or_return .Error(.Malformed)
    hour :: digits_at(bytes, 11, 2) or_return .Error(.Malformed)
    minute :: digits_at(bytes, 14, 2) or_return .Error(.Malformed)
    second :: digits_at(bytes, 17, 2) or_return .Error(.Malformed)
    separator :: bytes[10]
    if bytes[4] != cast[u8]('-')
        || bytes[7] != cast[u8]('-')
        || bytes[13] != cast[u8](':')
        || bytes[16] != cast[u8](':') {
        return .Error(.Malformed)
    }
    if separator != cast[u8]('T') && separator != cast[u8]('t') && separator != cast[u8](' ') {
        return .Error(.Malformed)
    }
    at : usize = 19
    nanos : i64 = 0
    if bytes[at] == cast[u8]('.') {
        at += 1
        digits : usize = 0
        loop {
            if digits < 9 {
                nanos = nanos * 10 + cast[i64](bytes[at] - cast[u8]('0'))
            }
            digits += 1
            at += 1
        }
        while at < bytes.count && is_digit_byte(bytes[at])
        if digits == 0 {
            return .Error(.Malformed)
        }
        for pad in digits..<9 {
            nanos *= 10
        }
    }
    offset := 0
    if at >= bytes.count {
        return .Error(.Malformed)
    }
    zone :: bytes[at]
    if zone == cast[u8]('Z') || zone == cast[u8]('z') {
        at += 1
    }
    else if zone == cast[u8]('+') || zone == cast[u8]('-') {
        offset_hours :: digits_at(bytes, at + 1, 2) or_return .Error(.Malformed)
        offset_minutes :: digits_at(bytes, at + 4, 2) or_return .Error(.Malformed)
        colon :: at + 3
        if colon >= bytes.count || bytes[colon] != cast[u8](':') {
            return .Error(.Malformed)
        }
        if offset_hours > 23 || offset_minutes > 59 {
            return .Error(.OutOfRange)
        }
        offset = offset_hours * 60 + offset_minutes
        if zone == cast[u8]('-') {
            offset = -offset
        }
        at += 6
    }
    else {
        return .Error(.Malformed)
    }
    if at != bytes.count {
        return .Error(.Malformed)
    }
    if month < 1 || month > 12 || day < 1 || day > days_in_month(cast[i64](year), month) {
        return .Error(.OutOfRange)
    }
    if hour > 23 || minute > 59 || second > 59 {
        return .Error(.OutOfRange)
    }
    local :: from_utc(
        DateTime.{
            year = cast[i64](year),
            month = month,
            day = day,
            hour = hour,
            minute = minute,
            second = second,
            nanosecond = cast[int](nanos),
        }
    )
    return .Ok(Rfc3339Time.{instant = add(local, from_minutes(cast[i64](-offset))), offset_minutes = offset})
}

/**
 * Read a fixed number of decimal digits.
 *
 * @param bytes The bytes read from.
 * @param at Where the digits start.
 * @param count How many there are, 1 to 9.
 * @return Their value; null when they run past the end or one isn't a digit.
 */
digits_at :: fn(bytes : u8[], at : usize, count : usize) -> int? {
    if at > bytes.count || bytes.count - at < count {
        return null
    }
    value := 0
    for index in 0..<count {
        place :: at + index
        if place >= bytes.count || !is_digit_byte(bytes[place]) {
            return null
        }
        value = value * 10 + cast[int](bytes[place] - cast[u8]('0'))
    }
    return value
}
