package shapes

import generic from "../../generic"

View :: struct {
    a : i32,
    b : i32,
    c : i32,
}

/** Another function of the same name than the other folder's. */
own_count :: fn() -> usize {
    return 3
}

GENERIC_COUNT :: #run generic.field_count[View]()
OWN_COUNT :: #run own_count()
