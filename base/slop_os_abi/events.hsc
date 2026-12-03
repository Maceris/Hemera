package slop_os_abi

/*
 * SlopOS's logger (the SlopOS repository's design/observability.md §2, decisions/0093): context.logger's records,
 * written into a ring the process shares with the events service, with no system call per record. A record is the
 * monotonic time, the level, the format string, and each argument as its type's schema hash and its value, written by
 * schema_write_value; the service renders it when it's read. A literal format string is named by its offset in the
 * program's image; any other is the record's first argument. The first time a process uses a format string or a type,
 * the ring is given its text or its schema first, so the service can render what follows without the program's image.
 *
 * The ring's layout is declared for every OS, for the events service to read it with.
 *
 * The ring: an EventsRing, then size bytes of entries, each an EventsEntry and what its kind has, padded to
 * 8 bytes. An entry never wraps: one that wouldn't fit before the end is put at the start, after a Pad. The writer
 * publishes what it wrote by moving written on, and the reader what it's read by moving read on; both only grow. A
 * full ring drops the newest records, which are counted, and reported in a Dropped entry once there's room. A reader
 * that sets waiting before it waits is woken by a one-byte message on the doorbell, the next time anything's written.
 * A reader that takes a ring over from one that ended moves reader on, and the writer gives every format string and
 * schema again from its next record, as the new reader knows none of them.
 */

/** A ring's first four bytes, "EVTR" read as a little-endian u32; a ring without them isn't written to. */
EVENTS_MAGIC : u32 : 0x52545645
/** The ring layout's version this runtime writes; a ring of another version isn't written to. */
EVENTS_VERSION : u32 : 1
/** A ring's bytes, its header's included, as the events service makes it. */
EVENTS_RING_BYTES : u64 : 16384

/** The header at a ring's start, which its entries follow; 64 bytes. */
EventsRing :: struct {
    /** EVENTS_MAGIC. */
    magic : u32,
    /** EVENTS_VERSION. */
    version : u32,
    /** Bytes of entries after the header, at most EVENTS_RING_BYTES less the header's. */
    size : u64,
    /** Bytes ever written, which only the writer moves on, and only grows; its place in the ring is modulo size. */
    written : u64,
    /** Bytes ever read, which only the reader moves on, and never past written. */
    read : u64,
    /** 1 while the reader waits for the doorbell; the writer clears it, and rings. */
    waiting : u32,
    /**
     * Which reader's the ring is: moved on by each that takes the ring over, which tells the writer to give every
     * format string and schema again.
     */
    reader : u32,
    /** Unused, zero, keeping the header 64 bytes. */
    unused : u64[3],
}

#assert size_of(EventsRing) == 64

/** The header every entry in the ring starts with. */
EventsEntry :: struct {
    /** Its bytes, this header's included, a multiple of 8. */
    size : u32,
    /** What it is: one of the EVENTS_ kinds, PAD to DROPPED. */
    kind : u16,
    /** Unused, zero. */
    reserved : u16,
}

// An entry's kinds.
/** An entry's kind: nothing, filling the ring's end where the next entry wouldn't fit; the reader skips it. */
EVENTS_PAD : u16 : 1
/** An entry's kind: a format string's text (EventsFormat). */
EVENTS_FORMAT : u16 : 2
/** An entry's kind: a type's schema (EventsSchema). */
EVENTS_SCHEMA : u16 : 3
/** An entry's kind: a log record (EventsRecord). */
EVENTS_RECORD : u16 : 4
/** An entry's kind: a count of records dropped (EventsDropped). */
EVENTS_DROPPED : u16 : 5

/** A format string's text, then count bytes of it. */
EventsFormat :: struct {
    /** Its entry's header, kind EVENTS_FORMAT. */
    entry : EventsEntry,
    /** The format string's offset in the program's image, which later records name it by. */
    offset : u64,
    /** How many bytes of text follow, not counting the padding to 8. */
    count : u32,
    /** Unused, zero. */
    reserved : u32,
}

/** A type's schema (schema_write), then count bytes of it. */
EventsSchema :: struct {
    /** Its entry's header, kind EVENTS_SCHEMA. */
    entry : EventsEntry,
    /** The type's schema hash, BLAKE3-256 of the bytes that follow, which later arguments name it by. */
    hash : u8[32],
    /** How many bytes of schema follow, not counting the padding to 8. */
    count : u32,
    /** Unused, zero. */
    reserved : u32,
}

/** A record, then its arguments, each a EventsArgument and count bytes of its value, padded to 8. */
EventsRecord :: struct {
    /** Its entry's header, kind EVENTS_RECORD. */
    entry : EventsEntry,
    /** The monotonic clock's nanoseconds when it was written. */
    time : u64,
    /** Its LogLevel, as a number. */
    level : u8,
    /** How many arguments follow, the format string's among them when it isn't named, at most 32. */
    argument_count : u8,
    /** 1 if the format string is named by format; 0 if it's the first argument. */
    named : u8,
    /** Unused, zero. */
    reserved : u8,
    /** Unused, zero. */
    reserved_more : u32,
    /** The format string's offset in the program's image when named is 1, given before in a Format entry; else 0. */
    format : u64,
}

/** An argument's header in a record, which count bytes of its value follow, padded to 8. */
EventsArgument :: struct {
    /** The schema hash of the argument's type, given before in a Schema entry. */
    hash : u8[32],
    /** How many bytes of value follow, as schema_write_value writes it, not counting the padding. */
    count : u32,
    /** Unused, zero. */
    reserved : u32,
}

/** How many records were dropped while the ring was full. */
EventsDropped :: struct {
    /** Its entry's header, kind EVENTS_DROPPED. */
    entry : EventsEntry,
    /** How many records were dropped since the last one written, at least 1. */
    count : u64,
}

/** The most arguments a record holds, its format string's among them; any after them aren't written. */
EVENTS_MAX_ARGUMENTS :: 32

/**
 * Round a number up to a multiple of 8, as every entry and argument in the ring is padded.
 *
 * @param count The number, in bytes; within 7 of u64's largest, it wraps.
 * @return The smallest multiple of 8 that's at least count; 0 for 0.
 */
events_padded #no_context :: fn(count : u64) -> u64 {
    return (count + 7) & ~cast[u64](7)
}
