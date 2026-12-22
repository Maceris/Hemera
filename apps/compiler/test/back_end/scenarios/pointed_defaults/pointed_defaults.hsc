/*
 * Fields' defaults that point to something or hold another type's value (docs/types.md, Default Values): views of
 * arrays and anys, which are in constant memory, so they outlive the function that makes the struct, and optionals that
 * start with a value. Each is checked for new, a literal, a variable, a struct in another, an array of structs and a
 * constant. Run with hemera --test.
 */

package pointed_defaults

import runtime from "base:runtime"
import testing from "std:testing"

/** Arrays named by defaults. */
NAMED :: u8.[7, 8]
/** An untyped integer an optional defaults to. */
NINE :: 9
/** A typed one. */
TEN : i32 : 10
/** An untyped float. */
HALF :: 0.5

/** A size a default can be. */
Size :: enum {
    Small,
    Large,
}

/** A struct with a default of its own, held by others and in views. */
Part :: struct {
    /** Zero until it's given. */
    count : i32,
    /** Defaults to 5. */
    weight : i32 = 5,
    /** Defaults to 6, held in an optional. */
    spare : i32? = 6,
}

/** A struct holding one with defaults. */
Case :: struct {
    /** Zero until it's given. */
    id : i32,
    /** Part's defaults. */
    part : Part,
}

/** Fields that default to views. */
Shop :: struct {
    /** Zero until it's given. */
    first : i32,
    /** A view of a literal. */
    levels : u8[] = u8.[7, 8],
    /** A view of a named constant. */
    named : u8[] = NAMED,
    /** A view of strings. */
    names : string[] = string.["ab", "cd"],
    /** A view of views. */
    rows : i32[][] = i32[].[i32.[1, 2], i32.[3]],
    /** A view of structs, whose own parts' defaults are in it. */
    cases : Case[] = Case.[Case.{id = 1}, Case.{id = 2, part = Part.{weight = 9}}],
    /** A view in an optional. */
    extra : u8[]? = u8.[7, 8],
    /** A copy of a literal, and its type. */
    any_value : any = 1.0 / 4.0,
}

/** Fields that are optionals starting with a value. */
Choice :: struct {
    /** From an integer. */
    integer : i32? = 9,
    /** From a negated integer. */
    negative : i64? = -9,
    /** From a named integer. */
    named : u8? = NINE,
    /** From a named integer with a type. */
    typed : i32? = TEN,
    /** From a float. */
    float : f32? = 0.5,
    /** From a named float. */
    half : f64? = HALF,
    /** From a string. */
    text : string? = "text",
    /** From a boolean. */
    on : bool? = true,
    /** From an enum's member. */
    size : Size? = .Large,
    /** From a struct's literal, whose own default is kept. */
    part : Part? = Part.{count = 3},
    /** None, written out. */
    nothing : i32? = null,
}

/** Structs with defaults, in a struct and in an array in it. */
Outer :: struct {
    /** Shop's defaults. */
    shop : Shop,
    /** Each one's. */
    shops : Shop[2],
    /** Choice's defaults. */
    choice : Choice,
    /** Each one's. */
    choices : Choice[2],
}

/** Both, with every default, as constants. */
CONSTANT :: Outer.{}

/**
 * Write over the stack below the caller's frame, where a function that returned kept its temporaries.
 *
 * @return A sum of what was written, so it isn't left out.
 */
overwrite_stack #no_inline :: fn() -> int {
    bytes : u8[4096]
    total := 0
    for i in 0..<bytes.count {
        bytes[i] = 0xA5
    }
    for byte in bytes {
        total += cast[int](byte)
    }
    return total
}

/**
 * Whether every field of a Shop has its default.
 *
 * @param shop Any Shop.
 * @return Whether each view's elements and the any's value are the defaults'.
 */
stocked #no_inline :: fn(shop : ptr[Shop]) -> bool {
    if string_of_bytes(shop.levels) != "\u{7}\u{8}" || string_of_bytes(shop.named) != "\u{7}\u{8}" {
        return false
    }
    if string_of_bytes(shop.extra or_else u8.[]) != "\u{7}\u{8}" {
        return false
    }
    letters := 0
    for name in shop.names {
        if name != "ab" && name != "cd" {
            return false
        }
        letters += 1
    }
    digits : i32 = 0
    for row in shop.rows {
        for number in row {
            digits = digits * 10 + number
        }
    }
    weights : i32 = 0
    for held in shop.cases {
        weights = weights * 100 + held.id * 10 + held.part.weight
        if held.part.spare != 6 {
            return false
        }
    }
    if shop.any_value.type != f64 {
        return false
    }
    return letters == 2 && digits == 123 && weights == 1529
}

/**
 * Whether every field of a Choice has its default.
 *
 * @param choice Any Choice.
 * @return Whether each optional holds its default, and the last one nothing.
 */
chosen #no_inline :: fn(choice : ptr[Choice]) -> bool {
    part :: choice.part or_else Part.{weight = 0}
    return choice.integer == 9
        && choice.negative == -9
        && choice.named == 9
        && choice.typed == 10
        && choice.float == 0.5
        && choice.half == 0.5
        && choice.text == "text"
        && choice.on == true
        && choice.size == Size.Large
        && part.count == 3
        && part.weight == 5
        && part.spare == 6
        && (choice.nothing is_none)
}

/**
 * Whether everything in an Outer has its defaults.
 *
 * @param outer Any Outer.
 * @return Whether each Shop is stocked and each Choice chosen.
 */
complete :: fn(outer : ptr[Outer]) -> bool {
    return stocked(&outer.shop)
        && stocked(&outer.shops[0])
        && stocked(&outer.shops[1])
        && chosen(&outer.choice)
        && chosen(&outer.choices[0])
        && chosen(&outer.choices[1])
}

/**
 * Give back a Shop made in this function's frame.
 *
 * @return One with every default.
 */
make_shop #no_inline :: fn() -> Shop {
    return Shop.{}
}

views_outlive_what_makes_them #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    made :: runtime.new(Shop)
    defer runtime.free(made)
    many, many_error :: runtime.new_array(Shop, 3)
    testing.require(t, many_error == null, "three Shops can be allocated")?
    defer runtime.free_array(many)
    returned := make_shop()
    literal := Shop.{first = 1}
    variable : Shop
    testing.expect_eq(t, overwrite_stack(), 4096 * 0xA5, "the stack is written over")
    testing.expect(t, stocked(made), "new's")
    for i in 0..<many.count {
        testing.expect(t, stocked(&many[i]), "each of new_array's")
    }
    testing.expect(t, stocked(&returned), "one returned from the function that made it")
    testing.expect(t, stocked(&literal), "a literal's")
    testing.expect(t, stocked(&variable), "a variable's")
    return .Ok
}

optionals_start_with_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    made :: runtime.new(Choice)
    defer runtime.free(made)
    literal := Choice.{}
    variable : Choice
    given := Choice.{integer = null, float = 2}
    testing.expect(t, chosen(made), "new's")
    testing.expect(t, chosen(&literal), "a literal's")
    testing.expect(t, chosen(&variable), "a variable's")
    testing.expect(
        t,
        (given.integer is_none) && given.float == 2 && given.typed == 10,
        "what's given wins over a default"
    )
    return .Ok
}

nested_structs_and_arrays_have_them #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    made :: runtime.new(Outer)
    defer runtime.free(made)
    literal := Outer.{}
    variable : Outer
    several : Outer[2]
    overwrite_stack()
    testing.expect(t, complete(made), "new's")
    testing.expect(t, complete(&literal), "a literal's")
    testing.expect(t, complete(&variable), "a variable's")
    testing.expect(t, complete(&several[1]), "an array's")
    return .Ok
}

constants_have_them #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    copied := CONSTANT
    testing.expect(t, complete(&copied), "a constant's nested structs start with their defaults")
    return .Ok
}
