package generic

import compiler from "base:compiler"

/** How many fields a struct has. */
field_count :: fn[T]() -> usize {
    info :: type_info_of(T)
    if info.variant != .STRUCT {
        return 0
    }
    return cast[ptr[compiler.TypeInfoStruct]](info).members.count
}
