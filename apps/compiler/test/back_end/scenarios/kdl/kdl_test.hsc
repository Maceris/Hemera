package kdl_test

import kdl from "std:encoding/kdl"
import strings from "std:strings"
import testing from "std:testing"

/** One of the KDL project's test cases. */
UpstreamCase :: struct {
    /** Its files' name, without .kdl. */
    name : string,
    input : string,
    /** What the input is in canonical form; empty when it isn't KDL 2.0, as no canonical form is. */
    expected : string,
}

/**
 * Parse text and write it in canonical form.
 *
 * @param text The text.
 * @param into Where it's written, appended.
 * @return Null when it was parsed and written; why it isn't KDL when it isn't. Writing fails only without memory, which
 *     is reported as OutOfMemory.
 */
canonical :: fn(text : string, into : ptr[mut strings.Builder]) -> kdl.ParseError? {
    match kdl.parse(text) {
        case Ok(parsed) => {
            document := parsed
            defer kdl.free_document(&document)
            if !kdl.write_document(into, &document) {
                return kdl.ParseError.{kind = .OutOfMemory}
            }
            return null
        }
        case Error(error) => return error
    }
}

/**
 * Tell whether an upstream case does what it should.
 *
 * @param item The case.
 * @return Whether it gives the expected canonical form, or fails when there's none.
 */
case_holds :: fn(item : UpstreamCase) -> bool {
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    failed :: canonical(item.input, &builder) is_some
    if item.expected.count == 0 {
        return failed
    }
    return !failed && strings.equal(strings.builder_string(&builder), item.expected)
}

/** Count the upstream cases that don't do what they should. */
count_failing :: fn() -> usize {
    failing : usize = 0
    for item in UPSTREAM_CASES {
        if !case_holds(item) {
            failing += 1
        }
    }
    return failing
}

/** How many upstream cases fail at compile time. */
FAILING_AT_COMPILE_TIME : usize : #run count_failing()

passes_upstream #test(UPSTREAM_CASES) :: fn(t : ptr[mut testing.T], item : UpstreamCase) -> testing.Outcome {
    builder := strings.make_builder()
    defer strings.free_builder(&builder)
    error :: canonical(item.input, &builder)
    if item.expected.count == 0 {
        testing.expect_some(t, error, "it isn't KDL 2.0")
        return .Ok
    }
    testing.require_none(t, error, "it's KDL 2.0")?
    testing.expect_eq(t, strings.builder_string(&builder), item.expected, "in canonical form")
    return .Ok
}

passes_upstream_at_compile_time #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, FAILING_AT_COMPILE_TIME, 0, "every case, run by the compiler")
    testing.expect_eq(t, UPSTREAM_CASES.count, 338, "all of them")
    return .Ok
}
