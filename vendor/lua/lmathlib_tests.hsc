package lua

import testing from "std:testing"

/*
 * lmathlib.c's math library, through Lua snippets as ltablib_tests runs them, each expected string the reference
 * build's for the same chunk. The float functions' cases are those where C's results are exact or correctly rounded,
 * and the edge cases (signs, infinities, NaN as "x ~= x", integer and float results) every libm agrees on.
 *
 * Known divergences from C's libms (the reference build's UCRT, and glibc), left out here; each is std:math's, not
 * lmathlib's, and none changes which results are NaN, infinite or a signed zero:
 * - the last bit, for some arguments, of:
 *   - pow, and so the VM's '^' (lvm's luai_numpow): about 1 in 60 results is 1 ulp off glibc's correctly rounded
 *     one (0.1^0.7 == 0.199526231496888 is true in C, false here);
 *   - atan2, and so math.atan with one argument as well as two (about 1 in 12 vs glibc; atan(5.3, -2));
 *   - exp, log and log2 (exp(1), log(3));
 *   - sin, cos and tan, about 1 in 40 each, at other arguments than UCRT's own misses (tan(2.5));
 *   - cosh and sinh, in the test build only (LUA_COMPAT_MATHLIB): cosh(1), cosh(10), sinh(2).
 *   math.lua compares such results with a tolerance.
 * - a NaN's sign ("nan" or "-nan" when printed):
 *   - a NaN argument isn't passed through by asin, acos, log, log2 and log10: math.log(0/0) is "nan" here, "-nan" in
 *     glibc (0/0 is a negative NaN on x86);
 *   - a domain error in log, log2 or pow (log(-1), (-8)^(1/3)) gives +NaN here, -NaN in glibc;
 *   - UCRT makes fmod(x, 0), sqrt(-1)... "-nan(ind)", others "nan"; std:math's follow its own rules (luaconf's
 *     l_fmod says so for fmod).
 * - frexp(inf): UCRT gives exponent -1; std:math 0, as glibc (C leaves it unspecified).
 */

runs_the_math_library_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := tabmath_state()
    defer lua_close(L)
    // constants
    expect_lua(
        t,
        L,
        "return math.pi, math.huge, -math.huge, math.maxinteger, math.mininteger, math.type(math.pi), math.type(math.maxinteger)",
        "true,3.1415926535897931,inf,-inf,9223372036854775807,-9223372036854775808,float,integer"
    )
    // abs: integers (mininteger wraps to itself), floats (-0.0 gives 0.0), strings, errors
    expect_lua(
        t,
        L,
        "return math.abs(-3), math.abs(3), math.abs(math.mininteger), math.abs(-2.5), math.abs(-0.0), math.abs(-1/0), math.abs(\"-2\")",
        "true,3,3,-9223372036854775808,2.5,0.0,inf,2.0"
    )
    expect_lua(t, L, "return math.abs()", "false,strlib:1: bad argument #1 to 'abs' (number expected, got no value)")
    expect_lua(t, L, "return math.abs({})", "false,strlib:1: bad argument #1 to 'abs' (number expected, got table)")
    // floor and ceil: integers kept, floats to integers when they fit, floats beyond, strings
    expect_lua(
        t,
        L,
        "return math.floor(3), math.floor(3.7), math.floor(-3.7), math.floor(-0.0), math.floor(2^62), math.floor(2^63), math.floor(-2^63), math.floor(1/0)",
        "true,3,3,-4,0,4611686018427387904,9.2233720368547758e+18,-9223372036854775808,inf"
    )
    expect_lua(
        t,
        L,
        "return math.ceil(3), math.ceil(3.2), math.ceil(-3.7), math.ceil(-0.5), math.ceil(2^63), math.ceil(-2^63 - 2048), math.ceil(-1/0)",
        "true,3,4,-3,0,9.2233720368547758e+18,-9.2233720368547779e+18,-inf"
    )
    expect_lua(
        t,
        L,
        "return math.floor(\"3.7\"), math.ceil(\"-3.7\"), math.type(math.floor(0/0)), math.floor(0/0) ~= math.floor(0/0)",
        "true,3,-3,float,true"
    )
    expect_lua(
        t,
        L,
        "return math.floor(\"x\")",
        "false,strlib:1: bad argument #1 to 'floor' (number expected, got string)"
    )
    // fmod: integer results (a's sign), the -1 and 0 cases, floats as C's fmod, infinities
    expect_lua(
        t,
        L,
        "return math.fmod(7, 3), math.fmod(-7, 3), math.fmod(7, -3), math.fmod(-7, -3), math.fmod(math.mininteger, -1), math.fmod(math.mininteger, math.mininteger), math.fmod(3, math.mininteger)",
        "true,1,-1,1,-1,0,0,3"
    )
    expect_lua(t, L, "return math.fmod(7, 0)", "false,strlib:1: bad argument #2 to 'fmod' (zero)")
    expect_lua(
        t,
        L,
        "return math.fmod(7.5, 2), math.fmod(-7.5, 2), math.fmod(7, 2.5), math.fmod(5.3, 0.1), math.fmod(-6, 1/0), math.fmod(0.0, 1), math.fmod(-0.0, 1), math.fmod(1e308, 3)",
        "true,1.5,-1.5,2.0,0.099999999999999534,-6.0,0.0,-0.0,2.0"
    )
    expect_lua(
        t,
        L,
        "return math.fmod(1, 0.0) ~= math.fmod(1, 0.0), math.fmod(1/0, 2) ~= math.fmod(1/0, 2), math.fmod(1, 0/0) ~= math.fmod(1, 0/0)",
        "true,true,true,true"
    )
    expect_lua(t, L, "return math.fmod(1)", "false,strlib:1: bad argument #2 to 'fmod' (number expected, got no value)")
    // both bad: argument 1 is checked first (Upstream: C's order is unspecified; the clang-built reference blames #2)
    expect_lua(
        t,
        L,
        "return math.fmod(\"a\", \"b\")",
        "false,strlib:1: bad argument #1 to 'fmod' (number expected, got string)"
    )
    // modf: integer part (an integer when it fits) and fraction
    expect_lua(
        t,
        L,
        "return math.modf(3), math.modf(3.7), math.modf(-3.7), math.modf(1/0), math.modf(-1/0), math.modf(2^63), math.modf(-0.0)",
        "true,3,3,-3,inf,-inf,9.2233720368547758e+18,0,0.0"
    )
    expect_lua(t, L, "local a, b = math.modf(0/0) return a ~= a, b ~= b", "true,true,true")
    // tointeger and type
    expect_lua(
        t,
        L,
        "return math.tointeger(3), math.tointeger(3.0), math.tointeger(3.5), math.tointeger(\"8\"), math.tointeger(\"8.0\"), math.tointeger(\"x\"), math.tointeger({}), math.tointeger(2^63), math.tointeger(-2^63)",
        "true,3,3,nil,8,8,nil,nil,nil,-9223372036854775808"
    )
    expect_lua(t, L, "return math.tointeger()", "false,strlib:1: bad argument #1 to 'tointeger' (value expected)")
    expect_lua(
        t,
        L,
        "return math.type(1), math.type(1.0), math.type(\"1\"), math.type(nil), math.type({})",
        "true,integer,float,nil,nil,nil"
    )
    expect_lua(t, L, "return math.type()", "false,strlib:1: bad argument #1 to 'type' (value expected)")
    // ult
    expect_lua(
        t,
        L,
        "return math.ult(1, 2), math.ult(-1, 2), math.ult(2, -1), math.ult(math.maxinteger, math.mininteger), math.ult(3, 3), math.ult(1.0, 2)",
        "true,true,false,true,true,false,true"
    )
    expect_lua(
        t,
        L,
        "return math.ult(1.5, 2)",
        "false,strlib:1: bad argument #1 to 'ult' (number has no integer representation)"
    )
    expect_lua(
        t,
        L,
        "return math.ult(1, \"x\")",
        "false,strlib:1: bad argument #2 to 'ult' (number expected, got string)"
    )
    // min and max: first of equals, mixed subtypes, strings through '<', and their errors
    expect_lua(
        t,
        L,
        "return math.min(3, 1.0, 1, 2), math.max(3, 3.0, 1), math.min(-0.0, 0), math.max(1), math.min(\"b\", \"a\")",
        "true,1.0,3,-0.0,1,a"
    )
    expect_lua(t, L, "return math.min()", "false,strlib:1: bad argument #1 to 'min' (value expected)")
    expect_lua(t, L, "return math.max(1, \"b\")", "false,attempt to compare number with string")
    // exact float functions: sqrt and deg/rad
    expect_lua(
        t,
        L,
        "return math.sqrt(4), math.sqrt(2), math.sqrt(-0.0), math.sqrt(1/0), math.sqrt(-1) ~= math.sqrt(-1)",
        "true,2.0,1.4142135623730951,-0.0,inf,true"
    )
    expect_lua(
        t,
        L,
        "return math.deg(math.pi), math.rad(180), math.deg(1), math.rad(1), math.deg(0)",
        "true,180.0,3.1415926535897931,57.295779513082323,0.017453292519943295,0.0"
    )
    // the libm functions where results are exact or C's are correctly rounded
    expect_lua(
        t,
        L,
        "return math.sin(0), math.cos(0), math.tan(0), math.asin(1), math.acos(1), math.acos(0), math.atan(1), math.atan(0, -1), math.atan(-0.0, -1), math.atan(1, 0)",
        "true,0.0,1.0,0.0,1.5707963267948966,0.0,1.5707963267948966,0.78539816339744828,3.1415926535897931,-3.1415926535897931,1.5707963267948966"
    )
    expect_lua(
        t,
        L,
        "return math.exp(0), math.log(1), math.log(0), math.log(8, 2), math.log(1000, 10), math.log(1024, 2), math.log(27, 3) == math.log(27) / math.log(3)",
        "true,1.0,0.0,-inf,3.0,3.0,10.0,true"
    )
    expect_lua(
        t,
        L,
        "return math.asin(2) ~= math.asin(2), math.log(-1) ~= math.log(-1), math.sin(1/0) ~= math.sin(1/0)",
        "true,true,true,true"
    )
    // frexp and ldexp
    expect_lua(
        t,
        L,
        "return math.frexp(8), math.frexp(-0.75), math.frexp(0), math.frexp(-0.0), math.frexp(5e-324), math.frexp(1e308)",
        "true,0.5,-0.75,0.0,-0.0,0.5,0.55626846462680035,1024"
    )
    expect_lua(
        t,
        L,
        "return math.ldexp(1, 3), math.ldexp(0.5, 1024), math.ldexp(1, -1074), math.ldexp(1, -1075), math.ldexp(-3, 2), math.ldexp(1, 2^32 + 3)",
        "true,8.0,8.98846567431158e+307,4.94065645841247e-324,0.0,-12.0,8.0"
    )
    expect_lua(
        t,
        L,
        "return math.ldexp(1, 1.5)",
        "false,strlib:1: bad argument #2 to 'ldexp' (number has no integer representation)"
    )
    // random: reproducible after randomseed, its ranges and errors
    expect_lua(
        t,
        L,
        "math.randomseed(42, 7) local a, b, c = math.random(0), math.random(), math.random(10) return a, b, c, math.random(-5, 5), math.random(math.mininteger, math.maxinteger), math.random(1, 1), math.random(3.0)",
        "true,-3100642489518372304,0.97213906090725322,10,-1,-1237560839212265203,1,1"
    )
    expect_lua(
        t,
        L,
        "return math.randomseed(1), math.randomseed(-1, 2), math.randomseed(2^53)",
        "true,1,-1,9007199254740992,0"
    )
    expect_lua(
        t,
        L,
        "math.randomseed(1) return math.random(0), math.random(1000000), math.random(), math.random(), math.random(2^40)",
        "true,-3401804370673955427,83432,0.079330719590026022,0.498648493233687,343906413229"
    )
    expect_lua(
        t,
        L,
        "math.randomseed(0, 0) local s = 0 for i = 1, 1000 do local x = math.random(3, 7) if x < 3 or x > 7 then return \"out\", x end s = s + x end return s",
        "true,5039"
    )
    expect_lua(
        t,
        L,
        "math.randomseed(5) for i = 1, 1000 do local x = math.random() if x < 0 or x >= 1 then return \"out\", x end end return \"in [0, 1)\"",
        "true,in [0, 1)"
    )
    // random at the integer limits: the whole range (no rejection), intervals touching maxinteger or mininteger
    expect_lua(
        t,
        L,
        "math.randomseed(7) return math.random(math.mininteger, math.maxinteger), math.random(math.mininteger, math.maxinteger)",
        "true,5146306769106196287,-2064542071139762985"
    )
    expect_lua(
        t,
        L,
        "math.randomseed(7) return math.random(math.maxinteger - 1, math.maxinteger), math.random(math.maxinteger, math.maxinteger), math.random(math.mininteger, math.mininteger)",
        "true,9223372036854775807,9223372036854775807,-9223372036854775808"
    )
    expect_lua(
        t,
        L,
        "math.randomseed(7) return math.random(math.mininteger, math.mininteger + 2), math.random(-1, 0)",
        "true,-9223372036854775806,0"
    )
    expect_lua(
        t,
        L,
        "math.randomseed(7) return math.random(math.maxinteger), math.random(1 << 62)",
        "true,5146306769106196288,2547143947287624920"
    )
    expect_lua(
        t,
        L,
        "math.randomseed(7) return math.random(0, math.maxinteger), math.random(math.mininteger, -1), math.random(math.mininteger + 1, math.maxinteger)",
        "true,5146306769106196287,-2064542071139762985,4580507543003503003"
    )
    // intervals whose size needs project's spreading to reach the low 32 bits
    expect_lua(
        t,
        L,
        "math.randomseed(7) return math.random(math.mininteger, 0), math.random(0, 1 << 40), math.random(-1, math.maxinteger), math.random(math.mininteger, math.maxinteger - 1)",
        "true,-2064542071139762985,765051637945,308256026104371512,1839229384820434973"
    )
    expect_lua(
        t,
        L,
        "return math.randomseed(math.maxinteger, math.mininteger)",
        "true,9223372036854775807,-9223372036854775808"
    )
    expect_lua(
        t,
        L,
        "math.randomseed(math.maxinteger, math.mininteger) return math.random(0), math.random(math.mininteger, math.maxinteger), math.random()",
        "true,-2791550165717155446,-3405675707147436919,0.28371134512314644"
    )
    expect_lua(t, L, "return math.random(1, 2, 3)", "false,strlib:1: wrong number of arguments")
    expect_lua(t, L, "return math.random(3, 1)", "false,strlib:1: bad argument #1 to 'random' (interval is empty)")
    expect_lua(t, L, "return math.random(0, -1)", "false,strlib:1: bad argument #1 to 'random' (interval is empty)")
    expect_lua(t, L, "return math.random(-1)", "false,strlib:1: bad argument #1 to 'random' (interval is empty)")
    expect_lua(
        t,
        L,
        "return math.random(1.5)",
        "false,strlib:1: bad argument #1 to 'random' (number has no integer representation)"
    )
    expect_lua(
        t,
        L,
        "return math.randomseed(3.5)",
        "false,strlib:1: bad argument #1 to 'randomseed' (number has no integer representation)"
    )
    expect_lua(t, L, "local a, b = math.randomseed() return math.type(a), math.type(b)", "true,integer,integer")
    if !LUA_COMPAT_MATHLIB {
        // what LUA_COMPAT_MATHLIB alone adds is absent here
        expect_lua(
            t,
            L,
            "return math.atan2, math.cosh, math.sinh, math.tanh, math.pow, math.log10",
            "true,nil,nil,nil,nil,nil,nil"
        )
    }
    else {
        // the test build's (ltests.h turns it on): each a function
        expect_lua(t, L, "local m = math return #{m.atan2, m.cosh, m.sinh, m.tanh, m.pow, m.log10}", "true,6")
    }
    return .Ok
}

/*
 * The generator is seeded from the state's own seed (Upstream: luaL_makeseed; plan 4.1), so two states made with the
 * same seed draw the same numbers, and states with different seeds differ.
 */
seeds_the_generator_from_the_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    first := seeded_draw(1234)
    testing.expect_eq(t, first, seeded_draw(1234), "the same seed, the same numbers")
    testing.expect(t, first != seeded_draw(4321), "another seed, other numbers")
    // setseed(n1 = the state's seed, n2 = 0): the reference build's math.randomseed(1234, 0) then math.random(0)
    testing.expect_eq(t, first, 4799543710717074242, "as randomseed(seed, 0) would")
    return .Ok
}

/** math.random(0)'s first value in a new state made with seed, the libraries opened; 0 if anything raised. */
seeded_draw :: fn(seed : u32) -> lua_Integer {
    L := lua_newstate(context.allocator, seed) or_else abort_state("no memory for a state")
    defer lua_close(L)
    match open_tabmath_libraries(L) {
        case Ok => {}
        case Error(e) => {
            Thrown_release(e)
            return 0
        }
    }
    match luaL_dostring(L, "return math.random(0)") {
        case Ok(status) => {
            if status == LUA_OK {
                return lua_tointegerx(L, -1, null)
            }
        }
        case Error(e) => Thrown_release(e)
    }
    return 0
}
