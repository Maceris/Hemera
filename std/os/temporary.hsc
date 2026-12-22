package os

import runtime from "base:runtime"

/**
 * Get the folder for temporary files.
 *
 * @param allocator Where the path is allocated from.
 * @return The folder's path, without a separator at its end (but a root's): on Windows GetTempPathW's, from TMP,
 *     TEMP or USERPROFILE; on Linux and macOS TMPDIR when it's set and not empty, else /tmp. A new string from
 *     allocator that the caller owns and gives back with strings.free_string. It isn't checked to be there.
 * @error OutOfMemory The path couldn't be allocated.
 * @error Unsupported The target has no such folder: one whose programs have paths only beneath the folders they were
 *     given, or with no file system.
 * @error Other Anything else the system reported.
 */
temporary_directory :: fn(allocator := context.allocator) -> Result[string, OsError] #unrestricted {
    path, error :: system_temporary_directory(allocator)
    return as_result(path, error)
}

/** A file make_temporary_file made: open, and where it is. */
TemporaryFile :: struct {
    /** The file, open for reading and writing. */
    file : File,
    /** Its path, from the allocator make_temporary_file was given. */
    path : string,
}

/** How many names make_temporary_file and make_temporary_directory try before giving up. */
TEMPORARY_TRIES :: 16

/**
 * Make a new file with a name no other file has, opened for reading and writing.
 *
 * Its name is prefix, a '-' and 16 hex digits from context.random, made with CREATE_NEW, so it's never a file that was
 * there, even one another program made with the same name at the same time.
 *
 * @param prefix What its name starts with, before the '-'; it has to be a name, not a path.
 * @param folder Where it's made: temporary_directory's folder when empty, the default.
 * @param allocator Where the path is allocated from, and the folder's while it's looked up.
 * @return The file and its path, which the caller gives back with remove_temporary_file, or closes, deletes and frees
 *     itself to keep the file.
 * @error AlreadyExists TEMPORARY_TRIES names were all taken, which only happens when the random numbers aren't.
 * @error InvalidPath prefix holds a separator.
 * @error OutOfMemory The path couldn't be allocated.
 * @error NotFound The folder isn't there.
 * @error AccessDenied The folder can't be written to.
 * @error Unsupported The target has no folder for temporary files and none was given, or no file system.
 * @error Other Anything else the system reported.
 */
make_temporary_file :: fn(
    prefix := "hemera",
    folder := "",
    allocator := context.allocator
) -> Result[TemporaryFile, OsError] #unrestricted {
    for character in prefix {
        if is_path_separator(character) {
            return .Error(.InvalidPath)
        }
    }
    for try in 0..<TEMPORARY_TRIES {
        path := ""
        match temporary_name(prefix, folder, allocator) {
            case Ok(made) => path = made
            case Error(error) => return .Error(error)
        }
        match open(path, .CREATE_NEW) {
            case Ok(file) => return .Ok(TemporaryFile.{file = file, path = path})
            case Error(error) => {
                runtime.free_array(string_bytes(path), allocator)
                if error != .AlreadyExists {
                    return .Error(error)
                }
            }
        }
    }
    return .Error(.AlreadyExists)
}

/**
 * Close a temporary file, delete it, and give its path back.
 *
 * @param temporary The file, from make_temporary_file; neither its file nor its path can be used afterwards.
 * @param allocator The allocator its path came from.
 * @return Null when it was deleted; otherwise delete_file's error, the file closed and the path given back all the
 *     same.
 */
remove_temporary_file :: fn(temporary : TemporaryFile, allocator := context.allocator) -> OsError? {
    close(temporary.file)
    error :: delete_file(temporary.path)
    if temporary.path.count > 0 {
        runtime.free_array(string_bytes(temporary.path), allocator)
    }
    return error
}

/**
 * Make a new, empty folder with a name nothing else has, as make_temporary_file makes a file.
 *
 * @param prefix What its name starts with, before the '-' and 16 hex digits; it has to be a name, not a path.
 * @param folder Where it's made: temporary_directory's folder when empty, the default.
 * @param allocator Where the path is allocated from.
 * @return The folder's path, a new string from allocator that the caller owns and gives back with
 *     strings.free_string. The folder is the caller's to remove.
 * @error AlreadyExists TEMPORARY_TRIES names were all taken.
 * @error InvalidPath prefix holds a separator.
 * @error OutOfMemory The path couldn't be allocated.
 * @error NotFound The folder it'd be made in isn't there.
 * @error AccessDenied That folder can't be written to.
 * @error Unsupported The target has no folder for temporary files and none was given, or no file system.
 * @error Other Anything else the system reported.
 */
make_temporary_directory :: fn(
    prefix := "hemera",
    folder := "",
    allocator := context.allocator
) -> Result[string, OsError] #unrestricted {
    for character in prefix {
        if is_path_separator(character) {
            return .Error(.InvalidPath)
        }
    }
    for try in 0..<TEMPORARY_TRIES {
        path := ""
        match temporary_name(prefix, folder, allocator) {
            case Ok(made) => path = made
            case Error(error) => return .Error(error)
        }
        error :: make_directory(path)
        if error == null {
            return .Ok(path)
        }
        runtime.free_array(string_bytes(path), allocator)
        if error != .AlreadyExists {
            return .Error(error or_else .Other)
        }
    }
    return .Error(.AlreadyExists)
}

/** The hex digits temporary names are written with. */
TEMPORARY_DIGITS :: "0123456789abcdef"

/**
 * Make a path for a temporary file or folder: the folder, then prefix, a '-' and 16 random hex digits.
 *
 * @param prefix The name's start.
 * @param folder The folder, or empty for temporary_directory's.
 * @param allocator Where the path is allocated from.
 * @return The path, which the caller owns; or the error finding the folder or allocating.
 */
temporary_name :: fn(prefix : string, folder : string, allocator : runtime.Allocator) -> Result[string, OsError] {
    where := folder
    owned := false
    if where.count == 0 {
        match temporary_directory(allocator) {
            case Ok(found) => where = found
            case Error(error) => return .Error(error)
        }
        owned = true
    }
    defer {
        if owned && where.count > 0 {
            runtime.free_array(string_bytes(where), allocator)
        }
    }
    random : u8[8]
    context.random.fill(context.random.data, random[0..<8])
    name : u8[16]
    for byte, index in random {
        if index * 2 + 1 < name.count {
            name[index * 2] = cast[u8](TEMPORARY_DIGITS[cast[usize](byte >> 4)])
            name[index * 2 + 1] = cast[u8](TEMPORARY_DIGITS[cast[usize](byte & 0x0f)])
        }
    }
    start := ""
    match path_join(where, prefix, allocator = allocator) {
        case Ok(joined) => start = joined
        case Error(error) => return .Error(error)
    }
    defer {
        if start.count > 0 {
            runtime.free_array(string_bytes(start), allocator)
        }
    }
    // The folder and prefix, a '-', then the digits
    path, error :: runtime.new_array(u8, start.count + 1 + name.count, allocator)
    if error != null {
        return .Error(.OutOfMemory)
    }
    for character, index in start {
        if index < path.count {
            path[index] = cast[u8](character)
        }
    }
    if start.count < path.count {
        path[start.count] = cast[u8]('-')
    }
    for digit, index in name {
        at :: start.count + 1 + index
        if at < path.count {
            path[at] = digit
        }
    }
    return .Ok(string_of_bytes(path))
}
