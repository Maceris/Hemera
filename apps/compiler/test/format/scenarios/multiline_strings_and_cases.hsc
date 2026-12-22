// Multi-line strings end the line they're on, whatever follows; a case's long list of values is filled
package main

take :: fn(a : string, b : int) -> int {
    return b
}

main :: fn() -> int {
    return take(
        \\line one
        \\line two
        ,
        0
    )
}

more :: fn() {
    take(1, \\only
    )
    take(\\a
        \\b
    , \\c
    )
    x := \\alone
        \\two
    y := string.[\\p
    , \\q
    ]
    match z {
        case .AAAAAAAAAAAAAAAAAAAAAAAAAAAAA, .BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB, .CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC, .DDDDDDDDDDDDDDDDDD => return 1
    }
    switch z {
        case .AAAAAAAAAAAAAAAAAAAAAAAAAAAAA, .BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB, .CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC, .DDDDDDDDDDDDDDDDDD: return 1
        case .AAAAAAAAAAAAAAAAAAAAAAAAAAAAA, .BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB, .CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC: return 1
    }
}
U :: union   #owned( release_u ) { A(int), B }
f :: fn(a #release : U) { b #release := g()
}
