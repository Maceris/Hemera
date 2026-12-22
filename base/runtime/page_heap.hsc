package runtime

import intrinsics from "base:intrinsics"

/*
 * The process's heap (PageHeap, process.hsc) on systems where the runtime makes its own from pages the
 * system maps: map_pages and unmap_pages are each system's, in linux.hsc, mac.hsc and slop_os.hsc.
 */
#if (OS == .Linux && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64 || TARGET_ARCH == .riscv64))
    || (OS == .Mac && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64))
    || (OS == .SlopOS && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64 || TARGET_ARCH == .riscv64)) {
    /**
     * Allocate, resize or free with the process's PageHeap (process.hsc), which any thread can use.
     *
     * Small blocks have no header, so freeing and resizing have to give the size and alignment the block was
     * allocated or last resized with (docs/memory.md, Allocators): any other size or alignment frees or resizes it as
     * a block of another class, which corrupts the heap. A resize stays in place when the new size is in the block's
     * class, or for pages of its own, when they still hold it and aren't more than twice what it needs.
     *
     * @param allocator_data Unused: there's one heap for the process.
     * @param size The bytes wanted; 0 allocates nothing, so with old_memory it only frees.
     * @param alignment The alignment wanted, a power of two, or 0 for 16; to free or resize, the one old_memory was
     *     allocated with. Above a page (PAGE_SIZE), or with size above PAGE_HEAP_LARGEST, the block gets pages of its
     *     own.
     * @param old_memory A block from this allocator to resize or free, or null for none.
     * @param old_size How many bytes old_memory was allocated or last resized to; as many as fit in size are kept.
     * @param location The caller's location; unused.
     * @return The block of size bytes, owned by the caller until it's given back here: a new one zeroed, unless
     *     old_size is UNZEROED, a resized one with old_memory's bytes that fit, then zeros (it may be old_memory
     *     itself). Empty when size is 0 or on an error.
     * @return InvalidArgument when alignment isn't a power of two or 0, OutOfMemory when the system has no pages to
     *     map, and old_memory is then left as it was; null on success.
     */
    pages_allocator_function : AllocatorFn : fn(
        allocator_data : rawptr,
        size : usize,
        alignment : usize,
        old_memory : rawptr,
        old_size : usize,
        location := #caller_location
    ) -> (mut u8[], AllocatorError?) {
        empty : mut u8[]
        if alignment & (alignment - 1) != 0 {
            return empty, AllocatorError.InvalidArgument
        }
        if size == 0 {
            if old_memory != null {
                heap_free(old_memory, old_size, alignment)
            }
            return empty, null
        }
        block : rawptr = null
        if old_memory == null {
            // Zeroed from the block's start on, or not at all
            block = heap_take(size, alignment, if old_size == UNZEROED { size } else { 0 })
        }
        else {
            block = heap_resize(old_memory, old_size, size, alignment)
        }
        if block == null {
            return empty, AllocatorError.OutOfMemory
        }
        return view_of(cast[ptr[mut u8]](block), size), null
    }

    /*
     * A block's 16-byte header, and a free block's link, as structs of their own rather than integers, so storing them
     * changes nothing read as another type (docs/types.md, What a Call Keeps).
     */

    /** In front of a block with pages of its own: its pages' size and where they start. */
    PagesBlockHeader :: struct {
        /** How many bytes of pages, as map_pages was asked for. */
        total : usize,
        /** The pages' first byte, as map_pages gave it. */
        pages : rawptr,
    }

    /** A free small block's first word: the next free block of its class, or null. */
    FreeBlock :: struct {
        next : rawptr,
    }

    /** The allocator over the process's PageHeap; it holds no state, so it's a constant. */
    PAGES_ALLOCATOR :: Allocator.{pages_allocator_function, null}

    /**
     * Find the smallest size class whose blocks hold size bytes at alignment, which is the same for a block when it's
     * allocated, resized and freed, so it needs no header to say it.
     *
     * The classes are 16 to 128 bytes in steps of 16, then four to each doubling (160, 192, 224, 256, 320, ...) to
     * PAGE_HEAP_LARGEST; above 16, alignment takes the first class at least size whose blocks are a multiple of it,
     * which, as chunks start on a page, puts all of them on it.
     *
     * @param size The bytes wanted; 0 is class 0.
     * @param alignment The alignment wanted, a power of two, or 0 for 16.
     * @return The class, below PAGE_HEAP_CLASSES; or PAGE_HEAP_CLASSES when the block needs pages of its own: size
     *     above PAGE_HEAP_LARGEST, alignment above PAGE_SIZE, or no class a multiple of alignment holding size.
     */
    heap_class #no_context :: fn(size : usize, alignment : usize) -> usize {
        if size > PAGE_HEAP_LARGEST || alignment > PAGE_SIZE {
            return PAGE_HEAP_CLASSES
        }
        class : usize = 0
        if size > 128 {
            last :: size - 1
            // The highest bit set in last, from 7 to 14, then the two bits below it
            top :: 63 - cast[usize](intrinsics.leading_zeros(cast[u64](last)))
            class = 8 + (top - 7) * 4 + ((last >> (top - 2)) & 3)
        }
        else if size > 16 {
            class = (size - 1) >> 4
        }
        if alignment > 16 {
            loop {
                if heap_class_size(class) & (alignment - 1) == 0 {
                    return class
                }
                class += 1
            }
            while class < PAGE_HEAP_CLASSES
            return PAGE_HEAP_CLASSES
        }
        return class
    }

    /**
     * Give the size of a class's blocks.
     *
     * @param class The class, below PAGE_HEAP_CLASSES.
     * @return Its blocks' size in bytes, a multiple of 16, from 16 to PAGE_HEAP_LARGEST.
     */
    heap_class_size #no_context :: fn(class : usize) -> usize {
        if class < 8 {
            return (class + 1) * 16
        }
        doubling :: (class - 8) >> 2
        step :: (class - 8) & 3
        return (cast[usize](128) << doubling) + (step + 1) * (cast[usize](32) << doubling)
    }

    /**
     * Give the size of a class's next chunk: twice its last one, or PAGE_HEAP_CHUNK for its first, up to
     * PAGE_HEAP_CHUNK_MOST, and at least room for PAGE_HEAP_CHUNK_BLOCKS blocks, in whole pages.
     *
     * @param block_size The class's blocks' bytes.
     * @param last The class's last chunk's bytes, or 0 before its first.
     * @return The chunk's bytes, a multiple of PAGE_SIZE.
     */
    page_heap_chunk #no_context :: fn(block_size : usize, last : usize) -> usize {
        chunk := cast[usize](PAGE_HEAP_CHUNK)
        if last != 0 {
            chunk = min(last * 2, cast[usize](PAGE_HEAP_CHUNK_MOST))
        }
        least :: block_size * PAGE_HEAP_CHUNK_BLOCKS
        if least > chunk {
            chunk = least
        }
        return align_up(chunk, PAGE_SIZE)
    }

    /**
     * Take a class's lock, spinning until it's free.
     *
     * It isn't reentrant, and doesn't park: it's only held for a few instructions, or while a chunk is mapped.
     *
     * @param each The class, whose lock it takes.
     */
    heap_lock #no_context :: fn(each : ptr[mut PageHeapClass]) {
        loop {
            if intrinsics.interlocked_exchange_u32(&each.lock, 1) == 0 {
                break
            }
            intrinsics.spin_hint()
        }
    }

    /**
     * Give back a class's lock, with release ordering, so the next holder sees the class as it was left.
     *
     * @param each The class, whose lock the caller holds.
     */
    heap_unlock #no_context :: fn(each : ptr[mut PageHeapClass]) {
        intrinsics.atomic_store_u32_release(&each.lock, 0)
    }

    /**
     * Give a byte of the heap's own memory as a pointer to bytes, for mem_zero and mem_copy to write: so what calls
     * through the allocator write is only bytes, not anything the caller holds (docs/types.md, What a Call Keeps).
     *
     * @param address The byte's address, in a block or chunk of the heap.
     * @return The same address, as a pointer to bytes.
     */
    heap_bytes #no_context :: fn(address : usize) -> ptr[mut u8] {
        return cast[ptr[mut u8]](cast[rawptr](address))
    }

    /**
     * Give the size of the pages a block of its own needs.
     *
     * @param size The block's bytes, above PAGE_HEAP_LARGEST or with an alignment above PAGE_SIZE.
     * @param alignment The block's alignment, a power of two, or 0 for 16.
     * @return The bytes of pages to map, a multiple of PAGE_SIZE: room for the block, its 16-byte header in front, and
     *     padding to its alignment.
     */
    heap_pages_total #no_context :: fn(size : usize, alignment : usize) -> usize {
        // The block starts at most max(alignment, 16) bytes into pages that are themselves 16-aligned
        return align_up(size + max(alignment, cast[usize](16)), PAGE_SIZE)
    }

    /**
     * Allocate a block from the process's heap, zeroing only what may not be zero already.
     *
     * A small block (heap_class) comes from its class's free list, or is carved from the class's newest chunk, mapping
     * a new one (page_heap_chunk) when it's used up; anything else gets pages of its own.
     *
     * @param size How many bytes the block has to hold, which may be 0.
     * @param alignment The alignment wanted, a power of two, or 0 for 16.
     * @param zero_from Where in the block zeros have to start, in bytes; from it to size, the block is zero.
     *     Bytes before it are left as they are, for a caller about to write them all.
     * @return The block's first byte, which heap_free takes back with the same size and alignment; or null when the
     *     system has no pages to map.
     */
    heap_take #no_context :: fn(size : usize, alignment : usize, zero_from : usize) -> rawptr {
        class :: heap_class(size, alignment)
        if class >= PAGE_HEAP_CLASSES {
            // Pages of its own, which map_pages zeroed, with what freeing them needs in front
            total :: heap_pages_total(size, alignment)
            pages :: map_pages(total)
            if pages == null {
                return null
            }
            start :: align_up(cast[usize](pages) + 16, max(alignment, cast[usize](16)))
            cast[ptr[mut PagesBlockHeader]](cast[rawptr](start - 16))^ = PagesBlockHeader.{total, pages}
            return cast[rawptr](start)
        }
        heap :: &intrinsics.process_state().heap
        each :: &heap.classes[class]
        heap_lock(each)
        block :: each.free
        if block != null {
            each.free = cast[ptr[FreeBlock]](block).next
            heap_unlock(each)
            // Given back after use: anything may be in it
            if size > zero_from {
                intrinsics.mem_zero(cast[mut rawptr](heap_bytes(cast[usize](block) + zero_from)), size - zero_from)
            }
            return block
        }
        block_size :: heap_class_size(class)
        if each.end - each.unused < block_size {
            // A new chunk, zero as map_pages gives it; what's left of the last one is never used
            chunk_size :: page_heap_chunk(block_size, each.chunk)
            chunk :: map_pages(chunk_size)
            if chunk == null {
                heap_unlock(each)
                return null
            }
            each.chunk = chunk_size
            each.unused = cast[usize](chunk)
            each.end = cast[usize](chunk) + chunk_size
        }
        // Never used: still zero
        carved :: each.unused
        each.unused = carved + block_size
        heap_unlock(each)
        return cast[rawptr](carved)
    }

    /**
     * Allocate zeroed bytes from the process's heap (heap_take).
     *
     * @param size How many bytes the block has to hold, which may be 0.
     * @param alignment The alignment wanted, a power of two, or 0 for 16; up to PAGE_SIZE, a block of up to
     *     PAGE_HEAP_LARGEST bytes shares a chunk, and above it, the block gets pages of its own.
     * @return The block's first byte, its size bytes zero, which heap_free takes back with the same size and
     *     alignment; or null when the system has no pages to map.
     */
    heap_allocate #no_context :: fn(size : usize, alignment : usize) -> rawptr {
        return heap_take(size, alignment, 0)
    }

    /**
     * Resize a block of the process's heap: in place when size is in the block's class, or for pages of its own, when
     * they hold it and aren't more than twice what it needs; otherwise into a new block, freeing the old.
     *
     * @param memory A block from heap_allocate or heap_resize, not null.
     * @param old_size The bytes memory was allocated or last resized to.
     * @param size The bytes wanted.
     * @param alignment The alignment memory was allocated with, a power of two, or 0 for 16.
     * @return The block, memory or a new one, with memory's first min(old_size, size) bytes then zeros to size, which
     *     heap_free takes back with size and alignment; or null when the system has no pages to map, and memory is
     *     then left as it was.
     */
    heap_resize #no_context :: fn(memory : rawptr, old_size : usize, size : usize, alignment : usize) -> rawptr {
        class :: heap_class(old_size, alignment)
        in_place := false
        if class < PAGE_HEAP_CLASSES {
            in_place = heap_class(size, alignment) == class
        }
        else if heap_class(size, alignment) >= PAGE_HEAP_CLASSES {
            own :: cast[ptr[PagesBlockHeader]](cast[rawptr](cast[usize](memory) - 16))
            needed :: heap_pages_total(size, alignment)
            in_place = cast[usize](memory) + size <= cast[usize](own.pages) + own.total && needed * 2 >= own.total
        }
        if in_place {
            // What's past old_size may hold what a bigger size left there
            if size > old_size {
                intrinsics.mem_zero(cast[mut rawptr](heap_bytes(cast[usize](memory) + old_size)), size - old_size)
            }
            return memory
        }
        kept :: min(old_size, size)
        block :: heap_take(size, alignment, kept)
        if block == null {
            return null
        }
        intrinsics.mem_copy(cast[mut rawptr](heap_bytes(cast[usize](block))), memory, kept)
        heap_free(memory, old_size, alignment)
        return block
    }

    /**
     * Give a block back to the process's heap: a small block goes on its class's free list, and pages of its own are
     * unmapped. Chunks are never unmapped.
     *
     * @param memory A block from heap_allocate or heap_resize, not null, which nothing may use after this.
     * @param size The bytes memory was allocated or last resized to, which with alignment says its class.
     * @param alignment The alignment memory was allocated with, a power of two, or 0 for 16.
     */
    heap_free #no_context :: fn(memory : rawptr, size : usize, alignment : usize) {
        class :: heap_class(size, alignment)
        if class >= PAGE_HEAP_CLASSES {
            // Pages of its own, whose header has how many bytes of them, then where they start
            own :: cast[ptr[PagesBlockHeader]](cast[rawptr](cast[usize](memory) - 16))
            unmap_pages(own.pages, own.total)
            return void
        }
        heap :: &intrinsics.process_state().heap
        each :: &heap.classes[class]
        heap_lock(each)
        /*
         * By its address, as the heap's own memory: through memory itself, the stack checks couldn't tell it from a
         * caller's, and calls through the allocator would seem to write what the caller's arrays hold (docs/types.md,
         * What a Call Keeps)
         */
        block :: cast[usize](memory)
        cast[ptr[mut FreeBlock]](cast[rawptr](block))^ = FreeBlock.{each.free}
        each.free = cast[rawptr](block)
        heap_unlock(each)
    }
}
