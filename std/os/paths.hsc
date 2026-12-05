package os

import runtime from "base:runtime"

/*
 * Paths as text: their parts found, joined and normalized without looking at what's there. '/' separates a path's
 * parts everywhere, and on Windows '\\' does too; what these functions add is always '/', which Windows takes as well.
 *
 * A path's root is what's before its first part: "/" on Linux and macOS; on Windows a drive ("C:" or "C:\\"), a lone
 * separator, or a UNC share ("\\\\server\\share\\"). A path with no root, like "notes/a.txt", is relative.
 */

/**
 * Tell whether a character separates a path's parts.
 *
 * @param character Any character.
 * @return Whether it's '/', or on Windows '\\' too.
 */
is_path_separator :: fn(character : char) -> bool {
    return character == '/' || (SEPARATORS_ON_WINDOWS && character == '\\')
}

/**
 * Say how long a path's root is.
 *
 * @param path The path.
 * @return How many characters of it are its root, as this file's header says: 0 for a relative path.
 */
path_root_length :: fn(path : string) -> usize {
    #if SEPARATORS_ON_WINDOWS {
        if path.count >= 2 && path[1] == ':' && is_alpha(path[0]) {
            if path.count >= 3 && is_path_separator(path[2]) {
                return 3
            }
            return 2
        }
        if path.count >= 2 && is_path_separator(path[0]) && is_path_separator(path[1]) {
            // \\server\share\: through the server's name, a separator, the share's name and one more separator
            at : usize = 2
            names : usize = 0
            loop {
                if at >= path.count {
                    return path.count
                }
                if is_path_separator(path[at]) {
                    names += 1
                    if names == 2 {
                        return at + 1
                    }
                }
                at += 1
            }
        }
    }
    if path.count >= 1 && is_path_separator(path[0]) {
        return 1
    }
    return 0
}

/**
 * Tell whether a path is absolute: the same wherever the current directory is.
 *
 * @param path The path; only its text is looked at.
 * @return On Linux, macOS and SlopOS, whether it starts with '/'. On Windows, whether it has a drive and a separator,
 *     like "C:\\", or is a UNC path; "\\a" and "C:a" depend on the current drive or its directory, so they aren't.
 */
path_is_absolute :: fn(path : string) -> bool {
    #if SEPARATORS_ON_WINDOWS {
        root :: path_root_length(path)
        if root >= 3 && path[1] == ':' {
            return true
        }
        return root >= 2 && is_path_separator(path[0]) && is_path_separator(path[1])
    }
    #else {
        return path_root_length(path) > 0
    }
}

/**
 * Find where a path's last part is, separators after it left out.
 *
 * @param path The path.
 * @return start Where the last part starts; the root's end when there's no part.
 * @return end Where it ends, before any separators after it.
 */
last_part :: fn(path : string) -> (start : usize, end : usize) {
    root :: path_root_length(path)
    end := path.count
    loop {
        if end <= root || end > path.count || !is_path_separator(path[end - 1]) {
            break
        }
        end -= 1
    }
    start := end
    loop {
        if start <= root || start > path.count || is_path_separator(path[start - 1]) {
            break
        }
        start -= 1
    }
    return start, end
}

/**
 * Give a path's last part: the name of the file or folder it leads to.
 *
 * @param path The path.
 * @return A view of path: "b.txt" for "a/b.txt", "b" for "a/b/", "" for a root alone or "".
 */
path_file_name :: fn(path : string) -> string {
    start, end :: last_part(path)
    if start > end || end > path.count {
        return ""
    }
    return path[start..<end]
}

/**
 * Give the path of the folder a path's last part is in.
 *
 * @param path The path; ".." in it isn't resolved, so path_normalize it first for that.
 * @return A view of path, its last part and the separators around it left out: "a" for "a/b.txt", "/" for "/a", ""
 *     for "a" (the current folder); a root alone, or "", is its own parent.
 */
path_parent :: fn(path : string) -> string {
    root :: path_root_length(path)
    start, end :: last_part(path)
    at := start
    loop {
        if at <= root || at > path.count || !is_path_separator(path[at - 1]) {
            break
        }
        at -= 1
    }
    if at > path.count {
        return path
    }
    return path[0..<at]
}

/**
 * Give a path's extension: its last part from its last '.'.
 *
 * @param path The path.
 * @return A view of path: ".gz" for "a.tar.gz", "." for "a.", and "" when the last part has no '.' but at its start,
 *     like ".profile".
 */
path_extension :: fn(path : string) -> string {
    name :: path_file_name(path)
    at := name.count
    loop {
        if at <= 1 || at > name.count {
            return ""
        }
        at -= 1
        if name[at] == '.' {
            return name[at..<name.count]
        }
    }
}

/**
 * Give a path's last part without its extension.
 *
 * @param path The path.
 * @return A view of path: "a.tar" for "dir/a.tar.gz", ".profile" for ".profile".
 */
path_stem :: fn(path : string) -> string {
    name :: path_file_name(path)
    extension :: path_extension(path)
    if extension.count > name.count {
        return name
    }
    return name[0..<name.count - extension.count]
}

/**
 * Join paths into one, with one separator between each and the next.
 *
 *     os.path_join("assets", "fonts/", "/mono.ttf")    // assets/fonts/mono.ttf
 *
 * @param parts The paths, in order. Empty ones are left out. Separators at the end of one and the start of the next
 *     become one '/', so a part after the first is taken as beneath the ones before even when it starts with a
 *     separator or is absolute; nothing else is changed, so ".." stays (path_normalize resolves it).
 * @param allocator Where the result is allocated from.
 * @return The joined path, in a new string from allocator that the caller owns and gives back with
 *     strings.free_string; "", owning nothing, when every part is empty.
 * @error OutOfMemory The result couldn't be allocated.
 */
path_join :: fn(parts : string..., allocator := context.allocator) -> Result[string, OsError] #unrestricted {
    // A separator goes between parts, but not after a root that ends in one, like "/"
    count : usize = 0
    after_separator := false
    for part in parts {
        start, end :: join_span(part, count == 0)
        if end > start && end <= part.count {
            if count > 0 && !after_separator {
                count += 1
            }
            count += end - start
            after_separator = is_path_separator(part[end - 1])
        }
    }
    if count == 0 {
        return .Ok("")
    }
    joined, error :: runtime.new_array(u8, count, allocator)
    if error != null {
        return .Error(.OutOfMemory)
    }
    written : usize = 0
    for part in parts {
        start, end :: join_span(part, written == 0)
        if end <= start {
            continue
        }
        if written > 0 && written < joined.count && !is_path_separator(cast[char](joined[written - 1])) {
            joined[written] = cast[u8]('/')
            written += 1
        }
        for index in start..<end {
            if written < joined.count && index < part.count {
                joined[written] = cast[u8](part[index])
                written += 1
            }
        }
    }
    return .Ok(string_of_bytes(joined))
}

/**
 * Find what of a part path_join keeps: the part without separators at its end (its root's kept), and without those at
 * its start unless it's first.
 *
 * @param part One of path_join's parts.
 * @param first Whether nothing's been joined before it.
 * @return start Where what's kept starts.
 * @return end Where it ends.
 */
join_span :: fn(part : string, first : bool) -> (start : usize, end : usize) {
    start : usize = 0
    root : usize = 0
    if first {
        root = path_root_length(part)
    }
    else {
        loop {
            if start >= part.count || !is_path_separator(part[start]) {
                break
            }
            start += 1
        }
        root = start
    }
    end := part.count
    loop {
        if end <= root || end > part.count || !is_path_separator(part[end - 1]) {
            break
        }
        end -= 1
    }
    return start, end
}

/**
 * Normalize a path's text, as Go's path.Clean does: each run of separators becomes one '/', "." parts go, and each
 * ".." takes away the part before it.
 *
 * Only the text is looked at, so a ".." after a symbolic link may lead somewhere else than the normalized path does.
 *
 *     os.path_normalize("a/./b/../c//")    // a/c
 *     os.path_normalize("/../a")           // /a
 *     os.path_normalize("../a/..")         // ..
 *
 * @param path The path.
 * @param allocator Where the result is allocated from.
 * @return The path normalized, in a new string from allocator that the caller owns and gives back with
 *     strings.free_string: its root kept with its separators made '/' (so "C:\\" is "C:/"); no separator at the end
 *     but the root's; ".." at the start of a relative path kept, and at a root dropped; "." when nothing is left.
 * @error OutOfMemory The result couldn't be allocated.
 */
path_normalize :: fn(path : string, allocator := context.allocator) -> Result[string, OsError] #unrestricted {
    root :: path_root_length(path)
    // The result is never longer than the path, or "." for an empty one
    buffer, error :: runtime.new_array(u8, path.count + 1, allocator)
    if error != null {
        return .Error(.OutOfMemory)
    }
    defer runtime.free_array(buffer, allocator)
    out : usize = 0
    for index in 0..<root {
        if index < path.count && out < buffer.count {
            buffer[out] = if is_path_separator(path[index]) { cast[u8]('/') } else { cast[u8](path[index]) }
            out += 1
        }
    }
    rooted :: root > 0 && is_path_separator(path[root - 1])
    // Where a ".." can't take away any more: after the root, or after the ".."s kept at the start
    floor := out
    at := root
    loop {
        if at >= path.count {
            break
        }
        next := at
        loop {
            if next >= path.count || is_path_separator(path[next]) {
                break
            }
            next += 1
        }
        part :: path[at..<next]
        at = next + 1
        if part.count == 0 || part == "." {
            continue
        }
        if part == ".." {
            if out > floor {
                // Back to the separator before the last part, or to the floor
                back := out - 1
                loop {
                    if back <= floor || back >= buffer.count || buffer[back] == cast[u8]('/') {
                        break
                    }
                    back -= 1
                }
                out = back
                continue
            }
            if rooted {
                continue
            }
        }
        if out > root && out < buffer.count {
            buffer[out] = cast[u8]('/')
            out += 1
        }
        for character in part {
            if out < buffer.count {
                buffer[out] = cast[u8](character)
                out += 1
            }
        }
        if part == ".." {
            floor = out
        }
    }
    if out == 0 && buffer.count > 0 {
        buffer[0] = cast[u8]('.')
        out = 1
    }
    if out > buffer.count {
        return .Error(.OutOfMemory)
    }
    copy, copy_error :: copy_string(string_of_bytes(buffer[0..<out]), allocator)
    if copy_error != null {
        return .Error(.OutOfMemory)
    }
    return .Ok(copy)
}

/**
 * Make a folder at path, and every folder on the way to it that isn't there.
 *
 * @param path The folder's path, as open takes it.
 * @return Null when a folder is at path afterwards, made or there already; otherwise why not: NotADirectory when a
 *     file is at path or on the way to it, and make_directory's errors. Folders made before a failure are left.
 */
make_directories :: fn(path : string) -> OsError? {
    root :: path_root_length(path)
    for index in root..<path.count + 1 {
        if index < path.count && !is_path_separator(path[index]) {
            continue
        }
        // Not the root alone, nor an empty part between separators
        if index <= root || index > path.count || is_path_separator(path[index - 1]) {
            continue
        }
        folder :: path[0..<index]
        kind :: path_kind(folder)
        if kind == .DIRECTORY {
            continue
        }
        if kind == .FILE {
            return OsError.NotADirectory
        }
        error :: make_directory(folder)
        if error != null && !is_directory(folder) {
            return error
        }
    }
    if path.count == 0 {
        return OsError.NotFound
    }
    return null
}

/**
 * List everything beneath the folder at path, all the way down: each entry, then what's in it when it's a folder.
 *
 * Folders are listed through the links in them, like list_directory's is_directory, so a link to a folder above can
 * lead round in a circle; max_depth ends that.
 *
 * @param path The folder's path, as open takes it.
 * @param max_depth How many folders deep it goes: 1 lists only what's in path, as list_directory does.
 * @param allocator Where the names and the array are allocated from.
 * @return The entries, each name its path beneath path, parts separated by '/', like "fonts/mono.ttf"; in the order
 *     the system gives them in each folder, a folder's own entry before what's in it. The caller gives them back with
 *     free_directory_listing and the same allocator.
 * @error NotFound Nothing is at path, or a folder beneath it went while it was listed.
 * @error NotADirectory The path is a file.
 * @error AccessDenied The system doesn't allow listing path or a folder beneath it.
 * @error InvalidPath A path is too long or holds a 0 byte.
 * @error OutOfMemory A name or the array couldn't be allocated; what was listed is given back.
 * @error Unsupported The target has no file system.
 * @error Other Anything else the system reported.
 */
list_directory_tree :: fn(
    path : string,
    max_depth : usize = 64,
    allocator := context.allocator
) -> Result[DirectoryEntry[..], OsError] #unrestricted {
    listing : DirectoryEntry[..]
    push_context tree_context (allocator = allocator) {
        error :: list_tree_into(path, "", max_depth, &listing, allocator)
        match error {
            case Some(failure) => {
                free_directory_listing(listing, allocator)
                return .Error(failure)
            }
            case None => {}
        }
    }
    return .Ok(listing)
}

/**
 * Add what's in one folder to list_directory_tree's listing, and what's beneath each folder in it.
 *
 * @param path The top folder's path.
 * @param beneath This folder's path beneath it, "" for the top.
 * @param depth How many more folders deep to go, 1 or more.
 * @param listing The listing, grown from context.allocator.
 * @param allocator Where names are allocated from.
 * @return Null, or the first error.
 */
list_tree_into :: fn(
    path : string,
    beneath : string,
    depth : usize,
    listing : ptr[mut DirectoryEntry[..]],
    allocator : runtime.Allocator
) -> OsError? {
    folder := path
    if beneath.count > 0 {
        match path_join(path, beneath, allocator = allocator) {
            case Ok(joined) => folder = joined
            case Error(error) => return error
        }
    }
    defer {
        if beneath.count > 0 && folder.count > 0 {
            runtime.free_array(string_bytes(folder), allocator)
        }
    }
    entries : DirectoryEntry[..]
    match list_directory(folder, allocator) {
        case Ok(listed) => entries = listed
        case Error(error) => return error
    }
    defer free_directory_listing(entries, allocator)
    for entry in entries {
        name : string = ""
        match path_join(beneath, entry.name, allocator = allocator) {
            case Ok(joined) => name = joined
            case Error(error) => return error
        }
        if runtime.array_try_add(listing, DirectoryEntry.{name = name, is_directory = entry.is_directory}) != null {
            runtime.free_array(string_bytes(name), allocator)
            return OsError.OutOfMemory
        }
        if entry.is_directory && depth > 1 {
            error :: list_tree_into(path, name, depth - 1, listing, allocator)
            if error != null {
                return error
            }
        }
    }
    return null
}

/** How many bytes copy_file moves at a time. */
COPY_BUFFER_SIZE :: 16384

/**
 * Copy the file at from to the path to, replacing a file that's there.
 *
 * Only the bytes are copied: not its permissions, times or other attributes.
 *
 * @param from The file copied: its path, as open takes it.
 * @param to The copy's path, whose folder has to be there already.
 * @return Null if every byte was copied; otherwise why not, as open, read or write gives it. A failure while writing
 *     leaves to holding part of the file.
 */
copy_file :: fn(from : string, to : string) -> OsError? {
    source := File.{}
    match open(from, .READ) {
        case Ok(file) => source = file
        case Error(error) => return error
    }
    defer close(source)
    target := File.{}
    match open(to, .WRITE) {
        case Ok(file) => target = file
        case Error(error) => return error
    }
    defer close(target)
    buffer : u8[COPY_BUFFER_SIZE]
    loop {
        count : usize = 0
        match read(source, buffer[0..<COPY_BUFFER_SIZE]) {
            case Ok(read_count) => count = read_count
            case Error(error) => return error
        }
        if count == 0 || count > COPY_BUFFER_SIZE {
            return null
        }
        error :: write(target, string_of_bytes(buffer[0..<count]))
        if error != null {
            return error
        }
    }
}
