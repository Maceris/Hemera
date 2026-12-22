package owned_errors

import compiler from "base:compiler"
import runtime from "base:runtime"

// Owners that aren't released or moved, or are used after they were (docs/memory.md, Owned Types)

File :: struct #owned(close) {
    handle : int,
}

open :: fn(handle: int) -> File {
    return File.{handle = handle}
}

close :: fn(file: File) {
    compiler.forget(file)
}

Holder :: struct #owned(release_holder) {
    file : File,
}

release_holder :: fn(holder: Holder) {
    compiler.forget(holder)
}

never_released :: fn() {
    a := open(1)
}

used_after_move :: fn() {
    a := open(1)
    close(a)
    close(a)
}

dropped :: fn() {
    open(1)
}

one_path :: fn(flag: bool) {
    a := open(1)
    if flag {
        close(a)
    }
}

in_a_loop :: fn() {
    a := open(1)
    for i in 0..<3 {
        close(a)
    }
}

replaced :: fn() {
    a := open(1)
    a = open(2)
    close(a)
}

release_moved :: fn() -> File {
    a #release :: open(1)
    return a
}

out_of_a_field :: fn(holder: ptr[Holder]) -> File {
    return holder.file
}

borrowed_element :: fn(files: ptr[File[..]]) {
    for file in files^ {
        close(file)
    }
}

dropped_array :: fn() {
    files : File[..]
    runtime.array_add(&files, open(1))
    runtime.array_free(&files)
}

// #fall_through goes on into the next case, so a is moved again there
moved_by_fall_through :: fn(n: int) {
    a := open(1)
    switch n {
        case 1:
            close(a)
        #fall_through
        case 2:
            close(a)
        case _:
            close(a)
    }
}

maybe_open :: fn(handle: int) -> Result[File, int] {
    return .Ok(open(handle))
}

// What ? unwraps is owned here, so a statement dropping it drops the file
dropped_unwrapped :: fn() -> Result[void, int] {
    maybe_open(1)?
    return .Ok
}

Opener :: alias fn(handle: int) -> Result[File, int]

// A match on a call through a function value takes what it gives, so a binding left unreleased is reported
ignored_through :: fn(opener: Opener) {
    match opener(1) {
        case Ok(file) => {}
        case Error(code) => {}
    }
}

// A variant's literal takes the owner it's given, so a has nothing left
moved_into_a_variant :: fn() -> Result[File, int] {
    a := open(1)
    made := Result[File, int].Ok(a)
    close(a)
    return made
}

Slot :: union #owned(release_slot) {
    Empty,
    Full(File),
}

release_slot :: fn(slot : Slot) {
    compiler.forget(slot)
}

// A union that's #owned is released like any other owner, whichever variant it holds
never_released_union :: fn() {
    slot := Slot.Empty
}

// What a match on a variable binds is still the variable's, so a variant can't take it
borrowed_into_a_variant :: fn(slot : ptr[Slot]) -> Slot {
    match slot^ {
        case Full(file) => return .Full(file)
        case Empty => return .Empty
    }
}

variants_in_a_loop :: fn(slots : ptr[mut Slot[..]]) {
    a := open(1)
    for i in 0..<3 {
        runtime.array_add(slots, Slot.Full(a))
    }
}

main :: fn() {
}
