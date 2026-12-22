package allow_directive

// Each name is Latin and Cyrillic in one (hemera:W2001)
total_итог #allow("hemera:W2001") :: 1

both #allow("fonts:*", "hemera:*") :: fn() -> int {
    inner_итог :: 2
    return 3
}

inside #allow("*") :: fn() -> int {
    first_итог :: 4
    return 5
}

// Another warning's code doesn't, nor does a declaration before it
wrong_code #allow("hemera:W4001") :: 6

// The one that's reported
shown_итог :: 7
