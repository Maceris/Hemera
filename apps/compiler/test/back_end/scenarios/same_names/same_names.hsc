/*
 * Compile-time code that calls different functions of one name: a generic function given two types called the same, and
 * a function of two packages in folders called the same. Each run's calls its own.
 */

package same_names

import testing from "std:testing"
import shapes as first from "./first/shapes"
import shapes as second from "./second/shapes"

each_run_calls_its_own #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, first.GENERIC_COUNT, 1, "the first's type")
    testing.expect_eq(t, second.GENERIC_COUNT, 3, "the second's")
    testing.expect_eq(t, first.OWN_COUNT, 1, "the first's function")
    testing.expect_eq(t, second.OWN_COUNT, 3, "the second's")
    return .Ok
}
