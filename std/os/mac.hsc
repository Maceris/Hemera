package os

import runtime from "base:runtime"

/*
 * macOS's side of std/os, through libSystem, whose functions are the system's interface there: its system calls
 * aren't stable. Paths are copied with a terminator into a buffer on the stack, PATH_BUFFER_SIZE bytes, so a longer
 * path is InvalidPath. On Apple silicon and Intel Macs.
 *
 * openat and fcntl are variadic in C. Hemera has no variadic foreign functions, and on AArch64 Apple passes a variadic
 * argument on the stack, in the first 8-byte slot, so they're declared there with unused integer parameters filling
 * the eight registers, which puts the variadic argument where the callee reads it. On x86-64 a variadic argument is
 * passed as any other.
 */
#if OS == .Mac && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64) {
    /** libSystem, which every macOS program links: the C library and the system's calls. */
    LIBSYSTEM :: #library("System")

    #if TARGET_ARCH == .arm64 {
        /**
         * Open a file relative to a directory, openat(2), with mode where Apple's AArch64 convention puts a variadic
         * argument.
         *
         * @param at The directory's descriptor, or AT_FDCWD.
         * @param path The path, with a 0 after it.
         * @param flags O_ flags.
         * @param unused3 Unused: fills a register.
         * @param unused4 Unused: fills a register.
         * @param unused5 Unused: fills a register.
         * @param unused6 Unused: fills a register.
         * @param unused7 Unused: fills a register.
         * @param mode The permissions of a file O_CREAT makes, less the umask.
         * @return The new descriptor, or -1 with errno set.
         */
        c_openat #foreign(LIBSYSTEM) #link_name("openat") : fn(
            at : i32,
            path : rawptr,
            flags : i32,
            unused3 : u64,
            unused4 : u64,
            unused5 : u64,
            unused6 : u64,
            unused7 : u64,
            mode : u64
        ) -> i32 : ---

        /**
         * Change a descriptor, fcntl(2), with argument where Apple's AArch64 convention puts a variadic argument.
         *
         * @param descriptor The descriptor.
         * @param command What's done, like F_SETFD.
         * @param unused2 Unused: fills a register.
         * @param unused3 Unused: fills a register.
         * @param unused4 Unused: fills a register.
         * @param unused5 Unused: fills a register.
         * @param unused6 Unused: fills a register.
         * @param unused7 Unused: fills a register.
         * @param argument command's argument, like FD_CLOEXEC.
         * @return What command gives, or -1 with errno set.
         */
        c_fcntl #foreign(LIBSYSTEM) #link_name("fcntl") : fn(
            descriptor : i32,
            command : i32,
            unused2 : u64,
            unused3 : u64,
            unused4 : u64,
            unused5 : u64,
            unused6 : u64,
            unused7 : u64,
            argument : u64
        ) -> i32 : ---

        /**
         * Open a file relative to a directory, with openat.
         *
         * @param at The directory's descriptor, or AT_FDCWD.
         * @param path The path, with a 0 after it.
         * @param flags O_ flags.
         * @param mode The permissions of a file O_CREAT makes, less the umask.
         * @return The new descriptor, or -1 with errno set.
         */
        open_call :: fn(at : u64, path : rawptr, flags : u64, mode : u64) -> i32 {
            return c_openat(cast[i32](at), path, cast[i32](flags), 0, 0, 0, 0, 0, mode)
        }

        /**
         * Change a descriptor, with fcntl.
         *
         * @param descriptor The descriptor.
         * @param command What's done, like F_SETFD.
         * @param argument command's argument.
         * @return What command gives, or -1 with errno set.
         */
        fcntl_call :: fn(descriptor : i32, command : i32, argument : u64) -> i32 {
            return c_fcntl(descriptor, command, 0, 0, 0, 0, 0, 0, argument)
        }

        /**
         * Find what's at a path relative to a directory, fstatat(2).
         *
         * @param at The directory's descriptor, or AT_FDCWD.
         * @param path The path, with a 0 after it.
         * @param status Where its struct stat is written.
         * @param flags 0 to follow links.
         * @return 0, or -1 with errno set.
         */
        c_fstatat #foreign(LIBSYSTEM) #link_name("fstatat") : fn(
            at : i32,
            path : rawptr,
            status : ptr[mut Stat],
            flags : i32
        ) -> i32 : ---
        /**
         * Find what an open descriptor is, fstat(2).
         *
         * @param descriptor The descriptor.
         * @param status Where its struct stat is written.
         * @return 0, or -1 with errno set.
         */
        c_fstat #foreign(LIBSYSTEM) #link_name("fstat") : fn(descriptor : i32, status : ptr[mut Stat]) -> i32 : ---
        /**
         * Make a directory stream of an open folder's descriptor, fdopendir(3), which then owns it.
         *
         * @param descriptor The folder's descriptor, which closedir closes.
         * @return The stream, or null with errno set.
         */
        c_fdopendir #foreign(LIBSYSTEM) #link_name("fdopendir") : fn(descriptor : i32) -> rawptr : ---
        /**
         * Read a directory stream's next entry, readdir(3).
         *
         * @param stream The stream.
         * @return Its struct dirent, good until the next readdir on the stream; null at the end, or with errno set.
         */
        c_readdir #foreign(LIBSYSTEM) #link_name("readdir") : fn(stream : rawptr) -> rawptr : ---
    }
    #else {
        /**
         * Open a file relative to a directory, openat(2).
         *
         * @param at The directory's descriptor, or AT_FDCWD.
         * @param path The path, with a 0 after it.
         * @param flags O_ flags.
         * @param mode The permissions of a file O_CREAT makes, less the umask.
         * @return The new descriptor, or -1 with errno set.
         */
        c_openat #foreign(LIBSYSTEM) #link_name("openat") : fn(
            at : i32,
            path : rawptr,
            flags : i32,
            mode : u32
        ) -> i32 : ---

        /**
         * Change a descriptor, fcntl(2).
         *
         * @param descriptor The descriptor.
         * @param command What's done, like F_SETFD.
         * @param argument command's argument, like FD_CLOEXEC.
         * @return What command gives, or -1 with errno set.
         */
        c_fcntl #foreign(LIBSYSTEM) #link_name("fcntl") : fn(
            descriptor : i32,
            command : i32,
            argument : u64
        ) -> i32 : ---

        /**
         * Open a file relative to a directory, with openat.
         *
         * @param at The directory's descriptor, or AT_FDCWD.
         * @param path The path, with a 0 after it.
         * @param flags O_ flags.
         * @param mode The permissions of a file O_CREAT makes, less the umask.
         * @return The new descriptor, or -1 with errno set.
         */
        open_call :: fn(at : u64, path : rawptr, flags : u64, mode : u64) -> i32 {
            return c_openat(cast[i32](at), path, cast[i32](flags), cast[u32](mode))
        }

        /**
         * Change a descriptor, with fcntl.
         *
         * @param descriptor The descriptor.
         * @param command What's done, like F_SETFD.
         * @param argument command's argument.
         * @return What command gives, or -1 with errno set.
         */
        fcntl_call :: fn(descriptor : i32, command : i32, argument : u64) -> i32 {
            return c_fcntl(descriptor, command, argument)
        }

        // Intel Macs' functions with the 64-bit inode struct stat and struct dirent, which Apple silicon's have alone
        /**
         * Find what's at a path relative to a directory, fstatat(2).
         *
         * @param at The directory's descriptor, or AT_FDCWD.
         * @param path The path, with a 0 after it.
         * @param status Where its struct stat is written.
         * @param flags 0 to follow links.
         * @return 0, or -1 with errno set.
         */
        c_fstatat #foreign(LIBSYSTEM) #link_name("fstatat$INODE64") : fn(
            at : i32,
            path : rawptr,
            status : ptr[mut Stat],
            flags : i32
        ) -> i32 : ---
        /**
         * Find what an open descriptor is, fstat(2).
         *
         * @param descriptor The descriptor.
         * @param status Where its struct stat is written.
         * @return 0, or -1 with errno set.
         */
        c_fstat #foreign(LIBSYSTEM) #link_name("fstat$INODE64") : fn(
            descriptor : i32,
            status : ptr[mut Stat]
        ) -> i32 : ---
        /**
         * Make a directory stream of an open folder's descriptor, fdopendir(3), which then owns it.
         *
         * @param descriptor The folder's descriptor, which closedir closes.
         * @return The stream, or null with errno set.
         */
        c_fdopendir #foreign(LIBSYSTEM) #link_name("fdopendir$INODE64") : fn(descriptor : i32) -> rawptr : ---
        /**
         * Read a directory stream's next entry, readdir(3).
         *
         * @param stream The stream.
         * @return Its struct dirent, good until the next readdir on the stream; null at the end, or with errno set.
         */
        c_readdir #foreign(LIBSYSTEM) #link_name("readdir$INODE64") : fn(stream : rawptr) -> rawptr : ---
    }

    /**
     * The calling thread's errno, libSystem's __error.
     *
     * @return Where the thread's errno is, valid as long as the thread is.
     */
    errno_location #foreign(LIBSYSTEM) #link_name("__error") : fn() -> ptr[mut i32] : ---
    /**
     * Close a descriptor, close(2).
     *
     * @param descriptor The descriptor.
     * @return 0, or -1 with errno set.
     */
    c_close #foreign(LIBSYSTEM) #link_name("close") : fn(descriptor : i32) -> i32 : ---
    /**
     * Read from a descriptor, read(2).
     *
     * @param descriptor The descriptor.
     * @param bytes Where the bytes go.
     * @param count How many at most.
     * @return How many were read, 0 at the end; or -1 with errno set.
     */
    c_read #foreign(LIBSYSTEM) #link_name("read") : fn(descriptor : i32, bytes : rawptr, count : usize) -> i64 : ---
    /**
     * Write to a descriptor, write(2).
     *
     * @param descriptor The descriptor.
     * @param bytes The bytes, only read.
     * @param count How many.
     * @return How many were written; or -1 with errno set.
     */
    c_write #foreign(LIBSYSTEM) #link_name("write") : fn(descriptor : i32, bytes : rawptr, count : usize) -> i64 : ---
    /**
     * Remove what's at a path relative to a directory, unlinkat(2).
     *
     * @param at The directory's descriptor, or AT_FDCWD.
     * @param path The path, with a 0 after it.
     * @param flags 0, or AT_REMOVEDIR for an empty folder.
     * @return 0, or -1 with errno set.
     */
    c_unlinkat #foreign(LIBSYSTEM) #link_name("unlinkat") : fn(at : i32, path : rawptr, flags : i32) -> i32 : ---
    /**
     * Move a file or folder, renameat(2).
     *
     * @param from_at The descriptor from starts from, or AT_FDCWD.
     * @param from What's moved, with a 0 after it.
     * @param to_at The descriptor to starts from, or AT_FDCWD.
     * @param to Its new path, with a 0 after it.
     * @return 0, or -1 with errno set.
     */
    c_renameat #foreign(LIBSYSTEM) #link_name("renameat") : fn(
        from_at : i32,
        from : rawptr,
        to_at : i32,
        to : rawptr
    ) -> i32 : ---
    /**
     * Make a folder, mkdirat(2).
     *
     * @param at The directory's descriptor, or AT_FDCWD.
     * @param path The new folder's path, with a 0 after it.
     * @param mode Its permissions, less the umask.
     * @return 0, or -1 with errno set.
     */
    c_mkdirat #foreign(LIBSYSTEM) #link_name("mkdirat") : fn(at : i32, path : rawptr, mode : u32) -> i32 : ---
    /**
     * Close a directory stream and the descriptor it owns, closedir(3).
     *
     * @param stream The stream.
     * @return 0, or -1 with errno set.
     */
    c_closedir #foreign(LIBSYSTEM) #link_name("closedir") : fn(stream : rawptr) -> i32 : ---
    /**
     * Give the current directory's path, getcwd(3).
     *
     * @param buffer Where the path and its 0 go.
     * @param size buffer's size in bytes.
     * @return buffer, or null with errno set: ERANGE when it doesn't fit.
     */
    c_getcwd #foreign(LIBSYSTEM) #link_name("getcwd") : fn(buffer : rawptr, size : usize) -> rawptr : ---
    /**
     * Change the process's current directory, chdir(2).
     *
     * @param path The new one, with a 0 after it.
     * @return 0, or -1 with errno set.
     */
    c_chdir #foreign(LIBSYSTEM) #link_name("chdir") : fn(path : rawptr) -> i32 : ---

    /** The directory openat and the other *at calls are given for a relative path to start from the current one: -2. */
    AT_FDCWD : u64 : 0xffff_ffff_ffff_fffe
    /** The unlinkat flag to remove a folder, which has to be empty, rather than a file. */
    AT_REMOVEDIR : i32 : 0x80

    /** The openat flag to open only for reading. */
    O_RDONLY : u64 : 0
    /** The openat flag to open only for writing. */
    O_WRONLY : u64 : 1
    /** The openat flag to open for reading and writing. */
    O_RDWR : u64 : 2
    /** The openat flag for every write to go at the file's end. */
    O_APPEND : u64 : 0x8
    /** The openat flag to make the file if it isn't there. */
    O_CREAT : u64 : 0x200
    /** The openat flag to empty a file that's there. */
    O_TRUNC : u64 : 0x400
    /** The openat flag that, with O_CREAT, fails with EEXIST when anything is at the path. */
    O_EXCL : u64 : 0x800
    /** The openat flag that fails with ENOTDIR unless the path is a folder. */
    O_DIRECTORY : u64 : 0x100000
    /** The openat flag for the descriptor to be closed in a program execve starts, not inherited. */
    O_CLOEXEC : u64 : 0x1000000

    /**
     * The size in bytes of the stack buffer a path is copied into: macOS's PATH_MAX of 1024 bytes and the terminator,
     * so a path of more than 1024 bytes is InvalidPath before the system sees it.
     */
    PATH_BUFFER_SIZE :: 1025

    /**
     * The C struct stat, with 64-bit inodes, 144 bytes: st_mode the third and fourth bytes of the first word's upper
     * half, st_mtimespec the seventh and eighth words, st_size the thirteenth.
     */
    Stat :: struct {
        /** The structure's bytes, as 18 words, which fstat and fstatat fill in. */
        words : u64[18],
    }
    #assert size_of(Stat) == 144
    /** The bits of st_mode that say what kind of thing it is. */
    S_IFMT : u32 : 0xf000
    /** What st_mode & S_IFMT is for a folder. */
    S_IFDIR : u32 : 0x4000
    /** Which of Stat's words holds st_size. */
    STAT_SIZE_WORD :: 12
    /** Which holds st_mtimespec's seconds; the next its nanoseconds. */
    STAT_MODIFIED_WORD :: 6

    /**
     * Give a struct stat's st_mode.
     *
     * @param status What fstat or fstatat filled in.
     * @return Its st_mode, 16 bits.
     */
    mode_of :: fn(status : ptr[Stat]) -> u32 {
        return cast[u32]((status.words[0] >> 32) & 0xffff)
    }

    /**
     * Translate the calling thread's errno, after a call failed, into an OsError.
     *
     * ENOENT is NotFound; EPERM, EACCES and EROFS AccessDenied; EEXIST AlreadyExists; ENOTDIR NotADirectory; EISDIR
     * IsADirectory; ENOTEMPTY DirectoryNotEmpty; EINVAL, ENAMETOOLONG and ELOOP InvalidPath; ENOMEM OutOfMemory; and
     * anything else, like ENOSPC, EIO, EXDEV or EBADF, Other.
     *
     * @return The OsError a caller sees.
     */
    errno_error :: fn() -> OsError {
        errno :: errno_location()^
        if errno == 2 {
            return .NotFound
        }
        if errno == 1 || errno == 13 || errno == 30 {
            return .AccessDenied
        }
        if errno == 17 {
            return .AlreadyExists
        }
        if errno == 20 {
            return .NotADirectory
        }
        if errno == 21 {
            return .IsADirectory
        }
        if errno == 66 {
            return .DirectoryNotEmpty
        }
        if errno == 22 || errno == 63 || errno == 62 {
            return .InvalidPath
        }
        if errno == 12 {
            return .OutOfMemory
        }
        return .Other
    }

    /**
     * Open a file, relative to the current directory unless its path is absolute.
     *
     * @param path The file's path, relative to the current directory unless it's absolute; links in it are followed.
     *     Over 1024 bytes, or holding a 0 byte, it isn't tried, and the error is InvalidPath.
     * @param mode How it's opened, as open_at takes it.
     * @return file The open file, a descriptor the caller closes with system_close; the zero File on failure.
     * @return error As open_at's.
     */
    system_open :: fn(path : string, mode : OpenMode) -> (file : File, error : OsError?) {
        return open_at(AT_FDCWD, path, mode)
    }

    /**
     * Open a file relative to a directory, with openat, as system_open opens it.
     *
     * READ opens for reading; WRITE for writing, made if it isn't there and emptied if it is; APPEND for writing at
     * the end, made if it isn't there; READ_WRITE for both, not made; CREATE_NEW for both, made, and EEXIST if
     * anything is there. A file that's made gets 0666, less the process's umask. The descriptor isn't inherited by
     * programs run_process starts.
     *
     * @param at The directory's descriptor, or AT_FDCWD for the current directory; only used, not closed.
     * @param path The file's path, relative to at unless it's absolute; links in it are followed.
     * @param mode How it's opened.
     * @return file The open file, whose handle is the descriptor, which the caller closes; the zero File on failure.
     * @return error InvalidPath for a path over 1024 bytes or holding a 0 byte; otherwise openat's error
     *     (errno_error), like NotFound, AccessDenied or IsADirectory (a folder opened to write); or null.
     */
    open_at :: fn(at : u64, path : string, mode : OpenMode) -> (file : File, error : OsError?) {
        buffer : u8[PATH_BUFFER_SIZE]
        if !terminated(path, buffer) {
            return File.{0}, OsError.InvalidPath
        }
        flags := O_RDONLY
        if mode == .WRITE {
            flags = O_WRONLY | O_CREAT | O_TRUNC
        }
        else if mode == .APPEND {
            flags = O_WRONLY | O_CREAT | O_APPEND
        }
        else if mode == .READ_WRITE {
            flags = O_RDWR
        }
        else if mode == .CREATE_NEW {
            flags = O_RDWR | O_CREAT | O_EXCL
        }
        // 0666, rw-rw-rw-, less the process's umask
        result :: open_call(at, cast[rawptr](&buffer[0]), flags | O_CLOEXEC, 438)
        if result < 0 {
            return File.{0}, errno_error()
        }
        return File.{cast[u64](result)}, null
    }

    /**
     * Open a file beneath a directory, as open_at opens it.
     *
     * @param directory The open directory, which stays the caller's.
     * @param path The file's path, relative to directory; files.hsc has checked it's beneath it.
     * @param mode How it's opened.
     * @return file The open file, which the caller closes with system_close; the zero File on failure.
     * @return error As open_at's.
     */
    system_open_in :: fn(directory : Directory, path : string, mode : OpenMode) -> (file : File, error : OsError?) {
        return open_at(directory.handle, path, mode)
    }

    /**
     * Open a directory as a descriptor of its own, which reads nothing: what the *at calls start from.
     *
     * @param at The descriptor of the directory path starts from, or AT_FDCWD; only used, not closed.
     * @param path The directory's path, relative to at unless it's absolute.
     * @return directory The open directory, whose handle is the descriptor, which the caller closes with
     *     system_close_directory; the zero Directory on failure.
     * @return error InvalidPath for a path over 1024 bytes or holding a 0 byte; NotADirectory for a file; otherwise
     *     openat's error (errno_error), like NotFound or AccessDenied; or null.
     */
    open_directory_at :: fn(at : u64, path : string) -> (directory : Directory, error : OsError?) {
        buffer : u8[PATH_BUFFER_SIZE]
        if !terminated(path, buffer) {
            return Directory.{0}, OsError.InvalidPath
        }
        result :: open_call(at, cast[rawptr](&buffer[0]), O_RDONLY | O_DIRECTORY | O_CLOEXEC, 0)
        if result < 0 {
            return Directory.{0}, errno_error()
        }
        return Directory.{cast[u64](result)}, null
    }

    /**
     * Open a directory, relative to the current directory unless its path is absolute.
     *
     * @param path The directory's path, relative to the current directory unless it's absolute. Over 1024 bytes, or
     *     holding a 0 byte, it isn't tried, and the error is InvalidPath; a file's gives NotADirectory.
     * @return directory The open directory, which the caller closes; the zero Directory on failure.
     * @return error As open_directory_at's.
     */
    system_open_directory :: fn(path : string) -> (directory : Directory, error : OsError?) {
        return open_directory_at(AT_FDCWD, path)
    }

    /**
     * Open the current directory, as a Directory that stays on that folder even if the current directory changes.
     *
     * @return directory The open directory, which the caller closes; the zero Directory on failure.
     * @return error As open_directory_at's, like NotFound if the current folder was removed.
     */
    system_working_directory :: fn() -> (directory : Directory, error : OsError?) {
        return open_directory_at(AT_FDCWD, ".")
    }

    /**
     * Open a directory beneath a directory.
     *
     * @param directory The open directory path starts from, which stays the caller's.
     * @param path The path beneath it.
     * @return opened The open directory, which the caller closes, apart from directory; the zero Directory on failure.
     * @return error As open_directory_at's.
     */
    system_open_directory_in :: fn(directory : Directory, path : string) -> (opened : Directory, error : OsError?) {
        return open_directory_at(directory.handle, path)
    }

    /**
     * Close a directory's descriptor; a failure is ignored.
     *
     * @param directory The open directory, which isn't good afterwards. The zero Directory, a failed open's, closes
     *     nothing: its handle would be descriptor 0, standard input.
     */
    system_close_directory :: fn(directory : Directory) {
        if directory.handle != 0 {
            _ = c_close(cast[i32](directory.handle))
        }
    }

    /**
     * Close a file's descriptor; a failure is ignored.
     *
     * @param file The open file, which isn't good afterwards. The zero File, a failed open's, closes nothing: its
     *     handle would be descriptor 0, standard input.
     */
    system_close :: fn(file : File) {
        if file.handle != 0 {
            _ = c_close(cast[i32](file.handle))
        }
    }

    /**
     * Read from a file, with one read, tried again when a signal interrupts it.
     *
     * @param file The open file, read from where its offset is, which moves past what's read.
     * @param buffer Where the bytes go; at most its count are read. An empty one reads nothing, without a call.
     * @return count How many bytes were read into buffer's start: 0 at the end, or a pipe whose writers are all
     *     closed; fewer than asked when less was there. 0 on failure.
     * @return error What read failed with (errno_error): IsADirectory for a folder, Other for a descriptor not open
     *     to read (EBADF) or a device error; or null.
     */
    system_read :: fn(file : File, buffer : mut u8[]) -> (count : usize, error : OsError?) {
        if buffer.count == 0 {
            return 0, null
        }
        loop {
            result :: c_read(cast[i32](file.handle), cast[rawptr](buffer.data), buffer.count)
            if result < 0 && cast[u64](errno_location()^) == EINTR {
                continue
            }
            if result < 0 {
                return 0, errno_error()
            }
            return cast[usize](result), null
        }
    }

    /**
     * Write to a file, with one write, tried again when a signal interrupts it.
     *
     * @param file The open file, written where its offset is, or at the end if it was opened to append.
     * @param bytes The bytes to write, only read.
     * @param count How many bytes to write, which may be 0.
     * @return written How many were written, which can be fewer than count, as to a pipe or a full volume; the caller
     *     writes the rest. 0 on failure.
     * @return error What write failed with (errno_error): Other for a full volume, a device error or a descriptor not
     *     open to write; or null.
     */
    system_write :: fn(file : File, bytes : rawptr, count : usize) -> (written : usize, error : OsError?) {
        loop {
            result :: c_write(cast[i32](file.handle), bytes, count)
            if result < 0 && cast[u64](errno_location()^) == EINTR {
                continue
            }
            if result < 0 {
                return 0, errno_error()
            }
            return cast[usize](result), null
        }
    }

    /**
     * Give a file's size, from fstat.
     *
     * @param file A File system_open gave that isn't closed; its offset isn't moved.
     * @return size Its size in bytes as fstat gives st_size: for a pipe or a terminal, usually 0. 0 on failure.
     * @return error What fstat failed with (errno_error), like Other for a descriptor that isn't open; or null.
     */
    system_file_size :: fn(file : File) -> (size : u64, error : OsError?) {
        status : Stat
        if c_fstat(cast[i32](file.handle), &status) != 0 {
            return 0, errno_error()
        }
        return status.words[STAT_SIZE_WORD], null
    }

    /**
     * Delete a file, relative to the current directory unless its path is absolute.
     *
     * @param path The file's path. A link is deleted, not what it points to.
     * @return As unlink_at's; AccessDenied or IsADirectory for a folder.
     */
    system_delete_file :: fn(path : string) -> OsError? {
        return unlink_at(AT_FDCWD, path, 0)
    }

    /**
     * Delete a file beneath a directory.
     *
     * @param directory The open directory, which stays the caller's.
     * @param path The file's path beneath it.
     * @return As unlink_at's; AccessDenied or IsADirectory for a folder.
     */
    system_delete_file_in :: fn(directory : Directory, path : string) -> OsError? {
        return unlink_at(directory.handle, path, 0)
    }

    /**
     * Remove an empty folder beneath a directory.
     *
     * @param directory The open directory, which stays the caller's.
     * @param path The folder's path beneath it.
     * @return As unlink_at's; DirectoryNotEmpty for a folder with something in it, NotADirectory for a file.
     */
    system_remove_directory_in :: fn(directory : Directory, path : string) -> OsError? {
        return unlink_at(directory.handle, path, AT_REMOVEDIR)
    }

    /**
     * Remove what's at a path, with unlinkat.
     *
     * @param at The descriptor of the directory path starts from, or AT_FDCWD; only used, not closed.
     * @param path The path, relative to at unless it's absolute.
     * @param flags 0 to delete a file, or AT_REMOVEDIR to remove an empty folder.
     * @return Null once it's gone; InvalidPath for a path over 1024 bytes or holding a 0 byte; otherwise unlinkat's
     *     error (errno_error), like NotFound or AccessDenied.
     */
    unlink_at :: fn(at : u64, path : string, flags : i32) -> OsError? {
        buffer : u8[PATH_BUFFER_SIZE]
        if !terminated(path, buffer) {
            return OsError.InvalidPath
        }
        if c_unlinkat(cast[i32](at), cast[rawptr](&buffer[0]), flags) != 0 {
            return errno_error()
        }
        return null
    }

    /**
     * Move a file or folder, relative to the current directory unless the paths are absolute.
     *
     * @param from What's moved.
     * @param to Its new path.
     * @return As rename_at's.
     */
    system_rename :: fn(from : string, to : string) -> OsError? {
        return rename_at(AT_FDCWD, from, to)
    }

    /**
     * Move a file or folder beneath a directory.
     *
     * @param directory The open directory both paths start from, which stays the caller's.
     * @param from What's moved, beneath directory.
     * @param to Its new path, beneath directory.
     * @return As rename_at's.
     */
    system_rename_in :: fn(directory : Directory, from : string, to : string) -> OsError? {
        return rename_at(directory.handle, from, to)
    }

    /**
     * Move a file or folder, with renameat, both paths starting from one directory.
     *
     * A file already at to is replaced, in one step; so is an empty folder, when what's moved is a folder.
     *
     * @param at The descriptor of the directory both paths start from, or AT_FDCWD; only used, not closed.
     * @param from What's moved.
     * @param to Its new path, on the same volume.
     * @return Null once it's moved; InvalidPath if either path is over 1024 bytes or holds a 0 byte; otherwise
     *     renameat's error (errno_error), like NotFound, AccessDenied, DirectoryNotEmpty for a folder at to with
     *     something in it, or Other for another volume (EXDEV).
     */
    rename_at :: fn(at : u64, from : string, to : string) -> OsError? {
        source : u8[PATH_BUFFER_SIZE]
        target : u8[PATH_BUFFER_SIZE]
        if !terminated(from, source) || !terminated(to, target) {
            return OsError.InvalidPath
        }
        if c_renameat(cast[i32](at), cast[rawptr](&source[0]), cast[i32](at), cast[rawptr](&target[0])) != 0 {
            return errno_error()
        }
        return null
    }

    /**
     * Find what's at a path, relative to the current directory unless it's absolute.
     *
     * @param path The path, relative to the current directory unless it's absolute; links are followed. One too long
     *     for PATH_BUFFER_SIZE, or holding a 0 byte, gives NOTHING.
     * @return As path_kind_at's.
     */
    system_path_kind :: fn(path : string) -> PathKind {
        return path_kind_at(AT_FDCWD, path)
    }

    /**
     * Find what's at a path beneath a directory.
     *
     * @param directory The open directory, which stays the caller's.
     * @param path The path beneath it.
     * @return As path_kind_at's.
     */
    system_path_kind_in :: fn(directory : Directory, path : string) -> PathKind {
        return path_kind_at(directory.handle, path)
    }

    /**
     * Find what's at a path, following links.
     *
     * @param at The descriptor of the directory path starts from, or AT_FDCWD; only used, not closed.
     * @param path The path, relative to at unless it's absolute.
     * @return DIRECTORY for a folder, FILE for anything else that's there (a device or a pipe too), and NOTHING when
     *     nothing is, the path is too long or holds a 0 byte, it can't be looked at, or a link leads nowhere.
     */
    path_kind_at :: fn(at : u64, path : string) -> PathKind {
        buffer : u8[PATH_BUFFER_SIZE]
        if !terminated(path, buffer) {
            return .NOTHING
        }
        return kind_at(at, cast[rawptr](&buffer[0]))
    }

    /**
     * Make a folder, relative to the current directory unless its path is absolute.
     *
     * @param path The new folder's path; the folder it's in has to exist.
     * @return As make_directory_at's.
     */
    system_make_directory :: fn(path : string) -> OsError? {
        return make_directory_at(AT_FDCWD, path)
    }

    /**
     * Make a folder beneath a directory.
     *
     * @param directory The open directory, which stays the caller's.
     * @param path The new folder's path beneath it; the folder it's in has to exist.
     * @return As make_directory_at's.
     */
    system_make_directory_in :: fn(directory : Directory, path : string) -> OsError? {
        return make_directory_at(directory.handle, path)
    }

    /**
     * Make a folder, with mkdirat, given 0777 less the process's umask.
     *
     * @param at The descriptor of the directory path starts from, or AT_FDCWD; only used, not closed.
     * @param path The new folder's path, relative to at unless it's absolute. Only the last part is made.
     * @return Null once it's made; InvalidPath for a path over 1024 bytes or holding a 0 byte; otherwise mkdirat's
     *     error (errno_error): AlreadyExists if anything is there, NotFound if a folder on the way is missing,
     *     AccessDenied, and so on.
     */
    make_directory_at :: fn(at : u64, path : string) -> OsError? {
        buffer : u8[PATH_BUFFER_SIZE]
        if !terminated(path, buffer) {
            return OsError.InvalidPath
        }
        // 0777, rwxrwxrwx, less the process's umask
        if c_mkdirat(cast[i32](at), cast[rawptr](&buffer[0]), 511) != 0 {
            return errno_error()
        }
        return null
    }

    /**
     * Remove an empty folder, relative to the current directory unless its path is absolute.
     *
     * @param path The path of the folder to remove, relative to the current directory unless it's absolute; the folder
     *     has to be empty. Over 1024 bytes, or holding a 0 byte, it isn't tried.
     * @return As unlink_at's: DirectoryNotEmpty for a folder with something in it, NotADirectory for a file,
     *     NotFound, AccessDenied, and so on.
     */
    system_remove_directory :: fn(path : string) -> OsError? {
        return unlink_at(AT_FDCWD, path, AT_REMOVEDIR)
    }

    // struct dirent, with 64-bit inodes: inode (8), seek offset (8), record length (2), name length (2), type (1), name
    /** Where a struct dirent holds the name's length. */
    DIRENT_NAME_LENGTH :: 18
    /** Where a struct dirent holds the entry's type. */
    DIRENT_TYPE :: 20
    /** Where a struct dirent's name starts, with a 0 after it. */
    DIRENT_NAME :: 21
    /** The type for an entry whose kind the file system doesn't give, which then has to be looked up. */
    DT_UNKNOWN : u8 : 0
    /** The type for a folder. */
    DT_DIR : u8 : 4

    /**
     * List a folder, relative to the current directory unless its path is absolute.
     *
     * @param path The folder's path, relative to the current directory unless it's absolute. Over 1024 bytes, or
     *     holding a 0 byte, it isn't listed, and the error is InvalidPath.
     * @param entries Where the entries are added, after what it holds already.
     * @param allocator Where the entries' names are allocated.
     * @return As list_at's.
     */
    system_list_directory :: fn(
        path : string,
        entries : ptr[mut DirectoryEntry[..]],
        allocator : runtime.Allocator
    ) -> OsError? {
        return list_at(AT_FDCWD, path, entries, allocator)
    }

    /**
     * List a folder beneath a directory, or the directory itself.
     *
     * @param directory The open directory, which stays the caller's.
     * @param path The folder's path beneath it, or "" for the directory itself, opened again for its own listing so
     *     the listing starts at its beginning.
     * @param entries Where the entries are added, after what it holds already.
     * @param allocator Where the entries' names are allocated.
     * @return As list_at's.
     */
    system_list_directory_in :: fn(
        directory : Directory,
        path : string,
        entries : ptr[mut DirectoryEntry[..]],
        allocator : runtime.Allocator
    ) -> OsError? {
        return list_at(directory.handle, if path.count == 0 { "." } else { path }, entries, allocator)
    }

    /**
     * List a folder, with readdir, in the order the file system gives, without "." and "..".
     *
     * Whether each entry is a folder comes from its type; when the file system gives none, it's looked up. A link is
     * never a folder here, even to one.
     *
     * @param at The descriptor of the directory path starts from, or AT_FDCWD; only used, not closed.
     * @param path The folder's path, relative to at unless it's absolute.
     * @param entries Where the entries are added, after what it holds already, grown with the context's allocator. On
     *     failure, those added so far stay, their names the caller's to free.
     * @param allocator Where each entry's name is allocated, which the caller owns.
     * @return Null once every entry is added; InvalidPath for a path over 1024 bytes or holding a 0 byte;
     *     OutOfMemory if a name couldn't be copied; Other for a malformed entry; otherwise openat's, fdopendir's or
     *     readdir's error (errno_error), like NotFound, NotADirectory or AccessDenied.
     */
    list_at :: fn(
        at : u64,
        path : string,
        entries : ptr[mut DirectoryEntry[..]],
        allocator : runtime.Allocator
    ) -> OsError? {
        buffer : u8[PATH_BUFFER_SIZE]
        if !terminated(path, buffer) {
            return OsError.InvalidPath
        }
        opened :: open_call(at, cast[rawptr](&buffer[0]), O_RDONLY | O_DIRECTORY | O_CLOEXEC, 0)
        if opened < 0 {
            return errno_error()
        }
        stream :: c_fdopendir(opened)
        if stream == null {
            error :: errno_error()
            _ = c_close(opened)
            return error
        }
        defer c_closedir(stream)
        loop {
            // readdir leaves errno as it was at the end, and sets it on failure
            errno_location()^ = 0
            record :: c_readdir(stream)
            if record == null {
                if errno_location()^ != 0 {
                    return errno_error()
                }
                break
            }
            length :: cast[usize](cast[ptr[u16]](record + DIRENT_NAME_LENGTH)^)
            name :: runtime.cstring_view(record + DIRENT_NAME, length + 1) or_return OsError.Other
            if (name.count == 1 && name[0] == '.') || (name.count == 2 && name[0] == '.' && name[1] == '.') {
                continue
            }
            copy, error :: copy_string(name, allocator)
            if error != null {
                return error
            }
            kind :: cast[ptr[u8]](record + DIRENT_TYPE)^
            is_folder := kind == DT_DIR
            if kind == DT_UNKNOWN {
                is_folder = kind_at(cast[u64](opened), record + DIRENT_NAME) == .DIRECTORY
            }
            runtime.array_add(entries, DirectoryEntry.{name = copy, is_directory = is_folder})
        }
        return null
    }

    /**
     * Find what a name is in an open folder, with fstatat, following links: for file systems readdir gives no types
     * for, and for path_kind_at.
     *
     * @param directory The descriptor of the folder name is in, or AT_FDCWD; only used, not closed.
     * @param name The name or path, with a 0 after it.
     * @return DIRECTORY for a folder, FILE for anything else that's there, NOTHING when fstatat fails.
     */
    kind_at :: fn(directory : u64, name : rawptr) -> PathKind {
        status : Stat
        if c_fstatat(cast[i32](directory), name, &status, 0) != 0 {
            return .NOTHING
        }
        if mode_of(&status) & S_IFMT == S_IFDIR {
            return .DIRECTORY
        }
        return .FILE
    }

    /**
     * Give the current directory's absolute path, from getcwd.
     *
     * @param allocator Where the path is allocated from.
     * @return path The path, which the caller owns; "", owning nothing, on failure.
     * @return error What getcwd failed with (errno_error): NotFound if the current folder was removed, Other for a
     *     path over 1024 bytes; OutOfMemory if the copy couldn't be allocated; or null.
     */
    system_current_directory :: fn(allocator : runtime.Allocator) -> (path #unrestricted : string, error : OsError?) {
        buffer : u8[PATH_BUFFER_SIZE]
        if c_getcwd(cast[rawptr](&buffer[0]), size_of(u8[PATH_BUFFER_SIZE])) == null {
            return "", errno_error()
        }
        // getcwd wrote a 0 after the path
        text :: runtime.cstring_view(cast[rawptr](&buffer[0]), PATH_BUFFER_SIZE) or_else ""
        if text.count == 0 {
            return "", OsError.Other
        }
        return copy_string(text, allocator)
    }

    /**
     * Change the process's current directory, for every thread, with chdir.
     *
     * @param path The new current directory, relative to the old one unless it's absolute.
     * @return Null once it's changed; InvalidPath for a path over 1024 bytes or holding a 0 byte; otherwise chdir's
     *     error (errno_error), like NotFound, NotADirectory or AccessDenied, the current directory left as it was.
     */
    system_set_current_directory :: fn(path : string) -> OsError? {
        buffer : u8[PATH_BUFFER_SIZE]
        if !terminated(path, buffer) {
            return OsError.InvalidPath
        }
        if c_chdir(cast[rawptr](&buffer[0])) != 0 {
            return errno_error()
        }
        return null
    }
}
