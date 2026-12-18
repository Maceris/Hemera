package bounds_foreign_writes

KERNEL32 :: #library("kernel32")

// Without #writes_nothing, a foreign function may write anything it can reach
GetTickCount #foreign(KERNEL32) : fn() -> u32 : ---

Holder :: struct {
    items : int[8],
    used : usize,
}

read :: fn(holder : ptr[mut Holder]) -> int {
    if holder.used >= holder.items.count {
        return 0
    }
    _ = GetTickCount()
    return holder.items[holder.used]
}
