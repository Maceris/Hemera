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
     * Allocate, reallocate or free with the process's PageHeap (process.hsc), which any thread can use.
     *
     * Blocks are zeroed, and any alignment works: above 16, a block gets pages of its own. A reallocation makes a new
     * block, copies what fits of the old one into it and frees the old one.
     *
     * @param allocator_data Unused: there's one heap for the process.
     * @param size The bytes wanted; 0 allocates nothing, so with old_memory it only frees.
     * @param alignment The alignment wanted, a power of two, or 0 for 16.
     * @param old_memory A block from this allocator to reallocate or free, or null for none.
     * @param old_size How many bytes old_memory holds, of which as many as fit in size are copied.
     * @param location The caller's location; unused.
     * @return The new block of size bytes, what was copied from old_memory then zeros, owned by the caller until it's
     *     given back here; empty when size is 0 or on an error.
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
        result := empty
        if size > 0 {
            if alignment & (alignment - 1) != 0 {
                return empty, AllocatorError.InvalidArgument
            }
            block :: heap_allocate(size, alignment)
            if block == null {
                return empty, AllocatorError.OutOfMemory
            }
            result = view_of(cast[ptr[mut u8]](block), size)
        }
        if old_memory != null {
            if size > 0 {
                intrinsics.mem_copy(cast[mut rawptr](result.data), old_memory, min(old_size, size))
            }
            heap_free(old_memory)
        }
        return result, null
    }

    /*
     * A block's 16-byte header, and a free block's link, as structs of their own rather than integers, so storing them
     * changes nothing read as another type (docs/types.md, What a Call Keeps).
     */

    /** In front of a block with pages of its own: its pages' size, at least PAGE_HEAP_CLASSES, and where they start. */
    PagesBlockHeader :: struct {
        /** How many bytes of pages, as map_pages was asked for. */
        total : usize,
        /** The pages' first byte, as map_pages gave it. */
        pages : rawptr,
    }

    /** In front of a small block: its class, below PAGE_HEAP_CLASSES, where PagesBlockHeader has its total. */
    SmallBlockHeader :: struct {
        /** The class whose free list it goes back on. */
        class : usize,
    }

    /** A free small block, where its header was: the next free block of its class, or null. */
    FreeBlock :: struct {
        next : rawptr,
    }

    /** The allocator over the process's PageHeap; it holds no state, so it's a constant. */
    PAGES_ALLOCATOR :: Allocator.{pages_allocator_function, null}

    /**
     * Find the smallest size class whose blocks hold size bytes.
     *
     * @param size The bytes wanted, not counting the block's 16-byte header; 0 is class 0.
     * @return The class, from 0 for 16 bytes to PAGE_HEAP_CLASSES - 1 for 32 KiB, or PAGE_HEAP_CLASSES when the block
     *     needs pages of its own.
     */
    heap_class #no_context :: fn(size : usize) -> usize {
        class : usize = 0
        block : usize = 16
        loop {
            if size <= block {
                return class
            }
            class += 1
            block = block * 2
        }
        while class < PAGE_HEAP_CLASSES
        return PAGE_HEAP_CLASSES
    }

    /**
     * Give the size of the chunks a class's blocks are carved from: PAGE_HEAP_CHUNK, or room for
     * PAGE_HEAP_CHUNK_BLOCKS blocks where that's more, in whole pages.
     *
     * @param block_size The class's blocks' bytes, their 16-byte headers included.
     * @return The chunk's bytes, a multiple of PAGE_SIZE.
     */
    page_heap_chunk #no_context :: fn(block_size : usize) -> usize {
        least :: block_size * PAGE_HEAP_CHUNK_BLOCKS
        if least <= PAGE_HEAP_CHUNK {
            return PAGE_HEAP_CHUNK
        }
        return align_up(least, PAGE_SIZE)
    }

    /**
     * Take the heap's lock, spinning until it's free.
     *
     * It isn't reentrant, and doesn't park: it's only held for a few instructions, or while a chunk is mapped.
     *
     * @param heap The heap, the process's.
     */
    heap_lock #no_context :: fn(heap : ptr[mut PageHeap]) {
        loop {
            if intrinsics.interlocked_exchange_u32(&heap.lock, 1) == 0 {
                break
            }
            intrinsics.spin_hint()
        }
    }

    /**
     * Give back the heap's lock, with release ordering, so the next holder sees the free lists as they were left.
     *
     * @param heap The heap, whose lock the caller holds.
     */
    heap_unlock #no_context :: fn(heap : ptr[mut PageHeap]) {
        intrinsics.atomic_store_u32_release(&heap.lock, 0)
    }

    /**
     * Allocate zeroed bytes from the process's heap.
     *
     * A block of up to 32 KiB, aligned to at most 16, comes from its class's free list, which a new chunk
     * (page_heap_chunk) fills when it's empty; anything else gets pages of its own.
     *
     * @param size How many bytes the block has to hold, which may be 0; above 32 KiB, it gets pages of its own.
     * @param alignment The alignment wanted, a power of two, or 0 for 16; above 16, the block gets pages of its own.
     * @return The block's first byte, after its 16-byte header, which heap_free takes back; or null when the system
     *     has no pages to map.
     */
    heap_allocate #no_context :: fn(size : usize, alignment : usize) -> rawptr {
        class :: heap_class(size)
        if class >= PAGE_HEAP_CLASSES || alignment > 16 {
            // Pages of its own, with what freeing them needs in front
            align :: if alignment > 16 { alignment } else { cast[usize](16) }
            total :: align_up(size + align + 16, PAGE_SIZE)
            pages :: map_pages(total)
            if pages == null {
                return null
            }
            start :: align_up(cast[usize](pages) + 16, align)
            cast[ptr[mut PagesBlockHeader]](cast[rawptr](start - 16))^ = PagesBlockHeader.{total, pages}
            return cast[rawptr](start)
        }
        heap :: &intrinsics.process_state().heap
        block_size :: (cast[usize](16) << class) + 16
        heap_lock(heap)
        if class < PAGE_HEAP_CLASSES && heap.free_lists[class] == null {
            // A new chunk of this class's blocks, each on the free list
            chunk_size :: page_heap_chunk(block_size)
            chunk :: map_pages(chunk_size)
            if chunk == null {
                heap_unlock(heap)
                return null
            }
            count :: chunk_size / block_size
            for i in 0..<count {
                block :: cast[ptr[mut FreeBlock]](cast[rawptr](cast[usize](chunk) + i * block_size))
                block^ = FreeBlock.{heap.free_lists[class]}
                heap.free_lists[class] = cast[rawptr](block)
            }
        }
        header :: if class < PAGE_HEAP_CLASSES { heap.free_lists[class] } else { null }
        if class < PAGE_HEAP_CLASSES {
            heap.free_lists[class] = cast[ptr[FreeBlock]](header).next
        }
        heap_unlock(heap)
        cast[ptr[mut SmallBlockHeader]](header)^ = SmallBlockHeader.{class}
        start :: cast[ptr[mut u8]](cast[rawptr](cast[usize](header) + 16))
        intrinsics.mem_zero(cast[mut rawptr](start), size)
        return cast[rawptr](start)
    }

    /**
     * Give a block back to the process's heap: a small block goes on its class's free list, and pages of its own are
     * unmapped. Chunks are never unmapped.
     *
     * @param memory A block from heap_allocate, not null, which nothing may use after this.
     */
    heap_free #no_context :: fn(memory : rawptr) {
        header :: cast[usize](memory) - 16
        first :: cast[ptr[SmallBlockHeader]](cast[rawptr](header)).class
        if first >= PAGE_HEAP_CLASSES {
            // Pages of its own, whose header has how many bytes of them, then where they start
            own :: cast[ptr[PagesBlockHeader]](cast[rawptr](header))
            unmap_pages(own.pages, own.total)
            return void
        }
        heap :: &intrinsics.process_state().heap
        heap_lock(heap)
        cast[ptr[mut FreeBlock]](cast[rawptr](header))^ = FreeBlock.{heap.free_lists[first]}
        heap.free_lists[first] = cast[rawptr](header)
        heap_unlock(heap)
    }
}
