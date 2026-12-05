package generic_value_default_unfit

import compile_time_defaults_lib as lib from "../../compile_time_defaults_lib"

// The default binds count to 8, so the chunk is a u8[8], not a u8[4]
main :: fn() {
    small : u8[4] = lib.chunk()
}
