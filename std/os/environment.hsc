package os

import runtime from "base:runtime"

/*
 * The process's environment variables, beyond get_environment (files.hsc): setting, removing and listing them.
 *
 * Like C's setenv, these aren't safe while another thread sets or reads the environment, or starts a program with
 * run_process, which hands the environment on.
 */

/** One environment variable, from list_environment. */
EnvironmentVariable :: struct {
    /** Its name, as UTF-8, never empty. */
    name : string,
    /** Its value, as UTF-8; empty when it's set to "". */
    value : string,
}

/**
 * Tell whether text can be an environment variable's name.
 *
 * @param name The name.
 * @return Whether it isn't empty and holds no '=' or 0 byte.
 */
is_environment_name :: fn(name : string) -> bool {
    if name.count == 0 {
        return false
    }
    for character in name {
        if character == '=' || character == cast[char](0) {
            return false
        }
    }
    return true
}

/**
 * Set an environment variable for this process and the programs it starts after.
 *
 * On Linux and macOS, whose environment is kept in the process's own memory, each call makes a new list of the
 * variables, and the one before is kept, since another thread may be reading it, so a program that sets variables in a
 * loop keeps every list it made.
 *
 * @param name The variable's name, matched exactly (on Windows, ignoring case).
 * @param value Its value, UTF-8 without a 0 byte; "" sets it, empty.
 * @return Null once it's set; otherwise why not: InvalidName for a name that isn't one (is_environment_name),
 *     InvalidPath for a value holding a 0 byte, OutOfMemory, Unsupported where there's no environment (SlopOS, or no
 *     system), or the system's error.
 */
set_environment :: fn(name : string, value : string) -> OsError? {
    if !is_environment_name(name) {
        return OsError.InvalidName
    }
    for character in value {
        if character == cast[char](0) {
            return OsError.InvalidPath
        }
    }
    return system_set_environment(name, value, true)
}

/**
 * Remove an environment variable from this process and the programs it starts after.
 *
 * @param name The variable's name; one that isn't set is fine.
 * @return Null once it isn't set; otherwise InvalidName, OutOfMemory, Unsupported or the system's error, as
 *     set_environment's.
 */
unset_environment :: fn(name : string) -> OsError? {
    if !is_environment_name(name) {
        return OsError.InvalidName
    }
    return system_set_environment(name, "", false)
}

/**
 * List the process's environment variables.
 *
 * @param allocator Where the names, values and array are allocated from.
 * @return Each variable, in the order the system keeps them; on Windows without the =C:-style ones cmd keeps for
 *     each drive's current directory. The caller gives them back with free_environment_list and the same allocator.
 * @error OutOfMemory A name, a value or the array couldn't be allocated; what was allocated is given back.
 * @error Unsupported The target has no environment: SlopOS, or no system.
 * @error Other Anything else the system reported.
 */
list_environment :: fn(allocator := context.allocator) -> Result[EnvironmentVariable[..], OsError] #unrestricted {
    listing : EnvironmentVariable[..]
    push_context environment_context (allocator = allocator) {
        error :: system_list_environment(&listing, allocator)
        if error != null {
            free_environment_list(listing, allocator)
            return .Error(error or_else .Other)
        }
    }
    return .Ok(listing)
}

/**
 * Give back a list from list_environment: its names and values, then the array.
 *
 * @param variables The list; it, and every name and value in it, mustn't be used afterwards.
 * @param allocator The allocator the names and values came from; the array goes back to the one it records.
 * @param location Where it's called from, given to the allocator for its reports.
 */
free_environment_list :: fn(
    variables : EnvironmentVariable[..],
    allocator := context.allocator,
    location := #caller_location
) {
    for variable in variables {
        if variable.name.count > 0 {
            runtime.free_array(string_bytes(variable.name), allocator)
        }
        if variable.value.count > 0 {
            runtime.free_array(string_bytes(variable.value), allocator)
        }
    }
    // The array's own block, to the allocator it took, as free_directory_listing gives a listing's back
    raw :: bit_cast[runtime.ResizableArray](variables)
    if raw.capacity > 0 {
        raw.allocator.function(
            raw.allocator.data,
            0,
            align_of(EnvironmentVariable),
            raw.data,
            raw.capacity * size_of(EnvironmentVariable),
            location
        )
    }
}

/**
 * Add a variable to a list, from its NAME=value text, as list_environment's systems find them.
 *
 * @param listing The list, grown from context.allocator.
 * @param entry The text; one without '=' after its first character is left out.
 * @param allocator Where the name and value are copied to.
 * @return Null, or OutOfMemory.
 */
add_environment_entry :: fn(
    listing : ptr[mut EnvironmentVariable[..]],
    entry : string,
    allocator : runtime.Allocator
) -> OsError? {
    for character, index in entry {
        if character != '=' || index == 0 {
            continue
        }
        if index >= entry.count {
            break
        }
        name, name_error :: copy_string(entry[0..<index], allocator)
        if name_error != null {
            return name_error
        }
        value, value_error :: copy_string(entry[index + 1..<entry.count], allocator)
        if value_error != null {
            runtime.free_array(string_bytes(name), allocator)
            return value_error
        }
        if runtime.array_try_add(listing, EnvironmentVariable.{name = name, value = value}) != null {
            runtime.free_array(string_bytes(name), allocator)
            if value.count > 0 {
                runtime.free_array(string_bytes(value), allocator)
            }
            return OsError.OutOfMemory
        }
        return null
    }
    return null
}
