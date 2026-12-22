package bad_allow_directive

none #allow :: 1

not_a_pattern #allow("W2001") :: 2

PATTERN :: "hemera:W2001"
not_written_out #allow(PATTERN) :: 3
