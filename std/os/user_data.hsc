package os

import runtime from "base:runtime"

/**
 * Get the folder where programs keep the user's data: saves, settings, anything worth keeping between runs that isn't
 * the user's own document. A program makes a folder of its own in it, named for itself.
 *
 * @param allocator Where the path is allocated from.
 * @return The folder's path: on Windows LOCALAPPDATA's, which stays on this machine; on macOS Library/Application
 *     Support in HOME; on Linux XDG_DATA_HOME when it's an absolute path, else .local/share in HOME. A new string from
 *     allocator that the caller owns and gives back with strings.free_string. It isn't checked to be there, and on
 *     Linux may well not be yet: make_directories makes it with the program's own.
 * @error NotFound The variable it comes from isn't set, or is empty or a relative path, as for a service with no home.
 * @error OutOfMemory The path couldn't be allocated.
 * @error Unsupported The target has no such folder: one whose programs have paths only beneath the folders they were
 *     given, or with no file system.
 */
user_data_directory :: fn(allocator := context.allocator) -> Result[string, OsError] #unrestricted {
    #if OS == .Windows {
        return folder_from_environment("LOCALAPPDATA", allocator)
    }
    #else_if OS == .Mac {
        return folder_in_home("Library/Application Support", allocator)
    }
    #else_if OS == .Linux {
        // SPEC: XDG Base Directory Specification, "Environment variables": XDG_DATA_HOME, ignored if it's relative
        match folder_from_environment("XDG_DATA_HOME", allocator) {
            case Ok(folder) => return .Ok(folder)
            case Error(error) => {
                if error != .NotFound {
                    return .Error(error)
                }
            }
        }
        return folder_in_home(".local/share", allocator)
    }
    #else {
        return .Error(.Unsupported)
    }
}

/** An environment variable that's an absolute path; NotFound if it isn't one, or isn't set. */
folder_from_environment :: fn(name : string, allocator : runtime.Allocator) -> Result[string, OsError] #unrestricted {
    folder :: get_environment(name, allocator)?
    if !path_is_absolute(folder) {
        runtime.free_array(string_bytes(folder), allocator)
        return .Error(.NotFound)
    }
    return .Ok(folder)
}

/** The path of a folder in the user's home, HOME's. */
folder_in_home :: fn(path : string, allocator : runtime.Allocator) -> Result[string, OsError] #unrestricted {
    home :: folder_from_environment("HOME", allocator)?
    defer runtime.free_array(string_bytes(home), allocator)
    return path_join(home, path, allocator = allocator)
}
