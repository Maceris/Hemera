package owned_unwrap_ok

import compiler from "base:compiler"

/*
 * Unwrapping a call's result with ? where only the error is owned (docs/memory.md, Owned Types): the error, when there
 * is one, is returned, and what's unwrapped owns nothing, so a statement may drop it. None of this is reported.
 */

Raised :: struct #owned(end_raise) {
    code : int,
}

end_raise :: fn(raised: Raised) {
    compiler.forget(raised)
}

check :: fn(fail: bool) -> Result[void, Raised] {
    if fail {
        return .Error(Raised.{code = 1})
    }
    return .Ok
}

count :: fn(fail: bool) -> Result[int, Raised] {
    check(fail)?
    return .Ok(2)
}

both :: fn(fail: bool) -> Result[void, Raised] {
    check(fail)?
    count(fail)?
    n := count(fail)?
    return .Ok
}

main :: fn() {
    match both(false) {
        case Ok => {}
        case Error(raised) => end_raise(raised)
    }
}
