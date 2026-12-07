package concurrency

import intrinsics from "base:intrinsics"

/*
 * Coordination built on Mutex and Condition, so a fiber that waits parks, letting its carrier run others, and a
 * thread blocks, as the mutex's waiters do: WaitGroup, Semaphore, RwLock and Once. Each one's zero value is ready to
 * use, and none can be copied once it's in use, since waiters link to where it is.
 */

/**
 * A count of work still going, which waiters wait to reach 0: wait_group_add before starting each piece of work,
 * wait_group_done as each ends, wait_group_wait to wait for them all.
 *
 *     group : WaitGroup
 *     wait_group_add(&group, 3)
 *     // three fibers or threads, each calling wait_group_done(&group) at its end
 *     wait_group_wait(&group)
 *
 * Its zero value counts nothing. It can be used again once it's back at 0.
 */
WaitGroup :: struct {
    /** Guards count. */
    lock : Mutex,
    /** What waiters wait on, broadcast when count reaches 0. */
    finished : Condition,
    /** The work still going, never negative. */
    count : i64,
}

/**
 * Add to a wait group's count, as work starts, or take from it.
 *
 * @param group The group.
 * @param delta How much to add: positive before starting work, or negative, as wait_group_done is -1. Taking the
 *     count below 0 calls context.assertion_handler, which ends the program, as a done without its add is a bug.
 * @param location Where the call is, for that report; the caller's by default.
 */
wait_group_add :: fn(group : ptr[mut WaitGroup], delta : i64, location := #caller_location) {
    mutex_lock(&group.lock)
    defer mutex_unlock(&group.lock)
    count :: group.count + delta
    if count < 0 {
        context.assertion_handler(location, "a wait group's count went below 0: more done than added")
    }
    group.count = count
    if count == 0 {
        condition_broadcast(&group.finished)
    }
}

/**
 * Take one from a wait group's count, as a piece of work ends, waking its waiters when it reaches 0.
 *
 * @param group The group, which a wait_group_add counted this work in.
 * @param location Where the call is, for the report if the count goes below 0; the caller's by default.
 */
wait_group_done :: fn(group : ptr[mut WaitGroup], location := #caller_location) {
    wait_group_add(group, -1, location)
}

/**
 * Wait until a wait group's count is 0; return at once if it is.
 *
 * @param group The group. Work added after its count reached 0 and this returned isn't waited for.
 */
wait_group_wait :: fn(group : ptr[mut WaitGroup]) {
    mutex_lock(&group.lock)
    defer mutex_unlock(&group.lock)
    loop {
        condition_wait(&group.finished, &group.lock)
    }
    while group.count > 0
}

/**
 * A count of permits: acquiring takes one, waiting while there are none, and releasing gives them back, as for letting
 * at most n fibers or threads use something at once.
 *
 *     slots := Semaphore.{permits = 4}       // or a zeroed one and semaphore_release(&slots, 4)
 *     semaphore_acquire(&slots)
 *     defer semaphore_release(&slots, 1)
 *
 * Its zero value has no permits. Waiters aren't served strictly in order: one that comes as permits are released can
 * take one before a waiter that's woken.
 */
Semaphore :: struct {
    /** Guards permits. */
    lock : Mutex,
    /** What acquirers wait on for a permit. */
    available : Condition,
    /** The permits free now. */
    permits : u64,
}

/**
 * Take a permit, waiting until there's one.
 *
 * @param semaphore The semaphore, one permit fewer afterwards.
 */
semaphore_acquire :: fn(semaphore : ptr[mut Semaphore]) {
    mutex_lock(&semaphore.lock)
    defer mutex_unlock(&semaphore.lock)
    loop {
        condition_wait(&semaphore.available, &semaphore.lock)
    }
    while semaphore.permits == 0
    semaphore.permits -= 1
}

/**
 * Take a permit if there's one free now, without waiting.
 *
 * @param semaphore The semaphore.
 * @return True if a permit was taken; false, changing nothing, if there were none.
 */
semaphore_try_acquire :: fn(semaphore : ptr[mut Semaphore]) -> bool {
    mutex_lock(&semaphore.lock)
    defer mutex_unlock(&semaphore.lock)
    if semaphore.permits == 0 {
        return false
    }
    semaphore.permits -= 1
    return true
}

/**
 * Give permits back, waking as many waiters.
 *
 * @param semaphore The semaphore.
 * @param count How many permits, 0 or more; there's no limit, so releasing more than were acquired adds permits.
 */
semaphore_release :: fn(semaphore : ptr[mut Semaphore], count : u64 = 1) {
    mutex_lock(&semaphore.lock)
    defer mutex_unlock(&semaphore.lock)
    semaphore.permits += count
    for woken in 0..<count {
        if semaphore.available.first == null {
            break
        }
        condition_signal(&semaphore.available)
    }
}

/**
 * A lock that many can hold to read at once, or one to write, alone.
 *
 *     rw_lock_read(&table_lock)
 *     defer rw_unlock_read(&table_lock)
 *
 * Writers come first: once a writer waits, readers coming after it wait too, so a steady stream of readers can't keep
 * a writer out. Its zero value is unlocked. It isn't reentrant: a reader that reads again while a writer waits waits
 * forever, and so does a writer that locks again.
 */
RwLock :: struct {
    /** Guards the rest. */
    lock : Mutex,
    /** What readers wait on, broadcast when a writer is done. */
    readable : Condition,
    /** What writers wait on, signalled when the last reader or a writer is done. */
    writable : Condition,
    /** How many hold it to read. */
    readers : u64,
    /** Whether a writer holds it. */
    writing : bool,
    /** How many writers wait for it, which readers coming now wait behind. */
    writers_waiting : u64,
}

/**
 * Hold a read-write lock to read, waiting while a writer holds it or waits for it.
 *
 * @param rw The lock, held to read until rw_unlock_read.
 */
rw_lock_read :: fn(rw : ptr[mut RwLock]) {
    mutex_lock(&rw.lock)
    defer mutex_unlock(&rw.lock)
    loop {
        condition_wait(&rw.readable, &rw.lock)
    }
    while rw.writing || rw.writers_waiting > 0
    rw.readers += 1
}

/**
 * Hold a read-write lock to read if that can be done now, without waiting.
 *
 * @param rw The lock.
 * @return True if it's held to read, until rw_unlock_read; false if a writer holds it or waits for it.
 */
rw_try_lock_read :: fn(rw : ptr[mut RwLock]) -> bool {
    mutex_lock(&rw.lock)
    defer mutex_unlock(&rw.lock)
    if rw.writing || rw.writers_waiting > 0 {
        return false
    }
    rw.readers += 1
    return true
}

/**
 * Stop reading under a read-write lock, letting a waiting writer in when it's the last reader.
 *
 * @param rw The lock, which the caller holds to read. Nothing checks that it does.
 */
rw_unlock_read :: fn(rw : ptr[mut RwLock]) {
    mutex_lock(&rw.lock)
    defer mutex_unlock(&rw.lock)
    if rw.readers > 0 {
        rw.readers -= 1
    }
    if rw.readers == 0 {
        condition_signal(&rw.writable)
    }
}

/**
 * Hold a read-write lock to write, waiting until no one else holds it.
 *
 * @param rw The lock, held to write, alone, until rw_unlock_write.
 */
rw_lock_write :: fn(rw : ptr[mut RwLock]) {
    mutex_lock(&rw.lock)
    defer mutex_unlock(&rw.lock)
    rw.writers_waiting += 1
    loop {
        condition_wait(&rw.writable, &rw.lock)
    }
    while rw.writing || rw.readers > 0
    rw.writers_waiting -= 1
    rw.writing = true
}

/**
 * Hold a read-write lock to write if no one holds it now, without waiting.
 *
 * @param rw The lock.
 * @return True if it's held to write, until rw_unlock_write; false if anyone holds it.
 */
rw_try_lock_write :: fn(rw : ptr[mut RwLock]) -> bool {
    mutex_lock(&rw.lock)
    defer mutex_unlock(&rw.lock)
    if rw.writing || rw.readers > 0 {
        return false
    }
    rw.writing = true
    return true
}

/**
 * Stop writing under a read-write lock: the next writer waiting goes first, or else every reader waiting.
 *
 * @param rw The lock, which the caller holds to write. Nothing checks that it does.
 */
rw_unlock_write :: fn(rw : ptr[mut RwLock]) {
    mutex_lock(&rw.lock)
    defer mutex_unlock(&rw.lock)
    rw.writing = false
    if rw.writers_waiting > 0 {
        condition_signal(&rw.writable)
    }
    else {
        condition_broadcast(&rw.readable)
    }
}

/**
 * Something done once: the first once_do runs its action, and every other waits for that to finish, then returns
 * without running its own.
 *
 *     setup : Once
 *     once_do(&setup, load_tables, &tables)
 *
 * Its zero value hasn't run. Once its action has run it stays done; there's no resetting it.
 */
Once :: struct {
    /** Held while the action runs, so others wait for it. */
    lock : Mutex,
    /** 1 once the action has run, read atomically so later calls needn't take the lock. */
    done : u32,
}

/**
 * Run an action if nothing has run under this Once yet, or wait for the one that's running to finish.
 *
 * @tparam T What the action is given.
 * @param once The Once.
 * @param action What's run, at most once for this Once. If it never returns, nor do the others waiting.
 * @param value What action is given.
 * @return True if this call ran its action; false if another had, or did meanwhile, and that one has finished.
 */
once_do :: fn[T](once : ptr[mut Once], action : (fn(value : T)), value : T) -> bool {
    if intrinsics.atomic_load_u32_acquire(&once.done) != 0 {
        return false
    }
    mutex_lock(&once.lock)
    defer mutex_unlock(&once.lock)
    if intrinsics.atomic_load_u32_acquire(&once.done) != 0 {
        return false
    }
    action(value)
    intrinsics.atomic_store_u32_release(&once.done, 1)
    return true
}

/**
 * Tell whether a Once's action has run.
 *
 * @param once The Once; only read.
 * @return True once an action has finished under it; false before, and while one is running.
 */
once_is_done :: fn(once : ptr[Once]) -> bool {
    return intrinsics.atomic_load_u32_acquire(&once.done) != 0
}
