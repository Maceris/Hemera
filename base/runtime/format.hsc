package runtime

/**
 * Options in a format string (docs/format_strings.md), as parse_format_spec reads them.
 *
 * % or %2 can be followed by {...}, like %{08x} or %2{>10}. The formatters in base and std, output_format and
 * text_buffer's append_format, read and apply them here, so a format string means the same in each:
 *
 *     %[n]{[[fill]align][+][#][0][width][.precision][kind]}
 *
 * align is < (left), > (right) or ^ (centered); + gives numbers a sign either way; # prefixes 0x, 0b
 * or 0o, and for a float keeps its point; 0 pads a number with zeros after its sign and prefix; precision is a
 * float's decimals (its significant digits for g), or how much of a string to keep; kind is d, x, X, b or o, for
 * integers, characters, enums, booleans and pointers, or e, E, g or G for floats (format_float).
 *
 * A FormatSpec as it's declared, all zeros, has a fill of 0; parse_format_spec gives a space when none is written.
 */
FormatSpec :: struct {
    /** The byte padding is made of, a space unless one is written before the alignment; one byte, so ASCII. */
    fill : u8,
    /** <, > or ^, or 0 for the value's own: numbers to the right, everything else to the left. */
    align : u8,
    /** Whether a number that isn't negative gets a + sign too, from +. */
    plus : bool,
    /** Whether hexadecimal, binary or octal has a 0x, 0b or 0o prefix, and a float keeps its point; from #. */
    prefix : bool,
    /** Whether a number is padded with zeros between its sign and prefix and its digits, from 0; ignored with align. */
    zeros : bool,
    /** The least bytes the value takes, padded to it when it's shorter; 0 for no padding. It's never cut to fit. */
    width : usize,
    /** Whether a precision was written, so a precision of 0 can be told from none. */
    has_precision : bool,
    /** A float's decimals (significant digits for g), or the most bytes of a string kept; only when has_precision. */
    precision : usize,
    /**
     * d, x, X, b or o: decimal, hexadecimal in lower or upper case, binary or octal; e, E, g or G for a float in
     * scientific or general notation (format_float); 0 for the value's own way.
     */
    kind : u8,
}

/** Where formatted bytes go: a buffer, and a function that adds one byte to it. */
FormatSink :: struct {
    /** The buffer, or whatever emit writes to, passed to emit; it has to outlive the formatting. */
    target : rawptr,
    /** Add one byte to target; it can't fail, so a sink that's full drops what doesn't fit, or grows. */
    emit : fn(target : rawptr, byte : u8),
}

/**
 * Check whether a character is one of a format spec's alignments.
 *
 * @param character A character from a format string, any code point.
 * @return Whether it's <, > or ^.
 */
is_format_alignment #no_context :: fn(character : char) -> bool {
    return character == '<' || character == '>' || character == '^'
}

/**
 * Check whether a character is one of a format spec's kinds.
 *
 * @param character A character from a format string, any code point.
 * @return Whether it's d, x, X, b or o, for integers, or e, E, g or G, for floats.
 */
is_format_kind #no_context :: fn(character : char) -> bool {
    return character == 'd'
        || character == 'x'
        || character == 'X'
        || character == 'b'
        || character == 'o'
        || character == 'e'
        || character == 'E'
        || character == 'g'
        || character == 'G'
}

/**
 * Read the options after a placeholder in a format string: {...}, or none.
 *
 * A width or precision too large for a usize isn't caught, and wraps.
 *
 * @param format The whole format string, only read; the options are looked for from start.
 * @param start Where in format the options would start, in bytes: just after the % and its argument number. It may
 *     be format.count, at the end.
 * @return The options. Without a { at start, the defaults, with a space for the fill; when they aren't well
 *     formed, what was read before the mistake.
 * @return Where the format goes on after the options, in bytes: start when there were none, after the closing
 *     brace when there's one, and format.count when a brace is never closed.
 * @return Whether they were well formed: true when there were none, and false when what's in the braces isn't the
 *     options' syntax or a . has no digits after it.
 */
parse_format_spec #no_context :: fn(format : string, start : usize) -> (FormatSpec, usize, bool) {
    spec : FormatSpec
    spec.fill = cast[u8](' ')
    if start >= format.count || format[start] != '{' {
        return spec, start, true
    }
    index := start + 1
    // A fill and an alignment, or an alignment alone
    if index + 1 < format.count && is_format_alignment(format[index + 1]) {
        spec.fill = cast[u8](format[index])
        spec.align = cast[u8](format[index + 1])
        index += 2
    }
    else if index < format.count && is_format_alignment(format[index]) {
        spec.align = cast[u8](format[index])
        index += 1
    }
    if index < format.count && format[index] == '+' {
        spec.plus = true
        index += 1
    }
    if index < format.count && format[index] == '#' {
        spec.prefix = true
        index += 1
    }
    if index < format.count && format[index] == '0' {
        spec.zeros = true
        index += 1
    }
    for step in 0..<format.count {
        if index >= format.count || !is_digit(format[index]) {
            break
        }
        spec.width = spec.width * 10 + cast[usize](format[index]) - cast[usize]('0')
        index += 1
    }
    valid := true
    if index < format.count && format[index] == '.' {
        index += 1
        spec.has_precision = true
        valid = index < format.count && is_digit(format[index])
        for step in 0..<format.count {
            if index >= format.count || !is_digit(format[index]) {
                break
            }
            spec.precision = spec.precision * 10 + cast[usize](format[index]) - cast[usize]('0')
            index += 1
        }
    }
    if index < format.count && is_format_kind(format[index]) {
        spec.kind = cast[u8](format[index])
        index += 1
    }
    if valid && index < format.count && format[index] == '}' {
        return spec, index + 1, true
    }
    // Not well formed: what follows is after the closing brace
    for step in 0..<format.count {
        if index >= format.count {
            break
        }
        index += 1
        if format[index - 1] == '}' {
            break
        }
    }
    return spec, index, false
}

/**
 * Add a string's bytes to a sink, as they are.
 *
 * @param sink Where they go.
 * @param text The bytes, which may be empty.
 */
format_emit_text :: fn(sink : FormatSink, text : string) {
    for character in text {
        sink.emit(sink.target, cast[u8](character))
    }
}

/**
 * Add one byte to a sink a number of times, for padding.
 *
 * @param sink Where they go.
 * @param byte Any byte, added count times; for padding, the spec's fill.
 * @param count How many times, which may be 0.
 */
format_emit_repeated :: fn(sink : FormatSink, byte : u8, count : usize) {
    for step in 0..<count {
        sink.emit(sink.target, byte)
    }
}

/**
 * Add a value's sign, prefix and body to a sink, padded to the spec's width.
 *
 * For a number with 0 and no alignment, zeros go between its prefix and body; otherwise the fill goes on the side its
 * alignment says, split for ^ with the extra byte after. Widths are counted in bytes, not characters.
 *
 * @param sink Where they go.
 * @param spec The options, whose fill, align, zeros and width are used.
 * @param sign The sign, like - or +, or empty.
 * @param prefix The prefix, like 0x, or empty.
 * @param body The value's digits or text.
 * @param numeric Whether it's a number, which pads with zeros when the spec says so, and is right-aligned by default
 *     rather than left.
 */
format_padded :: fn(
    sink : FormatSink,
    spec : FormatSpec,
    sign : string,
    prefix : string,
    body : string,
    numeric : bool
) {
    length :: sign.count + prefix.count + body.count
    padding :: if spec.width > length { spec.width - length } else { 0 }
    if numeric && spec.zeros && spec.align == 0 {
        format_emit_text(sink, sign)
        format_emit_text(sink, prefix)
        format_emit_repeated(sink, cast[u8]('0'), padding)
        format_emit_text(sink, body)
        return void
    }
    align :: if spec.align != 0 { spec.align } else if numeric { cast[u8]('>') } else { cast[u8]('<') }
    before :: if align == cast[u8]('>') { padding } else if align == cast[u8]('^') { padding / 2 } else { 0 }
    format_emit_repeated(sink, spec.fill, before)
    format_emit_text(sink, sign)
    format_emit_text(sink, prefix)
    format_emit_text(sink, body)
    format_emit_repeated(sink, spec.fill, padding - before)
}

/**
 * Add text to a sink, cut to the spec's precision when it has one, and padded.
 *
 * @param sink Where it goes.
 * @param spec The options. A precision keeps at most that many bytes, which can cut a UTF-8 character in two.
 * @param text The text, which may be empty.
 */
format_text :: fn(sink : FormatSink, spec : FormatSpec, text : string) {
    kept := text
    if spec.has_precision && spec.precision < text.count && text.count > 0 {
        kept = string_of(cast[ptr[u8]](text.data), spec.precision)
    }
    format_padded(sink, spec, "", "", kept, false)
}

/** The digits of every base up to 16, lower case then upper case, indexed by a digit's value, plus 16 for upper. */
FORMAT_DIGITS :: "0123456789abcdef0123456789ABCDEF"

/**
 * Add an integer to a sink, in the base the spec's kind says (decimal by default), with its sign, prefix and padding.
 *
 * @param sink Where it goes.
 * @param spec The options, whose kind, plus, prefix and padding are used.
 * @param negative Whether it's negative, given apart from magnitude so the most negative i128 can be written; a
 *     negative zero is written -0.
 * @param magnitude The integer's absolute value, any u128.
 */
format_integer :: fn(sink : FormatSink, spec : FormatSpec, negative : bool, magnitude : u128) {
    kind :: spec.kind
    base : u64 = if kind == cast[u8]('x') || kind == cast[u8]('X') {
        16
    }
    else if kind == cast[u8]('b') {
        2
    }
    else if kind == cast[u8]('o') {
        8
    }
    else {
        10
    }
    upper : usize = if kind == cast[u8]('X') { 16 } else { 0 }
    // Collected lowest first, from the end
    digits : u8[128]
    start : usize = digits.count
    wide := magnitude
    for step in 0..<digits.count {
        if start == 0 {
            break
        }
        start -= 1
        digit : u64 = 0
        if wide >> 64 == 0 {
            // Most fit a u64, which is far quicker to divide
            narrow :: cast[u64](wide)
            digit = narrow % base
            wide = narrow / base
        }
        else {
            fewer :: wide / base
            digit = cast[u64](wide - fewer * base)
            wide = fewer
        }
        digits[start] = cast[u8](FORMAT_DIGITS[cast[usize](digit) % 16 + upper])
        if wide == 0 {
            break
        }
    }
    sign :: if negative { "-" } else if spec.plus { "+" } else { "" }
    prefix :: if !spec.prefix || base == 10 { "" } else if base == 16 { "0x" } else if base == 2 { "0b" } else { "0o" }
    body :: if start < digits.count { string_of(&digits[start], digits.count - start) } else { "" }
    format_padded(sink, spec, sign, prefix, body, true)
}

/**
 * How many 32-bit limbs a FormatWide has room for: 1280 bits, enough for a double's scaled value, its gaps and the
 * power of ten they're measured against, as format_shortest_float needs them.
 */
FORMAT_WIDE_LIMBS :: 40
/**
 * An unsigned integer of up to 1280 bits, for converting a float to decimal exactly without floating point. Work on
 * one takes time in proportion to the limbs its value needs, two or three for an everyday float.
 */
FormatWide :: struct {
    /** The integer's 32-bit limbs, lowest first; those from count on aren't part of it, and may hold anything. */
    limbs : u32[FORMAT_WIDE_LIMBS],
    /** How many limbs the integer needs: the last of them isn't 0, and 0 has none. */
    count #at_most(limbs.count) : usize,
}

/**
 * Make a wide integer from a u64.
 *
 * @param value The integer, any u64.
 * @return The same integer as a FormatWide.
 */
format_wide_of :: fn(value : u64) -> FormatWide {
    result : FormatWide = ---
    result.limbs[0] = cast[u32](value & 0xffffffff)
    result.limbs[1] = cast[u32](value >> 32)
    result.count = if value >> 32 != 0 { 2 } else if value != 0 { 1 } else { 0 }
    return result
}

/**
 * Add a limb above a wide integer's highest, in place.
 *
 * @param number The integer. One of 1280 bits already fails an assertion, which no float's digits need.
 * @param limb The limb; not 0, so the integer's highest limb isn't.
 */
format_wide_push :: fn(number : ptr[mut FormatWide], limb : u32) {
    assert(number.count < number.limbs.count, "a float's digits fit in 1280 bits")
    number.limbs[number.count] = limb
    number.count += 1
}

/**
 * Multiply a wide integer by a small factor, in place.
 *
 * @param number The integer, replaced by the product.
 * @param factor The factor, at least 1 and below 2^32, so a limb times it plus a carry fits in a u64. A product too
 *     large for 1280 bits fails an assertion, which no float's digits need.
 */
format_wide_times :: fn(number : ptr[mut FormatWide], factor : u64) {
    carry : u64 = 0
    for index in 0..<number.count {
        product :: cast[u64](number.limbs[index]) * factor + carry
        number.limbs[index] = cast[u32](product & 0xffffffff)
        carry = product >> 32
    }
    if carry != 0 {
        format_wide_push(number, cast[u32](carry))
    }
}

/**
 * Multiply a wide integer by a power of ten, in place.
 *
 * @param number The integer, replaced by number × 10^power; one too large for 1280 bits fails an assertion.
 * @param power The power, any u64 whose product fits; it takes a multiplication for every nine.
 */
format_wide_times_ten :: fn(number : ptr[mut FormatWide], power : u64) {
    rest := power
    loop {
        format_wide_times(number, 1000000000)
        rest -= 9
    }
    while rest >= 9
    factor : u64 = 1
    for step in 0..<rest {
        factor *= 10
    }
    format_wide_times(number, factor)
}

/**
 * Shift a wide integer left, in place.
 *
 * @param number The integer, replaced by number × 2^bits; a result too large for 1280 bits fails an assertion.
 * @param bits How many bits, any u64 whose result fits.
 */
format_wide_shift :: fn(number : ptr[mut FormatWide], bits : u64) {
    if number.count == 0 {
        return void
    }
    format_wide_times(number, cast[u64](1) << (bits % 32))
    moved :: cast[usize](bits / 32)
    if moved == 0 {
        return void
    }
    count :: number.count
    total :: count + moved
    assert(moved < number.limbs.count && total <= number.limbs.count, "a float's digits fit in 1280 bits")
    for index in 0..<count #reverse {
        to :: index + moved
        if to < number.limbs.count {
            number.limbs[to] = number.limbs[index]
        }
    }
    for index in 0..<moved {
        number.limbs[index] = 0
    }
    number.count = total
}

/**
 * Subtract a wide integer times a small factor from another, in place.
 *
 * @param a The integer subtracted from, replaced by a - b × factor; it has to be at least b × factor, or the result
 *     wraps.
 * @param b What's taken from a, factor times; it isn't changed.
 * @param factor The factor, below 2^32.
 */
format_wide_subtract :: fn(a : ptr[mut FormatWide], b : ptr[FormatWide], factor : u64) {
    carry : u64 = 0
    borrow : u64 = 0
    for index in 0..<a.count {
        product := carry
        if index < b.count {
            product += cast[u64](b.limbs[index]) * factor
        }
        carry = product >> 32
        // Wraps when it borrows, which its high half then shows
        difference :: cast[u64](a.limbs[index]) - (product & 0xffffffff) - borrow
        a.limbs[index] = cast[u32](difference & 0xffffffff)
        borrow = (difference >> 32) & 1
    }
    loop {
        a.count -= 1
    }
    while a.count > 0 && a.limbs[a.count - 1] == 0
}

/**
 * Compare two wide integers.
 *
 * @param a The left side of the comparison.
 * @param b The right side, which a is compared against.
 * @return -1, 0 or 1 as a is less than, equal to or more than b.
 */
format_wide_compare :: fn(a : ptr[FormatWide], b : ptr[FormatWide]) -> int {
    if a.count != b.count {
        return if a.count < b.count { -1 } else { 1 }
    }
    for index in 0..<a.count #reverse {
        if index < b.count && a.limbs[index] != b.limbs[index] {
            return if a.limbs[index] < b.limbs[index] { -1 } else { 1 }
        }
    }
    return 0
}

/**
 * Compare the sum of two wide integers with a third.
 *
 * @param a One addend; which is which doesn't matter.
 * @param b The other.
 * @param c What their sum is compared against.
 * @return -1, 0 or 1 as a + b is less than, equal to or more than c.
 */
format_wide_compare_sum :: fn(a : ptr[FormatWide], b : ptr[FormatWide], c : ptr[FormatWide]) -> int {
    count :: max(max(a.count, b.count), c.count)
    carry : u64 = 0
    // Limbs that differ below equal higher ones decide, so the highest difference seen is the answer
    result : int = 0
    for index in 0..<count {
        sum := carry
        if index < a.count {
            sum += cast[u64](a.limbs[index])
        }
        if index < b.count {
            sum += cast[u64](b.limbs[index])
        }
        limb : u64 = if index < c.count { cast[u64](c.limbs[index]) } else { 0 }
        low :: sum & 0xffffffff
        if low != limb {
            result = if low < limb { -1 } else { 1 }
        }
        carry = sum >> 32
    }
    return if carry != 0 { 1 } else { result }
}

/**
 * How many bits to shift a divisor and what it divides by, so format_wide_digit can divide them: the divisor's highest
 * limb is then from 2^27 up to below 2^28, and ten times it still fits in as many limbs.
 *
 * @param divisor The divisor, not 0.
 * @return The bits, 0 to 31.
 */
format_wide_digit_shift :: fn(divisor : ptr[FormatWide]) -> u64 {
    length : u64 = 0
    if divisor.count > 0 {
        rest := divisor.limbs[divisor.count - 1]
        loop {
            rest >>= 1
            length += 1
        }
        while rest != 0
    }
    return (60 - length) % 32
}

/**
 * Divide a wide integer by another for one decimal digit, leaving the remainder in place.
 *
 * @param r What's divided, below ten times s; replaced by the remainder, below s.
 * @param s The divisor, shifted as format_wide_digit_shift says, and r with it; it isn't changed.
 * @return The quotient, 0 to 9.
 */
format_wide_digit :: fn(r : ptr[mut FormatWide], s : ptr[FormatWide]) -> u8 {
    if s.count == 0 || r.count < s.count {
        return 0
    }
    // From the highest limbs, the quotient or one less, as s's is at least 2^27 (Steele and White; Juckett's Dragon4)
    top :: s.count - 1
    digit := cast[u64](r.limbs[top]) / (cast[u64](s.limbs[top]) + 1)
    if digit != 0 {
        format_wide_subtract(r, s, digit)
    }
    if format_wide_compare(r, s) >= 0 {
        format_wide_subtract(r, s, 1)
        digit += 1
    }
    return cast[u8](digit)
}

/**
 * Estimate a float's decimal exponent from its binary one.
 *
 * @param mantissa The float's mantissa, not 0.
 * @param exponent The power of two it's multiplied by, from -1074 to 971 for an f64.
 * @return About k, where 10^(k - 1) <= mantissa × 2^exponent < 10^k: k, or up to two less or more.
 */
format_decimal_exponent :: fn(mantissa : u64, exponent : i64) -> i64 {
    length : i64 = 0
    rest := mantissa
    loop {
        rest >>= 1
        length += 1
    }
    while rest != 0
    // log10(2) is about 1233 / 4096
    return ((exponent + length - 1) * 1233) >> 12
}

/**
 * Add an IEEE 754 binary float to a sink as the shortest decimal that reads back as it, rounding to nearest with ties
 * to even.
 *
 * Its digits are found by Steele and White's free-format method, as Dragon4 (a decimal digit at a time from the exact
 * value and the gaps to its neighbours, in wide integers), so no floating-point code is needed. Written as C++'s
 * to_chars writes one: in fixed notation, like 0.001, 1.5 or 123456, unless scientific is shorter, like 1e-04 or
 * 1e+21, with two digits of exponent at least. NaN is written nan whatever its sign, infinity inf or -inf, and zero 0
 * or -0.
 *
 * @param sink Where it goes.
 * @param bits The float's bits, in the low exponent_bits + fraction_bits + 1 bits: fraction lowest, then exponent,
 *     then sign.
 * @param exponent_bits How many bits its exponent has: 11 for an f64, 8 for an f32.
 * @param fraction_bits How many bits its fraction has, without the implicit leading 1: 52 for an f64, 23 for an f32.
 *     Formats wider than an f64 need more than FormatWide and the 24 digits kept hold.
 * @see Steele and White, "How to Print Floating-Point Numbers Accurately" (PLDI 1990), FPP2.
 */
format_shortest_float :: fn(sink : FormatSink, bits : u64, exponent_bits : u64, fraction_bits : u64) {
    one : u64 = 1
    exponent_mask :: (one << exponent_bits) - 1
    biased :: (bits >> fraction_bits) & exponent_mask
    fraction :: bits & ((one << fraction_bits) - 1)
    negative :: (bits >> (exponent_bits + fraction_bits)) & 1 == 1
    if biased == exponent_mask && fraction != 0 {
        format_emit_text(sink, "nan")
        return void
    }
    if negative {
        sink.emit(sink.target, cast[u8]('-'))
    }
    if biased == exponent_mask {
        format_emit_text(sink, "inf")
        return void
    }
    if biased == 0 && fraction == 0 {
        sink.emit(sink.target, cast[u8]('0'))
        return void
    }
    // The value is mantissa × 2^exponent; subnormals have no implicit leading 1
    bias :: cast[i64](exponent_mask >> 1)
    mantissa := fraction
    exponent := 1 - bias - cast[i64](fraction_bits)
    if biased != 0 {
        mantissa |= one << fraction_bits
        exponent = cast[i64](biased) - bias - cast[i64](fraction_bits)
    }
    // Reading back rounds ties to even, so an even mantissa's neighbours' midpoints read back as it too
    even :: mantissa & 1 == 0
    // A power of two's gap below is half its gap above
    unequal :: fraction == 0 && biased > 1
    // value = r / s, and the gaps to its neighbours' midpoints m_plus / s and m_minus / s, all doubled so they're whole
    r := format_wide_of(mantissa)
    s := format_wide_of(1)
    m_plus := format_wide_of(1)
    m_minus := format_wide_of(1)
    doubled : u64 = if unequal { 2 } else { 1 }
    if exponent >= 0 {
        format_wide_shift(&r, cast[u64](exponent) + doubled)
        s = format_wide_of(if unequal { cast[u64](4) } else { cast[u64](2) })
        format_wide_shift(&m_minus, cast[u64](exponent))
        m_plus = m_minus
        if unequal {
            format_wide_shift(&m_plus, 1)
        }
    }
    else {
        format_wide_shift(&r, doubled)
        format_wide_shift(&s, cast[u64](0 - exponent) + doubled)
        if unequal {
            m_plus = format_wide_of(2)
        }
    }
    // The decimal exponent k, value < 10^k, estimated, then fixed up by a power of ten either way
    k := format_decimal_exponent(mantissa, exponent)
    if k >= 0 {
        format_wide_times_ten(&s, cast[u64](k))
    }
    else {
        format_wide_times_ten(&r, cast[u64](0 - k))
        format_wide_times_ten(&m_plus, cast[u64](0 - k))
        format_wide_times_ten(&m_minus, cast[u64](0 - k))
    }
    loop {
        high :: format_wide_compare_sum(&r, &m_plus, &s)
        if high > 0 || (even && high == 0) {
            format_wide_times(&s, 10)
            k += 1
            continue
        }
        break
    }
    // And down, while 10^(k - 1) is already past what reads back as the value
    loop {
        tenfold := r
        tenfold_plus := m_plus
        format_wide_times(&tenfold, 10)
        format_wide_times(&tenfold_plus, 10)
        below :: format_wide_compare_sum(&tenfold, &tenfold_plus, &s)
        if below < 0 || (!even && below == 0) {
            format_wide_times(&r, 10)
            format_wide_times(&m_plus, 10)
            format_wide_times(&m_minus, 10)
            k -= 1
            continue
        }
        break
    }
    shift :: format_wide_digit_shift(&s)
    format_wide_shift(&r, shift)
    format_wide_shift(&s, shift)
    format_wide_shift(&m_plus, shift)
    format_wide_shift(&m_minus, shift)
    // Digits, a decimal one at a time, until what's left is within a gap, then the last rounded
    digits : u8[24]
    count : usize = 0
    loop {
        format_wide_times(&r, 10)
        format_wide_times(&m_plus, 10)
        format_wide_times(&m_minus, 10)
        digit := format_wide_digit(&r, &s)
        low_compared :: format_wide_compare(&r, &m_minus)
        low :: low_compared < 0 || (even && low_compared == 0)
        high_compared :: format_wide_compare_sum(&r, &m_plus, &s)
        high :: high_compared > 0 || (even && high_compared == 0)
        if low || high {
            // Within both gaps, the nearer digit, and at a tie, the even one
            nearer :: format_wide_compare_sum(&r, &r, &s)
            if high && (!low || nearer > 0 || (nearer == 0 && digit % 2 == 1)) {
                digit += 1
            }
        }
        if count < digits.count {
            digits[count] = cast[u8]('0') + digit
            count += 1
        }
        if low || high {
            break
        }
    }
    format_digits_shortest(sink, view_of(&digits[0], count), k)
}

/**
 * Add a float's decimal digits to a sink in fixed notation, unless scientific is shorter, as C++'s to_chars does it.
 *
 * The digits d1 d2 ... dn are the value 0.d1d2...dn × 10^k: fixed notation places the point by k, padding with zeros
 * on either side; scientific is d1.d2...dne±XX, with two digits of exponent at least and three when it needs them.
 *
 * @param sink Where they go.
 * @param digits The digits, as the characters 0 to 9, at least one, the first not 0.
 * @param k The decimal exponent: the value is below 10^k and at least 10^(k - 1).
 */
format_digits_shortest :: fn(sink : FormatSink, digits : u8[], k : i64) {
    count :: cast[i64](digits.count)
    exponent :: k - 1
    magnitude :: if exponent < 0 { 0 - exponent } else { exponent }
    fixed_length :: if k <= 0 { 2 - k + count } else if k >= count { k } else { count + 1 }
    point : i64 = if count > 1 { 1 } else { 0 }
    exponent_digits : i64 = if magnitude >= 100 { 3 } else { 2 }
    scientific_length :: count + point + 2 + exponent_digits
    if fixed_length <= scientific_length {
        if k <= 0 {
            format_emit_text(sink, "0.")
            for zero in 0..<cast[u64](0 - k) {
                sink.emit(sink.target, cast[u8]('0'))
            }
            for digit in digits {
                sink.emit(sink.target, digit)
            }
        }
        else {
            for digit, index in digits {
                if cast[i64](index) == k {
                    sink.emit(sink.target, cast[u8]('.'))
                }
                sink.emit(sink.target, digit)
            }
            for zero in count..<k {
                sink.emit(sink.target, cast[u8]('0'))
            }
        }
        return void
    }
    for digit, index in digits {
        sink.emit(sink.target, digit)
        if index == 0 && digits.count > 1 {
            sink.emit(sink.target, cast[u8]('.'))
        }
    }
    format_emit_text(sink, if exponent < 0 { "e-" } else { "e+" })
    if magnitude >= 100 {
        sink.emit(sink.target, cast[u8]('0') + cast[u8](magnitude / 100))
    }
    sink.emit(sink.target, cast[u8]('0') + cast[u8](magnitude / 10 % 10))
    sink.emit(sink.target, cast[u8]('0') + cast[u8](magnitude % 10))
}

/**
 * The most decimal digits format_float works out for one float: enough for every digit an f64's exact value can have
 * that isn't a zero, at most 16 before the point when there are any after it, and 1074 after it. Digits past those
 * are zeros, which are written without being worked out.
 */
FORMAT_FLOAT_DIGITS :: 1100

/** A float's exact decimal digits, rounded, as format_float_digits works them out. */
FormatFloatDigits :: struct {
    /** The digits worked out, as numbers 0 to 9 rather than characters, the most significant first. */
    digits : u8[FORMAT_FLOAT_DIGITS],
    /** How many of digits were worked out; every digit after them is 0. */
    stored : usize,
    /** The decimal exponent: the digits d1 d2 ... are the value 0.d1d2... × 10^k, and 1 for zero. */
    k : i64,
}

/**
 * One of a float's digits.
 *
 * @param digits The digits, from format_float_digits.
 * @param index Which digit, from 0 for the most significant; any i64.
 * @return The digit, 0 to 9: 0 before the first and past those worked out.
 */
format_float_digit :: fn(digits : ptr[FormatFloatDigits], index : i64) -> u8 {
    if index < 0 || cast[usize](index) >= digits.stored || cast[usize](index) >= digits.digits.count {
        return 0
    }
    return digits.digits[cast[usize](index)]
}

/**
 * Work out a float's decimal digits from its exact value, rounded to nearest with ties to even, as C's printf rounds
 * them: a given number of digits after the point, or a given number of significant digits.
 *
 * The value is mantissa × 2^exponent, held exactly as a fraction of two FormatWide integers, so no floating-point code
 * is needed and every digit is right however many are asked for.
 *
 * @param result Where the digits go; those worked out, stored and k are written, and the rest is left as it was.
 * @param mantissa The float's mantissa, its implicit leading 1 included: at most 53 bits. 0 is zero, whose digits are
 *     all 0, with k = 1.
 * @param exponent The power of two it's multiplied by, from -1074 to 971 for an f64.
 * @param fixed Whether wanted counts digits after the point, as %f does, rather than significant digits, as %e does.
 * @param wanted How many digits: after the point when fixed, and otherwise significant ones, at least 1.
 */
format_float_digits :: fn(
    result : ptr[mut FormatFloatDigits],
    mantissa : u64,
    exponent : i64,
    fixed : bool,
    wanted : usize
) {
    result.stored = 0
    result.k = 1
    if mantissa == 0 {
        return void
    }
    // value = r / s
    r := format_wide_of(mantissa)
    s := format_wide_of(1)
    if exponent >= 0 {
        format_wide_shift(&r, cast[u64](exponent))
    }
    else {
        format_wide_shift(&s, cast[u64](0 - exponent))
    }
    /*
     * The decimal exponent k: 10^(k - 1) <= value < 10^k, so r / s is from 0.1 up to 1 once one of them is scaled by
     * the estimate and then fixed up by a power of ten either way
     */
    k := format_decimal_exponent(mantissa, exponent)
    if k >= 0 {
        format_wide_times_ten(&s, cast[u64](k))
    }
    else {
        format_wide_times_ten(&r, cast[u64](0 - k))
    }
    loop {
        if format_wide_compare(&r, &s) < 0 {
            break
        }
        format_wide_times(&s, 10)
        k += 1
    }
    loop {
        tenfold := r
        format_wide_times(&tenfold, 10)
        if format_wide_compare(&tenfold, &s) >= 0 {
            break
        }
        r = tenfold
        k -= 1
    }
    result.k = k
    total :: if fixed { k + cast[i64](wanted) } else { cast[i64](wanted) }
    if total < 0 {
        // Below a tenth of the last place kept: it rounds to 0
        return void
    }
    count :: cast[usize](total)
    shift :: format_wide_digit_shift(&s)
    format_wide_shift(&r, shift)
    format_wide_shift(&s, shift)
    for index in 0..<count {
        // Exact already, or past what any float has (FORMAT_FLOAT_DIGITS): the rest are zeros
        if r.count == 0 || index >= result.digits.count {
            break
        }
        format_wide_times(&r, 10)
        result.digits[index] = format_wide_digit(&r, &s)
        result.stored = index + 1
    }
    if r.count == 0 || result.stored < count {
        return void
    }
    // What's left after the last digit, against half of it: up past half, and at half to the even digit
    compared :: format_wide_compare_sum(&r, &r, &s)
    last :: format_float_digit(result, cast[i64](count) - 1)
    if compared < 0 || (compared == 0 && last % 2 == 0) {
        return void
    }
    // Carried up past the 9s it turns to 0s
    index := count
    loop {
        if index == 0 || index > result.digits.count || result.digits[index - 1] != 9 {
            break
        }
        result.digits[index - 1] = 0
        index -= 1
    }
    if index > 0 && index <= result.digits.count {
        result.digits[index - 1] += 1
        return void
    }
    // Every digit a 9, or none kept: it rounds up to 10^k, one digit more before the point
    result.digits[0] = 1
    result.stored = 1
    result.k = k + 1
}

/**
 * Add a float's digits to a sink in fixed notation: every digit before the point, then places after it.
 *
 * @param sink Where they go.
 * @param digits The digits, worked out to places after the point.
 * @param places How many digits after the point.
 * @param point Whether to write the point even with no places after it, from #.
 */
format_float_fixed :: fn(sink : FormatSink, digits : ptr[FormatFloatDigits], places : usize, point : bool) {
    if digits.k <= 0 {
        sink.emit(sink.target, cast[u8]('0'))
    }
    else {
        for index in 0..<cast[u64](digits.k) {
            sink.emit(sink.target, cast[u8]('0') + format_float_digit(digits, cast[i64](index)))
        }
    }
    if places > 0 || point {
        sink.emit(sink.target, cast[u8]('.'))
        for place in 0..<places {
            sink.emit(sink.target, cast[u8]('0') + format_float_digit(digits, digits.k + cast[i64](place)))
        }
    }
}

/**
 * Add a float's digits to a sink in scientific notation, d.ddde+XX, with two digits of exponent at least.
 *
 * @param sink Where they go.
 * @param digits The digits, worked out to places + 1 significant ones.
 * @param places How many digits after the point.
 * @param point Whether to write the point even with no places after it, from #.
 * @param upper Whether the exponent's letter is E rather than e.
 * @param zero Whether the value is zero, whose exponent is 0.
 */
format_float_scientific :: fn(
    sink : FormatSink,
    digits : ptr[FormatFloatDigits],
    places : usize,
    point : bool,
    upper : bool,
    zero : bool
) {
    sink.emit(sink.target, cast[u8]('0') + format_float_digit(digits, 0))
    if places > 0 || point {
        sink.emit(sink.target, cast[u8]('.'))
        for place in 0..<places {
            sink.emit(sink.target, cast[u8]('0') + format_float_digit(digits, cast[i64](place) + 1))
        }
    }
    exponent :: if zero { cast[i64](0) } else { digits.k - 1 }
    magnitude :: cast[u64](if exponent < 0 { 0 - exponent } else { exponent })
    sink.emit(sink.target, if upper { cast[u8]('E') } else { cast[u8]('e') })
    sink.emit(sink.target, if exponent < 0 { cast[u8]('-') } else { cast[u8]('+') })
    if magnitude >= 100 {
        sink.emit(sink.target, cast[u8]('0') + cast[u8](magnitude / 100))
    }
    sink.emit(sink.target, cast[u8]('0') + cast[u8](magnitude / 10 % 10))
    sink.emit(sink.target, cast[u8]('0') + cast[u8](magnitude % 10))
}

/**
 * Add one to the count a sink's target points at, for measuring what's written before writing it.
 *
 * @param target A ptr[mut usize], the count.
 * @param byte The byte, only counted.
 */
format_count_byte :: fn(target : rawptr, byte : u8) {
    counted :: cast[ptr[mut usize]](target)
    counted^ += 1
}

/**
 * Add the digits of a float that's neither infinite nor NaN to a sink, without its sign, as the spec's kind and
 * precision say (format_float).
 *
 * @param sink Where they go.
 * @param spec The options, whose kind, precision and # are used.
 * @param bits The float's bits, its sign bit cleared.
 * @param exponent_bits How many bits its exponent has: 5, 8 or 11.
 * @param fraction_bits How many bits its fraction has: 10, 23 or 52.
 * @param mantissa Its mantissa, the implicit 1 included; 0 for zero.
 * @param exponent The power of two the mantissa is multiplied by.
 * @param digits Scratch for its digits.
 */
format_float_body :: fn(
    sink : FormatSink,
    spec : FormatSpec,
    bits : u64,
    exponent_bits : u64,
    fraction_bits : u64,
    mantissa : u64,
    exponent : i64,
    digits : ptr[mut FormatFloatDigits]
) {
    kind :: spec.kind
    scientific :: kind == cast[u8]('e') || kind == cast[u8]('E')
    general :: kind == cast[u8]('g') || kind == cast[u8]('G')
    upper :: kind == cast[u8]('E') || kind == cast[u8]('G')
    if !scientific && !general && !spec.has_precision {
        format_shortest_float(sink, bits, exponent_bits, fraction_bits)
        return void
    }
    precision :: if spec.has_precision { spec.precision } else { 6 }
    if !scientific && !general {
        format_float_digits(digits, mantissa, exponent, true, precision)
        format_float_fixed(sink, digits, precision, spec.prefix)
        return void
    }
    if scientific {
        format_float_digits(digits, mantissa, exponent, false, precision + 1)
        format_float_scientific(sink, digits, precision, spec.prefix, upper, mantissa == 0)
        return void
    }
    // %g: precision significant digits, fixed for exponents from -4 up to below the precision, else scientific
    significant :: if precision == 0 { cast[usize](1) } else { precision }
    format_float_digits(digits, mantissa, exponent, false, significant)
    x :: if mantissa == 0 { cast[i64](0) } else { digits.k - 1 }
    // Trailing zeros go, unless #: the last digit that isn't one
    last : i64 = -1
    for index in 0..<significant {
        if format_float_digit(digits, cast[i64](index)) != 0 {
            last = cast[i64](index)
        }
    }
    if x >= -4 && x < cast[i64](significant) {
        places :: cast[i64](significant) - 1 - x
        // Zero has no digits worked out and a k of 1, so it's 0, and 0.00000 with #
        kept :: if spec.prefix { places } else { max(min(last - digits.k + 1, places), 0) }
        format_float_fixed(sink, digits, cast[usize](kept), spec.prefix)
        return void
    }
    places :: cast[i64](significant) - 1
    kept :: if spec.prefix { places } else { max(min(last, places), 0) }
    format_float_scientific(sink, digits, cast[usize](kept), spec.prefix, upper, mantissa == 0)
}

/**
 * Add an IEEE 754 binary float to a sink with a format spec's options, as C's printf writes it for a precision or a
 * kind, rounding the exact value to nearest with ties to even.
 *
 * Without a precision or a kind, it's the shortest text that reads back as the value (format_shortest_float). With a
 * precision and no kind, that many digits after the point, as %f; e or E, scientific with that many after the point,
 * as %e; g or G, that many significant digits (0 is 1), fixed for an exponent from -4 up to below them and scientific
 * otherwise, without trailing zeros unless #, as %g. e and g without a precision take 6, as printf does. # keeps the
 * point when no digits follow it. NaN is nan and infinity inf (NAN and INF for E and G), padded with spaces even
 * with 0. Only integer arithmetic is used, so it works without floating-point hardware.
 *
 * @param sink Where it goes.
 * @param spec The options: its fill, alignment, width, 0, +, #, precision and kind are used.
 * @param bits The float's bits, in the low exponent_bits + fraction_bits + 1 bits: fraction lowest, then exponent,
 *     then sign.
 * @param exponent_bits How many bits its exponent has: 5, 8 or 11 for f16, f32 and f64.
 * @param fraction_bits How many bits its fraction has, without the implicit leading 1: 10, 23 or 52.
 */
format_float :: fn(sink : FormatSink, spec : FormatSpec, bits : u64, exponent_bits : u64, fraction_bits : u64) {
    one : u64 = 1
    exponent_mask :: (one << exponent_bits) - 1
    sign_bit :: one << (exponent_bits + fraction_bits)
    biased :: (bits >> fraction_bits) & exponent_mask
    fraction :: bits & ((one << fraction_bits) - 1)
    negative :: bits & sign_bit != 0
    upper :: spec.kind == cast[u8]('E') || spec.kind == cast[u8]('G')
    if biased == exponent_mask {
        // Infinite, or not a number, which has no sign
        not_number :: fraction != 0
        spaces := spec
        spaces.zeros = false
        sign :: if not_number { "" } else if negative { "-" } else if spec.plus { "+" } else { "" }
        body :: if not_number {
            if upper {
                "NAN"
            }
            else {
                "nan"
            }
        }
        else {
            if upper {
                "INF"
            }
            else {
                "inf"
            }
        }
        format_padded(sink, spaces, sign, "", body, true)
        return void
    }
    // The value is mantissa × 2^exponent; subnormals have no implicit leading 1
    bias :: cast[i64](exponent_mask >> 1)
    mantissa := fraction
    exponent := 1 - bias - cast[i64](fraction_bits)
    if biased != 0 {
        mantissa |= one << fraction_bits
        exponent = cast[i64](biased) - bias - cast[i64](fraction_bits)
    }
    magnitude_bits :: bits & (sign_bit - 1)
    digits : FormatFloatDigits = ---
    sign :: if negative { "-" } else if spec.plus { "+" } else { "" }
    if spec.width <= sign.count + 1 {
        // Nothing to pad: a float is at least a digit
        format_emit_text(sink, sign)
        format_float_body(sink, spec, magnitude_bits, exponent_bits, fraction_bits, mantissa, exponent, &digits)
        return void
    }
    // Measured first, then padded around
    length : usize = 0
    counter :: FormatSink.{target = cast[rawptr](&length), emit = format_count_byte}
    format_float_body(counter, spec, magnitude_bits, exponent_bits, fraction_bits, mantissa, exponent, &digits)
    total :: sign.count + length
    padding :: if spec.width > total { spec.width - total } else { 0 }
    if spec.zeros && spec.align == 0 {
        format_emit_text(sink, sign)
        format_emit_repeated(sink, cast[u8]('0'), padding)
        format_float_body(sink, spec, magnitude_bits, exponent_bits, fraction_bits, mantissa, exponent, &digits)
        return void
    }
    align :: if spec.align != 0 { spec.align } else { cast[u8]('>') }
    before :: if align == cast[u8]('>') { padding } else if align == cast[u8]('^') { padding / 2 } else { 0 }
    format_emit_repeated(sink, spec.fill, before)
    format_emit_text(sink, sign)
    format_float_body(sink, spec, magnitude_bits, exponent_bits, fraction_bits, mantissa, exponent, &digits)
    format_emit_repeated(sink, spec.fill, padding - before)
}
