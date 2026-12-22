package bounds_beside_error

/*
 * Two errors: broken's, and past's index. Everything else is in bounds unless broken writes what it may not, or what
 * it's given makes any function a Visit.
 */

Holder :: struct {
    items : int[8],
    used : usize,
    visit : Visit,
}

Visit :: fn(holder: ptr[mut Holder])

look :: fn(holder: ptr[mut Holder]) {
    _ = holder
}

make :: fn() -> Holder {
    return Holder.{visit = look}
}

/** Its error is all that's wrong with it. What it gives is under 8. */
broken :: fn(holder: ptr[mut Holder]) -> usize {
    wrong : usize = "text"
    return min(holder.used + wrong, 7)
}

// Through a value, whose type broken's parameter reaches
read_after_visit :: fn(holder: ptr[mut Holder]) -> int {
    if holder.used >= holder.items.count {
        return 0
    }
    holder.visit(holder)
    return holder.items[holder.used]
}

read_after_broken :: fn(holder: ptr[mut Holder]) -> int {
    if holder.used >= holder.items.count {
        return 0
    }
    _ = broken(holder)
    return holder.items[holder.used]
}

// By what broken gives, itself and through another
read_at_broken :: fn(holder: ptr[mut Holder]) -> int {
    return holder.items[broken(holder)]
}

through :: fn(holder: ptr[mut Holder]) -> usize {
    return broken(holder)
}

read_through :: fn(holder: ptr[mut Holder]) -> int {
    return holder.items[through(holder)]
}

// Wrong whatever broken is
past :: fn(holder: ptr[mut Holder]) -> int {
    return holder.items[holder.used]
}
