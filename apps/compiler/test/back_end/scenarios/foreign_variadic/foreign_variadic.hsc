/*
 * #foreign functions marked #variadic_after, called with C's variadic arguments in registers and, past those, on the
 * stack: snprintf from the C library, or wsprintfA from user32 on Windows, whose formats have no floating-point
 * values. Run with hemera --test; on Linux, linking C.
 */

package foreign_variadic

import testing from "std:testing"

// The C library: libSystem on macOS
#if OS == .Mac {
    LIBC :: #library("System")
}
#else_if OS != .Windows {
    LIBC :: #library("c")
}

#if OS == .Windows {
    USER32 :: #library("user32")

    format_mixed #foreign(USER32) #link_name("wsprintfA") #variadic_after(2) : fn(
        buffer : ptr[mut u8],
        format : cstring,
        a : i32,
        b : u32,
        c : cstring,
        d : u32
    ) -> i32 : ---
    format_many #foreign(USER32) #link_name("wsprintfA") #variadic_after(2) : fn(
        buffer : ptr[mut u8],
        format : cstring,
        a : i32,
        b : i32,
        c : i32,
        d : i32,
        e : i32,
        f : i32,
        g : i32,
        h : i32,
        i : i32,
        j : i32
    ) -> i32 : ---

    MIXED_FORMAT :: "%d %u %s %x"

    /**
     * Write -5, 7, "hemera" and 0xbeef with format_mixed.
     *
     * @param buffer Where the text goes, with a 0 after it.
     * @return How many bytes the text is, without its 0.
     */
    write_mixed :: fn(buffer : ptr[mut u8]) -> i32 {
        return format_mixed(buffer, MIXED_FORMAT, -5, 7, "hemera", 0xbeef)
    }

    /**
     * Write 1 to 10 with format_many.
     *
     * @param buffer Where the text goes, with a 0 after it.
     * @return How many bytes the text is, without its 0.
     */
    write_many :: fn(buffer : ptr[mut u8]) -> i32 {
        return format_many(buffer, "%d %d %d %d %d %d %d %d %d %d", 1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
    }
}
#else {
    format_mixed #foreign(LIBC) #link_name("snprintf") #variadic_after(3) : fn(
        buffer : ptr[mut u8],
        size : usize,
        format : cstring,
        a : i32,
        b : u32,
        c : cstring,
        d : u32
    ) -> i32 : ---
    format_many #foreign(LIBC) #link_name("snprintf") #variadic_after(3) : fn(
        buffer : ptr[mut u8],
        size : usize,
        format : cstring,
        a : i32,
        b : i32,
        c : i32,
        d : i32,
        e : i32,
        f : i32,
        g : i32,
        h : i32,
        i : i32,
        j : i32
    ) -> i32 : ---
    format_floats #foreign(LIBC) #link_name("snprintf") #variadic_after(3) : fn(
        buffer : ptr[mut u8],
        size : usize,
        format : cstring,
        a : f64,
        b : i64,
        c : f64,
        d : cstring
    ) -> i32 : ---
    format_many_floats #foreign(LIBC) #link_name("snprintf") #variadic_after(3) : fn(
        buffer : ptr[mut u8],
        size : usize,
        format : cstring,
        a : f64,
        b : f64,
        c : f64,
        d : f64,
        e : f64,
        f : f64,
        g : f64,
        h : f64,
        i : f64,
        j : f64,
        k : i32
    ) -> i32 : ---
    // Every parameter a fixed one: no variadic arguments, but still called as a variadic function
    format_nothing #foreign(LIBC) #link_name("snprintf") #variadic_after(3) : fn(
        buffer : ptr[mut u8],
        size : usize,
        format : cstring
    ) -> i32 : ---

    MIXED_FORMAT :: "%d %u %s %x"

    /**
     * Write -5, 7, "hemera" and 0xbeef with format_mixed.
     *
     * @param buffer Where the text goes, with a 0 after it: 128 bytes.
     * @return How many bytes the text is, without its 0.
     */
    write_mixed :: fn(buffer : ptr[mut u8]) -> i32 {
        return format_mixed(buffer, 128, MIXED_FORMAT, -5, 7, "hemera", 0xbeef)
    }

    /**
     * Write 1 to 10 with format_many.
     *
     * @param buffer Where the text goes, with a 0 after it: 128 bytes.
     * @return How many bytes the text is, without its 0.
     */
    write_many :: fn(buffer : ptr[mut u8]) -> i32 {
        return format_many(buffer, 128, "%d %d %d %d %d %d %d %d %d %d", 1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
    }

    passes_floating_point_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        buffer : u8[128]
        written :: format_floats(&buffer[0], 128, "%.2f %lld %.1f %s", 1.25, -9000000000, -0.5, "end")
        testing.expect_eq(
            t,
            text_of(&buffer, written),
            "1.25 -9000000000 -0.5 end",
            "f64s reach C where its variadic arguments are read, around an i64 and a cstring"
        )
        return .Ok
    }

    passes_more_floating_point_values_than_registers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        buffer : u8[128]
        written :: format_many_floats(
            &buffer[0],
            128,
            "%g %g %g %g %g %g %g %g %g %g %d",
            0.5,
            1.5,
            2.5,
            3.5,
            4.5,
            5.5,
            6.5,
            7.5,
            8.5,
            9.5,
            11
        )
        testing.expect_eq(
            t,
            text_of(&buffer, written),
            "0.5 1.5 2.5 3.5 4.5 5.5 6.5 7.5 8.5 9.5 11",
            "ten f64s, past the eight vector registers, and an i32 after them reach C in order"
        )
        return .Ok
    }

    passes_no_variadic_arguments #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
        buffer : u8[128]
        written :: format_nothing(&buffer[0], 128, "%%")
        testing.expect_eq(t, text_of(&buffer, written), "%", "a variadic function called with no variadic arguments")
        return .Ok
    }
}

/**
 * The text a call wrote, from its count.
 *
 * @param buffer What the call wrote into.
 * @param written What the call gave: the text's length, or a negative number if it failed.
 * @return The text, or "" if the call failed or claims more than the buffer holds.
 */
text_of :: fn(buffer : ptr[u8[128]], written : i32) -> string {
    if written < 0 || written >= 128 {
        return ""
    }
    return string_of(&buffer^[0], cast[usize](written))
}

passes_integers_and_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[128]
    written :: write_mixed(&buffer[0])
    testing.expect_eq(
        t,
        text_of(&buffer, written),
        "-5 7 hemera beef",
        "an i32, a u32, a cstring and a u32 reach C in order"
    )
    return .Ok
}

passes_more_arguments_than_registers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[128]
    written :: write_many(&buffer[0])
    testing.expect_eq(
        t,
        text_of(&buffer, written),
        "1 2 3 4 5 6 7 8 9 10",
        "ten i32s, past the registers, reach C in order"
    )
    return .Ok
}
