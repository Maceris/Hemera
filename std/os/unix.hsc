package os

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * What Linux's and macOS's sides of std/os share: the environment, kept in the process state's environment pointers
 * from the startup, standard input, paths copied with a terminator, and the strings and descriptors run_process makes
 * for the child. Each system's calls are in its own files: linux.hsc and process_linux.hsc, mac.hsc and
 * process_mac.hsc.
 */
#if (OS == .Linux && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64 || TARGET_ARCH == .riscv64))
    || (OS == .Mac && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64)) {
    /**
     * Copy a path into a buffer with a terminator, as the system calls take it.
     *
     * @param path The path, as bytes.
     * @param buffer Where it's copied, usually PATH_BUFFER_SIZE bytes on the caller's stack. On failure, some of it
     *     may have been written.
     * @return True once the path and its 0 are at the buffer's start; false if they don't fit, or the path holds a 0
     *     byte, which would cut it short.
     */
    terminated :: fn(path : string, buffer : mut u8[]) -> bool {
        if path.count + 1 > buffer.count {
            return false
        }
        for character, index in path {
            if character == cast[char](0) || index >= buffer.count {
                return false
            }
            buffer[index] = cast[u8](character)
        }
        if path.count < buffer.count {
            buffer[path.count] = 0
        }
        return true
    }

    /**
     * Look up an environment variable in the environment the process started with.
     *
     * Entries are read from the startup's environment pointers, each name=value; the first whose name matches
     * exactly is used. An entry of more than runtime.ARGUMENT_TEXT_LIMIT bytes is skipped.
     *
     * @param name The variable's name, matched exactly, case and all.
     * @param allocator Where the value's copy is allocated from.
     * @return value The value, copied from allocator, which the caller owns; "", owning nothing, when it's set but
     *     empty or on failure.
     * @return error NotFound when it isn't set, name is empty, or the process has no environment; OutOfMemory when
     *     the copy couldn't be allocated; or null.
     */
    system_get_environment :: fn(
        name : string,
        allocator : runtime.Allocator
    ) -> (value #unrestricted : string, error : OsError?) {
        state :: intrinsics.process_state()
        if state.environment_pointers == null || name.count == 0 {
            return "", OsError.NotFound
        }
        index : usize = 0
        loop {
            entry :: cast[ptr[rawptr]](state.environment_pointers + index * 8)^
            if entry == null {
                break
            }
            index += 1
            text :: runtime.cstring_view(entry, runtime.ARGUMENT_TEXT_LIMIT) or_continue
            // name=value
            if text.count > name.count && text[name.count] == '=' {
                matches := true
                for character, position in name {
                    if position >= text.count || text[position] != character {
                        matches = false
                        break
                    }
                }
                if matches {
                    return copy_string(
                        string_of(cast[ptr[u8]](entry + name.count + 1), text.count - name.count - 1),
                        allocator
                    )
                }
            }
        }
        return "", OsError.NotFound
    }

    /**
     * Give the process's standard input, descriptor 0.
     *
     * @return file Descriptor 0, whether or not it's open: reading a closed one fails then.
     * @return error Always null.
     */
    system_standard_input :: fn() -> (file : File, error : OsError?) {
        return File.{handle = 0}, null
    }

    /**
     * Find whether an environment entry, NAME=value, is a name's.
     *
     * @param entry The entry, a 0-terminated string.
     * @param name The name.
     * @return Whether the entry starts with name and an '='.
     */
    entry_is_named :: fn(entry : rawptr, name : string) -> bool {
        for character, index in name {
            if cast[ptr[u8]](entry + index)^ != cast[u8](character) {
                return false
            }
        }
        return cast[ptr[u8]](entry + name.count)^ == cast[u8]('=')
    }

    /**
     * Set or remove an environment variable: a new envp, the process state's environment_pointers, with every entry
     * but name's, then name's new one when setting. The new list and entry come from runtime.PAGES_ALLOCATOR, as the
     * environment lasts as long as the process, and the old list is left, as another thread may be reading it. The C
     * library's own environment, which its getenv reads, isn't changed.
     *
     * @param name The name, checked by environment.hsc.
     * @param value The value, checked; not used when removing.
     * @param setting Whether it's set to value, or removed.
     * @return Null once it's done, or OutOfMemory.
     */
    system_set_environment :: fn(name : string, value : string, setting : bool) -> OsError? {
        state :: intrinsics.process_state()
        old :: state.environment_pointers
        count : usize = 0
        if old != null {
            loop {
                if cast[ptr[rawptr]](old + count * 8)^ == null {
                    break
                }
                count += 1
            }
        }
        pointers, list_error :: runtime.new_array(rawptr, count + 2, runtime.PAGES_ALLOCATOR)
        if list_error != null {
            return OsError.OutOfMemory
        }
        kept : usize = 0
        for index in 0..<count {
            entry :: cast[ptr[rawptr]](old + index * 8)^
            if !entry_is_named(entry, name) && kept < pointers.count {
                pointers[kept] = entry
                kept += 1
            }
        }
        if setting {
            // NAME=value and its 0
            text, text_error :: runtime.new_array(u8, name.count + value.count + 2, runtime.PAGES_ALLOCATOR)
            if text_error != null {
                runtime.free_array(pointers, runtime.PAGES_ALLOCATOR)
                return OsError.OutOfMemory
            }
            for character, index in name {
                if index < text.count {
                    text[index] = cast[u8](character)
                }
            }
            if name.count < text.count {
                text[name.count] = cast[u8]('=')
            }
            for character, index in value {
                at :: name.count + 1 + index
                if at < text.count {
                    text[at] = cast[u8](character)
                }
            }
            if kept < pointers.count {
                pointers[kept] = cast[rawptr](text.data)
                kept += 1
            }
        }
        if kept < pointers.count {
            pointers[kept] = null
        }
        state.environment_pointers = cast[rawptr](pointers.data)
        return null
    }

    /**
     * List the environment's variables, from the process state's environment_pointers.
     *
     * @param listing Where they're added, grown from context.allocator.
     * @param allocator Where names and values are allocated from.
     * @return Null, or OutOfMemory.
     */
    system_list_environment :: fn(
        listing : ptr[mut EnvironmentVariable[..]],
        allocator : runtime.Allocator
    ) -> OsError? {
        pointers :: intrinsics.process_state().environment_pointers
        if pointers == null {
            return null
        }
        index : usize = 0
        loop {
            entry :: cast[ptr[rawptr]](pointers + index * 8)^
            if entry == null {
                return null
            }
            index += 1
            text :: runtime.cstring_view(entry, runtime.ARGUMENT_TEXT_LIMIT) or_continue
            error :: add_environment_entry(listing, text, allocator)
            if error != null {
                return error
            }
        }
    }

    /**
     * Give the folder for temporary files: TMPDIR when it's set and not empty, or /tmp.
     *
     * @param allocator Where the path is allocated from.
     * @return path The path, which the caller owns.
     * @return error OutOfMemory when it couldn't be allocated, or null.
     */
    system_temporary_directory :: fn(allocator : runtime.Allocator) -> (path #unrestricted : string, error : OsError?) {
        value, error :: system_get_environment("TMPDIR", allocator)
        if error == null && value.count > 0 {
            return value, null
        }
        if error == .OutOfMemory {
            return "", error
        }
        return copy_string("/tmp", allocator)
    }

    /** The poll event for a descriptor with something to read, or at its end. */
    POLLIN : i16 : 1
    /** The errno for nothing being at a path, the same on both systems. */
    ENOENT : u64 : 2
    /** The errno for a system call a signal interrupted, which is worth making again, the same on both systems. */
    EINTR : u64 : 4

    /** The C struct pollfd: a descriptor poll watches, and what it found. */
    PollDescriptor :: struct {
        /** The descriptor, or a negative number for poll to skip this one. */
        descriptor : i32,
        /** The events waited for, like POLLIN. */
        events : i16,
        /** The events that happened, filled in by poll: nonzero when the descriptor is ready, ended or broken. */
        returned : i16,
    }

    /**
     * Join up to three strings, with a terminator after them, as execve takes its strings.
     *
     * @param made Where the copy is kept, so every copy is freed together; the caller frees each, then made.
     * @param first What the copy starts with, its bytes copied as they are; it can be empty, and a 0 byte in it ends
     *     the string execve sees early.
     * @param second The second part, or "" for none.
     * @param third The third part, or "" for none.
     * @return The copy's first byte, in memory from the context's allocator that made holds, good until that's
     *     freed. Null if it couldn't be allocated, and then nothing is added to made.
     */
    c_copy :: fn(
        made : ptr[mut u8[..][]],
        first : string,
        second : string = "",
        third : string = ""
    ) -> rawptr #unrestricted {
        bytes, error :: runtime.new_array(u8, first.count + second.count + third.count + 1)
        if error != null || bytes.count == 0 {
            return null
        }
        at : usize = 0
        for character in first {
            if at < bytes.count {
                bytes[at] = cast[u8](character)
            }
            at += 1
        }
        for character in second {
            if at < bytes.count {
                bytes[at] = cast[u8](character)
            }
            at += 1
        }
        for character in third {
            if at < bytes.count {
                bytes[at] = cast[u8](character)
            }
            at += 1
        }
        bytes[bytes.count - 1] = 0
        runtime.array_add(made, bytes)
        return cast[rawptr](&bytes[0])
    }

    /**
     * The places run_process tries for a program, as execvp does, each with a terminator.
     *
     * @param made Where each copy is kept, as c_copy keeps them.
     * @param candidates Where they're added, grown with the context's allocator.
     * @param program The program: a path if it holds a '/', tried as it is; otherwise a name, tried in each folder of
     *     the PATH in turn (an empty entry being the current folder), or in /usr/bin and then the current folder when
     *     the PATH isn't set.
     */
    program_candidates :: fn(made : ptr[mut u8[..][]], candidates : ptr[mut rawptr[..]], program : string) {
        is_path := false
        for character in program {
            is_path = is_path || character == '/'
        }
        if is_path {
            runtime.array_add(candidates, c_copy(made, program))
            return void
        }
        search, missing :: system_get_environment("PATH", context.allocator)
        if missing != null {
            runtime.array_add(candidates, c_copy(made, "/usr/bin/", program))
        }
        start : usize = 0
        for i in 0..<search.count + 1 {
            if i < search.count && search[i] != ':' {
                continue
            }
            // An empty entry is the current folder
            folder :: if start < i && i <= search.count {
                string_of(cast[ptr[u8]](search.data + start), i - start)
            }
            else {
                "."
            }
            runtime.array_add(candidates, c_copy(made, folder, "/", program))
            start = i + 1
        }
        if missing == null {
            runtime.free_array(view_of(cast[ptr[u8]](search.data), search.count))
        }
    }

    /**
     * The exit code run_process gives from a wait status: the code a program exited with, 0 to 255, or 128 plus the
     * signal that killed it, as shells give.
     *
     * @param status The status waitpid or wait4 stored.
     * @return The exit code.
     */
    exit_code_of :: fn(status : i32) -> int {
        // Exited: the code in the second byte; killed by a signal: 128 and the signal
        code :: if status & 0x7f == 0 { (status >> 8) & 0xff } else { 128 + (status & 0x7f) }
        return cast[int](code)
    }
}
