package lua

/*
 * lctype.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * 'ctype' functions for Lua
 */

/** Whether all of lctype.c is ported. */
LCTYPE_PORTED :: true

/*
 ** WARNING: the functions defined here do not necessarily correspond
 ** to the similar functions in the standard C ctype.h. They are
 ** optimized for the specific needs of Lua.
 */

/** Whether the classes come from C's ctype.h (1) or the table below (0): always the table, as for ASCII upstream. */
LUA_USE_CTYPE :: 0

// lctype.h's constants
ALPHABIT  :: 0
DIGITBIT  :: 1
PRINTBIT  :: 2
SPACEBIT  :: 3
XDIGITBIT :: 4

/** The bit of class B in luai_ctype_'s entries. */
MASK :: fn(B : i32) -> i32 {
    return 1 << cast[u32](B)
}

/*
 ** add 1 to char to allow index -1 (EOZ)
 */
/**
 * Whether character c has any of the classes in p (testprop).
 *
 * @param c A byte, 0 to 255, or -1 (EOZ, the end of a stream), which has no class. Anything else ends the program.
 * @param p The classes' bits, MASK of ALPHABIT and the others.
 */
testprop :: fn(c : i32, p : i32) -> bool {
    if c < -1 || c > 255 {
        // Bounds: upstream indexes with any int; only -1 to 255 are characters
        abort_state("a character class asked of something that isn't a byte or EOZ")
    }
    return (cast[i32](luai_ctype_[cast[usize](c + 1)]) & p) != 0
}

/*
 ** 'lalpha' (Lua alphabetic) and 'lalnum' (Lua alphanumeric) both include '_'
 */

/** Whether c is a letter or '_' (lislalpha); c as testprop takes it. */
lislalpha :: fn(c : i32) -> bool {
    return testprop(c, MASK(ALPHABIT))
}

/** Whether c is a letter, a digit or '_' (lislalnum); c as testprop takes it. */
lislalnum :: fn(c : i32) -> bool {
    return testprop(c, MASK(ALPHABIT) | MASK(DIGITBIT))
}

/** Whether c is a decimal digit (lisdigit); c as testprop takes it. */
lisdigit :: fn(c : i32) -> bool {
    return testprop(c, MASK(DIGITBIT))
}

/** Whether c is a space: ' ', '\t', '\n', '\v', '\f' or '\r' (lisspace); c as testprop takes it. */
lisspace :: fn(c : i32) -> bool {
    return testprop(c, MASK(SPACEBIT))
}

/** Whether c is printable ASCII, ' ' to '~' (lisprint); c as testprop takes it. */
lisprint :: fn(c : i32) -> bool {
    return testprop(c, MASK(PRINTBIT))
}

/** Whether c is a hexadecimal digit, either case (lisxdigit); c as testprop takes it. */
lisxdigit :: fn(c : i32) -> bool {
    return testprop(c, MASK(XDIGITBIT))
}

/*
 ** In ASCII, this 'ltolower' is correct for alphabetic characters and
 ** for '.'. That is enough for Lua needs. ('check_exp' ensures that
 ** the character either is an upper-case letter or is unchanged by
 ** the transformation, which holds for lower-case letters and '.'.)
 */
/**
 * c in lower case (ltolower): c with bit 0x20 set.
 *
 * @param c An upper-case ASCII letter, or a character that bit leaves as it is (lower-case letters, '.'); anything
 *     else fails lua_assert.
 */
ltolower :: fn(c : i32) -> i32 {
    lua_assert((cast[i32]('A') <= c && c <= cast[i32]('Z')) || c == (c | (cast[i32]('A') ~ cast[i32]('a'))))
    return c | (cast[i32]('A') ~ cast[i32]('a'))
}

/** The class of every non-ASCII byte: none, as upstream without LUA_UCID (Unicode identifiers). */
NONA :: 0x00

/** Each byte's classes, as MASK bits, at the byte plus 1; entry 0 is EOZ's (-1). */
luai_ctype_ :: lu_byte.[
    0x00, /* EOZ */
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, /* 0. */
    0x00, 0x08, 0x08, 0x08, 0x08, 0x08, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, /* 1. */
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x0c, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, /* 2. */
    0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04,
    0x16, 0x16, 0x16, 0x16, 0x16, 0x16, 0x16, 0x16, /* 3. */
    0x16, 0x16, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04,
    0x04, 0x15, 0x15, 0x15, 0x15, 0x15, 0x15, 0x05, /* 4. */
    0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05,
    0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, /* 5. */
    0x05, 0x05, 0x05, 0x04, 0x04, 0x04, 0x04, 0x05,
    0x04, 0x15, 0x15, 0x15, 0x15, 0x15, 0x15, 0x05, /* 6. */
    0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05,
    0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, /* 7. */
    0x05, 0x05, 0x05, 0x04, 0x04, 0x04, 0x04, 0x00,
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA, /* 8. */
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA,
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA, /* 9. */
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA,
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA, /* a. */
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA,
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA, /* b. */
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA,
    0x00, 0x00, NONA, NONA, NONA, NONA, NONA, NONA, /* c. */
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA,
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA, /* d. */
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA,
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA, /* e. */
    NONA, NONA, NONA, NONA, NONA, NONA, NONA, NONA,
    NONA, NONA, NONA, NONA, NONA, 0x00, 0x00, 0x00, /* f. */
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
]
