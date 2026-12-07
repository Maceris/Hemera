package random

/*
 * Generators that are values: given a seed, each gives the same numbers every run, on every target,
 * for simulations, tests, games and shuffles that have to be repeatable. They're xoshiro256**
 * (Blackman and Vigna) by default, or PCG64 (O'Neill's 128-bit generator, the one NumPy uses), both
 * seeded through SplitMix64, and fast, but predictable from their output, so never for keys or
 * anything secret: those come from context.random, and a Generator is never installed as it.
 *
 *     generator := random.seeded(42)
 *     roll :: random.generator_between(&generator, 1, 6)
 *     random.shuffle(&generator, deck)
 */

/** Which algorithm a Generator draws with. */
Algorithm :: enum #backed_by(u8) {
    /** xoshiro256**: four words of state, never all zero, with a period of 2^256 - 1. */
    Xoshiro256StarStar,
    /**
     * PCG64 (pcg_setseq_128_xsl_rr_64): a 128-bit linear congruential state and an odd 128-bit increment, which picks
     * one of 2^127 streams, output through a xor-shift and a random rotation; a period of 2^128.
     */
    Pcg64,
}

/**
 * A generator's state. Make one with seeded or seeded_pcg64, or pcg64_of for a given state and stream; copy it to
 * fork its sequence.
 */
Generator :: struct {
    /** The algorithm it draws with; xoshiro256** unless made for PCG64. */
    algorithm : Algorithm = .Xoshiro256StarStar,
    /**
     * The state, which every draw advances: xoshiro256**'s four words, never all zero; or PCG64's state, low word
     * first, then its increment, low word first, which is always odd.
     */
    state : u64[4],
}

/** PCG64's multiplier, from the PCG reference implementation, in halves, as a literal is at most 64 bits. */
PCG64_MULTIPLIER : u128 : (cast[u128](0x2360ed051fc65da4) << 64) | 0x4385df649fccf645

/**
 * Make a generator from a seed: the same seed always gives the same numbers.
 *
 * @param seed Any number, 0 included; SplitMix64 spreads it over the state, so close seeds give unrelated sequences.
 * @return The generator, ready to draw from.
 */
seeded #no_context :: fn(seed : u64) -> Generator {
    mixer := seed
    generator : Generator
    for &word in generator.state {
        word^ = splitmix64(&mixer)
    }
    return generator
}

/**
 * Make a PCG64 generator from a seed: the same seed always gives the same numbers.
 *
 * @param seed Any number, 0 included; SplitMix64 spreads it over PCG64's state and stream, so close seeds give
 *     unrelated sequences.
 * @return The generator, ready to draw from.
 */
seeded_pcg64 #no_context :: fn(seed : u64) -> Generator {
    mixer := seed
    state :: cast[u128](splitmix64(&mixer)) | (cast[u128](splitmix64(&mixer)) << 64)
    stream :: cast[u128](splitmix64(&mixer)) | (cast[u128](splitmix64(&mixer)) << 64)
    return pcg64_of(state, stream)
}

/**
 * Make a PCG64 generator as the PCG reference implementation's pcg64_srandom_r does, for a sequence that has to
 * match another implementation's.
 *
 * @param state The initial state, any value.
 * @param stream Which of the 2^127 streams to draw from: any value, of which the top bit is ignored.
 * @return The generator, ready to draw from.
 */
pcg64_of #no_context :: fn(state : u128, stream : u128) -> Generator {
    increment :: (stream << 1) | 1
    current := pcg64_step(0, increment)
    current = pcg64_step(current + state, increment)
    return pcg64_generator(current, increment)
}

/** A PCG64 generator with the given state and increment. */
pcg64_generator #no_context :: fn(state : u128, increment : u128) -> Generator {
    return Generator.{
        algorithm = .Pcg64,
        state = u64.[cast[u64](state), cast[u64](state >> 64), cast[u64](increment), cast[u64](increment >> 64)],
    }
}

/** PCG64's state after state, advanced once along the stream of increment. */
pcg64_step #no_context :: fn(state : u128, increment : u128) -> u128 {
    return state * PCG64_MULTIPLIER + increment
}

/**
 * Advance a SplitMix64 generator and give its next number: a tiny generator of one word, good for seeding others.
 *
 * @param state The generator's state, any value, advanced by each call.
 * @return The next number, any u64.
 */
splitmix64 #no_context :: fn(state : ptr[mut u64]) -> u64 {
    state^ += 0x9e3779b97f4a7c15
    mixed := state^
    mixed = (mixed ~ (mixed >> 30)) * 0xbf58476d1ce4e5b9
    mixed = (mixed ~ (mixed >> 27)) * 0x94d049bb133111eb
    return mixed ~ (mixed >> 31)
}

/**
 * Draw the next 64-bit number from a generator.
 *
 * @param generator The generator, advanced.
 * @return Any u64, each as likely as the others over the generator's period: 2^256 - 1 for xoshiro256**, 2^128 for
 *     PCG64.
 */
generator_u64 #no_context :: fn(generator : ptr[mut Generator]) -> u64 {
    if generator.algorithm == .Pcg64 {
        return pcg64_u64(generator)
    }
    return xoshiro256_u64(generator)
}

/** The next number from a PCG64 generator: a step, then its xor-shift and rotation (XSL RR). */
pcg64_u64 #no_context :: fn(generator : ptr[mut Generator]) -> u64 {
    words :: generator.state
    increment :: cast[u128](words[2]) | (cast[u128](words[3]) << 64)
    state :: pcg64_step(cast[u128](words[0]) | (cast[u128](words[1]) << 64), increment)
    generator.state[0] = cast[u64](state)
    generator.state[1] = cast[u64](state >> 64)
    rotation :: cast[u64](state >> 122)
    folded :: cast[u64](state >> 64) ~ cast[u64](state)
    return (folded >> rotation) | (folded << ((0 - rotation) & 63))
}

/** The next number from a xoshiro256** generator. */
xoshiro256_u64 #no_context :: fn(generator : ptr[mut Generator]) -> u64 {
    s0 := generator.state[0]
    s1 := generator.state[1]
    s2 := generator.state[2]
    s3 := generator.state[3]
    result :: rotate_left(s1 * 5, 7) * 9
    shifted :: s1 << 17
    s2 ~= s0
    s3 ~= s1
    s1 ~= s2
    s0 ~= s3
    s2 ~= shifted
    generator.state = u64.[s0, s1, s2, rotate_left(s3, 45)]
    return result
}

/**
 * Draw a number from 0 up to a limit, not including it, each as likely as the others, from a generator.
 *
 * @param generator The generator, advanced once, or now and then more to keep the low numbers from being likelier.
 * @param limit One more than the largest number wanted. 0 gives 0, drawing nothing.
 * @return A number from 0 to limit - 1; 0 for a limit of 0.
 */
generator_below #no_context :: fn(generator : ptr[mut Generator], limit : u64) -> u64 {
    if limit == 0 {
        return 0
    }
    // The draws below 2^64 modulo limit are the uneven ones
    uneven :: (0 - limit) % limit
    loop {
        draw :: generator_u64(generator)
        if draw >= uneven {
            return draw % limit
        }
    }
}

/**
 * Draw a number from low to high, both included, each as likely as the others, from a generator.
 *
 * @param generator The generator, advanced.
 * @param low The smallest number wanted.
 * @param high The largest; the whole range of i64 is allowed.
 * @return A number from low to high; low, drawing nothing, if high isn't above it.
 */
generator_between #no_context :: fn(generator : ptr[mut Generator], low : i64, high : i64) -> i64 {
    if high <= low {
        return low
    }
    span :: cast[u64](high) - cast[u64](low)
    if span == 0xffff_ffff_ffff_ffff {
        return cast[i64](generator_u64(generator))
    }
    return cast[i64](cast[u64](low) + generator_below(generator, span + 1))
}

/**
 * Draw a float from 0 up to 1, not including 1, from a generator.
 *
 * @param generator The generator, advanced once.
 * @return One of the 2^53 multiples of 2^-53 from 0 to 1 - 2^-53, each as likely as the others.
 */
generator_f64 #no_context :: fn(generator : ptr[mut Generator]) -> f64 {
    return unit_f64(generator_u64(generator))
}

/**
 * Draw a float from 0 up to 1, not including 1, from context.random.
 *
 * @return One of the 2^53 multiples of 2^-53 from 0 to 1 - 2^-53, each as likely as the others.
 */
next_f64 :: fn() -> f64 {
    return unit_f64(next_u64())
}

/**
 * Put a view's values in a random order, each order as likely as the others (Fisher-Yates).
 *
 * @tparam T The values' type, bound by the arguments.
 * @param generator The generator, advanced once for each value but the first.
 * @param items The values, shuffled where they are.
 */
shuffle #no_context :: fn[T](generator : ptr[mut Generator], items : mut T[]) {
    if items.count < 2 {
        return void
    }
    i := items.count - 1
    loop {
        j :: cast[usize](generator_below(generator, cast[u64](i) + 1))
        if i < items.count && j < items.count {
            held := items[i]
            items[i] = items[j]
            items[j] = held
        }
        i -= 1
    }
    while i > 0
}

/**
 * Choose one of a view's values, each as likely as the others.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param generator The generator, advanced unless items is empty.
 * @param items The values to choose from.
 * @return A copy of the value chosen; null for an empty view, drawing nothing.
 */
choice #no_context :: fn[T](generator : ptr[mut Generator], items : T[]) -> T? {
    if items.count == 0 {
        return null
    }
    index :: cast[usize](generator_below(generator, cast[u64](items.count)))
    if index >= items.count {
        return null
    }
    return items[index]
}

/** x's bits rotated left by count, 1 to 63. */
rotate_left #no_context :: fn(x : u64, count : u64) -> u64 {
    return (x << count) | (x >> (64 - count))
}

/** A float from 0 up to 1 from the top 53 bits of a draw. */
unit_f64 #no_context :: fn(draw : u64) -> f64 {
    return cast[f64](draw >> 11) * (1.0 / 9007199254740992.0)
}
