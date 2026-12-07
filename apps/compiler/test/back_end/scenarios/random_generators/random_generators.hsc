/*
 * std/random's generators: xoshiro256** and SplitMix64 against their authors' published outputs, the
 * same seed giving the same numbers, the ranges each draw keeps to, and shuffle and choice.
 */
package random_generators

import random from "std:random"
import slices from "std:slices"
import testing from "std:testing"

matches_the_published_outputs #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    // xoshiro256**'s reference implementation from the state 1, 2, 3, 4
    generator := random.Generator.{state = u64.[1, 2, 3, 4]}
    testing.expect_eq(t, random.generator_u64(&generator), 11520, "the first")
    testing.expect_eq(t, random.generator_u64(&generator), 0, "the second")
    testing.expect_eq(t, random.generator_u64(&generator), 1509978240, "the third")
    testing.expect_eq(t, random.generator_u64(&generator), 1215971899390074240, "the fourth")
    // SplitMix64 from 0
    state : u64 = 0
    testing.expect_eq(t, random.splitmix64(&state), 0xe220a8397b1dcdaf, "SplitMix64's first from 0")
    testing.expect_eq(t, random.splitmix64(&state), 0x6e789e6aa1b965f4, "and its second")
    return .Ok
}

matches_pcg64s_published_outputs #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    // The PCG reference implementation's check-pcg64, seeded with pcg64_srandom_r(42, 54)
    generator := random.pcg64_of(42, 54)
    expected :: u64.[0x86b1da1d72062b68, 0x1304aa46c9853d39, 0xa3670e9e0dd50358, 0xf9090e529a7dae00, 0xc85b9fd837996f2c, 0x606121f8e3919196]
    for value in expected {
        testing.require_eq(t, random.generator_u64(&generator), value, "PCG64's next output")?
    }
    return .Ok
}

draws_from_pcg64 #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    a := random.seeded_pcg64(42)
    b := random.seeded_pcg64(42)
    c := random.seeded_pcg64(43)
    testing.expect(t, a.algorithm == .Pcg64, "seeded_pcg64 makes a PCG64 generator")
    testing.expect(t, (a.state[2] & 1) == 1, "whose increment is odd")
    differs := false
    for i in 0..<100 {
        from_a :: random.generator_u64(&a)
        testing.require_eq(t, from_a, random.generator_u64(&b), "the same seed gives the same numbers")?
        if from_a != random.generator_u64(&c) {
            differs = true
        }
    }
    testing.expect(t, differs, "another seed gives others")
    xoshiro := random.seeded(42)
    pcg := random.seeded_pcg64(42)
    testing.expect(t, random.generator_u64(&xoshiro) != random.generator_u64(&pcg), "the two algorithms differ")
    // The helpers draw through either
    counts : u32[6]
    for i in 0..<60000 {
        roll :: random.generator_below(&pcg, 6)
        if roll < 6 {
            counts[roll] += 1
        }
    }
    for count in counts {
        testing.expect_within(t, count, 9500, 10500, "each face about a sixth of the time")
    }
    unit :: random.generator_f64(&pcg)
    testing.expect(t, unit >= 0.0 && unit < 1.0, "a float from 0 up to 1")
    return .Ok
}

repeats_for_a_seed #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    a := random.seeded(42)
    b := random.seeded(42)
    c := random.seeded(43)
    differs := false
    for i in 0..<100 {
        from_a :: random.generator_u64(&a)
        testing.require_eq(t, from_a, random.generator_u64(&b), "the same seed gives the same numbers")?
        if from_a != random.generator_u64(&c) {
            differs = true
        }
    }
    testing.expect(t, differs, "another seed gives others")
    zero := random.seeded(0)
    testing.expect(t, zero.state != u64.[0, 0, 0, 0], "a seed of 0 still gives a state that isn't all zero")
    return .Ok
}

keeps_to_its_ranges #test :: fn(t: ptr[mut testing.T], source: ptr[mut testing.Source]) -> testing.Outcome {
    generator := random.seeded(testing.draw[u64](source))
    limit :: testing.draw_between(source, 1, 1000)
    low :: cast[i64](testing.draw_between(source, -50, 50))
    for i in 0..<50 {
        below :: random.generator_below(&generator, cast[u64](limit))
        testing.require(t, below < cast[u64](limit), "below stays under its limit")?
        between :: random.generator_between(&generator, low, low + 6)
        testing.require(t, between >= low && between <= low + 6, "between stays within its ends")?
        unit :: random.generator_f64(&generator)
        testing.require(t, unit >= 0.0 && unit < 1.0, "a float from 0 up to 1")?
    }
    testing.expect_eq(t, random.generator_below(&generator, 0), 0, "a limit of 0 gives 0")
    testing.expect_eq(t, random.generator_between(&generator, 9, 3), 9, "an empty range gives its low end")
    return .Ok
}

draws_evenly #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    generator := random.seeded(7)
    counts : u32[6]
    for i in 0..<60000 {
        roll :: random.generator_below(&generator, 6)
        if roll < 6 {
            counts[roll] += 1
        }
    }
    // Each face about 10000 times: far outside 9500 to 10500 would be a bias, not chance
    for count in counts {
        testing.expect_within(t, count, 9500, 10500, "each face about a sixth of the time")
    }
    return .Ok
}

shuffles_and_chooses #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    generator := random.seeded(1)
    deck : i32[52]
    for &card, index in deck {
        card^ = cast[i32](index)
    }
    random.shuffle(&generator, deck)
    moved := false
    for card, index in deck {
        if card != cast[i32](index) {
            moved = true
        }
    }
    testing.expect(t, moved, "a shuffle moves the cards")
    slices.sort(deck)
    for card, index in deck {
        testing.require_eq(t, card, cast[i32](index), "and keeps every card once")?
    }
    empty : mut i32[]
    random.shuffle(&generator, empty)
    testing.expect_none(t, random.choice(&generator, empty), "nothing to choose from an empty view")
    picked :: testing.require_some(t, random.choice(&generator, deck), "a choice from a full deck")?
    testing.expect(t, slices.contains(deck, picked), "is one of its cards")
    return .Ok
}
