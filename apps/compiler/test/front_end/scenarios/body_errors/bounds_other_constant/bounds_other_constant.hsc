package bounds_other_constant

import bounds_constants from "../../bounds_constants"

// Another package's constant, cast, is still checked: 16 is past a u64[16]
PC : usize : cast[usize](bounds_constants.REGISTER_PC)

main :: fn(registers : u64[16]) -> u64 {
    return registers[PC]
}
