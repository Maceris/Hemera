/*
 * std/concurrency's WaitGroup, Semaphore, RwLock and Once between threads, and a Channel's try_send and try_receive.
 * WORKERS threads each run ROUNDS rounds of: taking a semaphore of PERMITS and counting how many are inside it at
 * once; writing two fields under the read-write lock with a spin between, or reading them and checking they agree;
 * and running a Once that counts how many times its action runs. A wait group counts the threads out. Nothing sleeps:
 * spins are a bounded number of spin hints.
 */
package coordination_test

import concurrency from "std:concurrency"
import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import testing from "std:testing"

/** Threads the test starts. */
WORKERS :: 8
/** Rounds each runs. */
ROUNDS :: 200
/** The semaphore's permits. */
PERMITS :: 3
/** Spin hints while inside the semaphore or between a writer's two fields, so others come along meanwhile. */
SPINS :: 200

/** What the threads share, on the heap. */
Shared :: struct {
    group : concurrency.WaitGroup,
    slots : concurrency.Semaphore,
    /** How many are inside the semaphore now, and the most there were at once; atomic. */
    inside : u64,
    most_inside : u64,
    table : concurrency.RwLock,
    /** Written together under table to write; a reader sees them equal. */
    first : u64,
    second : u64,
    /** Reads that saw first and second differ; atomic. */
    torn_reads : u64,
    /** Reads done; atomic. */
    reads : u64,
    setup : concurrency.Once,
    /** How many times setup's action ran, and how many once_do calls said they ran it; atomic. */
    setup_runs : u64,
    setup_claims : u64,
}

/** Spin a while without sleeping. */
spin :: fn() {
    for i in 0..<SPINS {
        intrinsics.spin_hint()
    }
}

/** Setup's action: count a run. */
count_setup :: fn(shared : ptr[mut Shared]) {
    intrinsics.interlocked_increment_u64(&shared.setup_runs)
    spin()
}

/** Raise most_inside to at least seen. */
raise_most :: fn(shared : ptr[mut Shared], seen : u64) {
    loop {
        most :: intrinsics.atomic_load_u64_acquire(&shared.most_inside)
        if seen <= most {
            break
        }
        _, swapped :: intrinsics.interlocked_compare_exchange_u64(&shared.most_inside, seen, most)
        if swapped {
            break
        }
    }
}

worker : runtime.ThreadFunction : fn(data #escaping : any) {
    shared :: cast[ptr[mut Shared]](context.user_data)
    for round in 0..<ROUNDS {
        if concurrency.once_do(&shared.setup, count_setup, shared) {
            intrinsics.interlocked_increment_u64(&shared.setup_claims)
        }
        concurrency.semaphore_acquire(&shared.slots)
        now :: intrinsics.interlocked_increment_u64(&shared.inside) + 1
        raise_most(shared, now)
        spin()
        intrinsics.interlocked_decrement_u64(&shared.inside)
        concurrency.semaphore_release(&shared.slots)
        if round % 4 == 0 {
            concurrency.rw_lock_write(&shared.table)
            shared.first += 1
            spin()
            shared.second += 1
            concurrency.rw_unlock_write(&shared.table)
        } else {
            concurrency.rw_lock_read(&shared.table)
            if shared.first != shared.second {
                intrinsics.interlocked_increment_u64(&shared.torn_reads)
            }
            intrinsics.interlocked_increment_u64(&shared.reads)
            concurrency.rw_unlock_read(&shared.table)
        }
    }
    concurrency.wait_group_done(&shared.group)
}

coordinates_threads #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    shared :: runtime.new(Shared)
    defer runtime.free(shared)
    concurrency.semaphore_release(&shared.slots, PERMITS)
    concurrency.wait_group_add(&shared.group, WORKERS)
    threads : rawptr[WORKERS]
    push_context with_shared (user_data = cast[rawptr](shared)) {
        for i in 0..<WORKERS {
            thread :: runtime.thread_create(worker)
            testing.require(t, runtime.thread_start(thread), "each thread starts")?
            threads[i] = cast[rawptr](thread)
        }
    }
    concurrency.wait_group_wait(&shared.group)
    testing.expect_eq(t, shared.group.count, 0, "every thread counted out before the wait ends")
    for i in 0..<WORKERS {
        runtime.thread_join(cast[ptr[mut runtime.Thread]](threads[i]))
    }
    testing.expect_le(t, shared.most_inside, PERMITS, "never more inside the semaphore than its permits")
    testing.expect_ge(t, shared.most_inside, 1, "and some went in")
    testing.expect_eq(t, shared.slots.permits, PERMITS, "every permit given back")
    testing.expect_eq(t, shared.first, WORKERS * ROUNDS / 4, "every write")
    testing.expect_eq(t, shared.second, shared.first, "both fields written each time")
    testing.expect_eq(t, shared.torn_reads, 0, "no reader saw a write half done")
    testing.expect_eq(t, shared.reads, WORKERS * ROUNDS * 3 / 4, "every read")
    testing.expect_eq(t, shared.setup_runs, 1, "the Once's action ran once")
    testing.expect_eq(t, shared.setup_claims, 1, "and one call said it ran it")
    testing.expect(t, concurrency.once_is_done(&shared.setup), "it's done")
    // Waiting on a group at 0 returns at once
    concurrency.wait_group_wait(&shared.group)
    return .Ok
}

tries_without_waiting #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    slots : concurrency.Semaphore
    testing.expect(t, !concurrency.semaphore_try_acquire(&slots), "no permits: refused")
    concurrency.semaphore_release(&slots, 1)
    testing.expect(t, concurrency.semaphore_try_acquire(&slots), "one permit: taken")
    testing.expect(t, !concurrency.semaphore_try_acquire(&slots), "then none")

    table : concurrency.RwLock
    testing.expect(t, concurrency.rw_try_lock_read(&table), "read")
    testing.expect(t, concurrency.rw_try_lock_read(&table), "read by two")
    testing.expect(t, !concurrency.rw_try_lock_write(&table), "not written while read")
    concurrency.rw_unlock_read(&table)
    concurrency.rw_unlock_read(&table)
    testing.expect(t, concurrency.rw_try_lock_write(&table), "written once no one reads")
    testing.expect(t, !concurrency.rw_try_lock_read(&table), "not read while written")
    testing.expect(t, !concurrency.rw_try_lock_write(&table), "nor written by two")
    concurrency.rw_unlock_write(&table)
    testing.expect(t, concurrency.rw_try_lock_read(&table), "read again after")
    concurrency.rw_unlock_read(&table)

    channel :: runtime.new(concurrency.Channel[int, 2])
    defer runtime.free(channel)
    testing.expect_eq(t, concurrency.channel_try_receive(channel), null, "empty: nothing")
    testing.expect_eq(t, concurrency.channel_try_send(channel, 1), null, "sent")
    testing.expect_eq(t, concurrency.channel_try_send(channel, 2), null, "sent again")
    testing.expect_eq(t, concurrency.channel_try_send(channel, 3), 3, "full: given back")
    testing.expect(t, !concurrency.channel_is_closed(channel), "full, not closed")
    testing.expect_eq(t, concurrency.channel_try_receive(channel), 1, "the oldest")
    concurrency.channel_close(channel)
    testing.expect_eq(t, concurrency.channel_try_send(channel, 4), 4, "closed: given back")
    testing.expect(t, concurrency.channel_is_closed(channel), "closed")
    testing.expect_eq(t, concurrency.channel_try_receive(channel), 2, "what was left")
    testing.expect_eq(t, concurrency.channel_try_receive(channel), null, "then nothing")
    return .Ok
}
