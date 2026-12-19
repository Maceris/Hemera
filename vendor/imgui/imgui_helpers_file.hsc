package imgui

import intrinsics from "base:intrinsics"
import os from "std:os"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (File functions), over std:os's files rather than C's stdio. A file
 * isn't buffered as stdio's is, and there's no text mode: "t" in a mode is ignored, as "b" is.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_FILE_PORTED :: true

// [SECTION] MISC HELPERS/UTILITIES (File functions)

/**
 * ImFileOpen: open a file, by fopen's modes.
 *
 * @param filename The file's path, UTF-8, as std:os's open takes it; upstream converts it to UTF-16 on Windows, which
 *     std:os does.
 * @param mode fopen's mode: "r" reads, "w" writes a new or emptied file, "a" appends, and "r+" reads and writes. "w+"
 *     and "a+" write as "w" and "a" do, as std:os has no mode that reads too; "b" and "t" change nothing.
 * @return The file, the caller's to give to im_file_close; null where it can't be opened or mode isn't one of those.
 */
im_file_open :: fn(filename : string, mode : string) -> ImFileHandle? {
    open_mode : os.OpenMode
    plus :: im_strchr_range(mode, '+') != null
    switch str_char_at(mode, 0) {
        case 'r': open_mode = if plus { os.OpenMode.READ_WRITE } else { os.OpenMode.READ }
        case 'w': open_mode = os.OpenMode.WRITE
        case 'a': open_mode = os.OpenMode.APPEND
        case _: return null
    }
    match os.open(filename, open_mode) {
        case Ok(file) => return file
        case Error(_) => return null
    }
}

/*
 * We should in theory be using fseeko()/ftello() with off_t and _fseeki64()/_ftelli64() with __int64, waiting for the
 * PR that does that in a very portable pre-C++11 zero-warnings way.
 */
/**
 * ImFileClose: close a file from im_file_open, which mustn't be used again.
 *
 * @return true, as std:os's close reports no failure; upstream's is fclose's, which can fail flushing its buffer.
 */
im_file_close :: fn(file : ImFileHandle) -> bool {
    os.close(file)
    return true
}

/** ImFileGetSize: the file's size in bytes, or 0xFFFFFFFFFFFFFFFF, upstream's (ImU64)-1, where it can't be found. */
im_file_get_size :: fn(file : ImFileHandle) -> u64 {
    match os.file_size(file) {
        case Ok(size) => return size
        case Error(_) => return 0xFFFFFFFFFFFFFFFF
    }
}

/**
 * ImFileRead: read count items of size bytes each, as fread does, from where the last read or write ended.
 *
 * @param data Where they go, size * count bytes.
 * @return How many whole items were read: fewer than count at the file's end or on an error.
 */
im_file_read :: fn(data : mut rawptr, size : u64, count : u64, file : ImFileHandle) -> u64 {
    if size == 0 || count == 0 {
        return 0
    }
    total :: cast[usize](size * count)
    buffer :: view_of(cast[ptr[mut u8]](data), total)
    done : usize = 0
    loop {
        match os.read(file, buffer[done..]) {
            case Ok(read) => {
                if read == 0 {
                    break
                }
                done += read
            }
            case Error(_) => break
        }
    }
    while done < total
    return cast[u64](done) / size
}

/**
 * ImFileWrite: write count items of size bytes each, as fwrite does, from where the last read or write ended.
 *
 * @param data The items, size * count bytes.
 * @return count when all were written, or 0 on an error, as std:os doesn't say how many bytes went before it.
 */
im_file_write :: fn(data : rawptr, size : u64, count : u64, file : ImFileHandle) -> u64 {
    if size == 0 || count == 0 {
        return 0
    }
    bytes :: string_of(cast[ptr[u8]](data), cast[usize](size * count))
    if os.write(file, bytes) != null {
        return 0
    }
    return count
}

/*
 * Helper: Load file content into memory
 * Memory allocated with IM_ALLOC(), must be freed by user using IM_FREE() == ImGui::MemFree()
 * This can't really be used with "rt" because fseek size won't match read size.
 */
/**
 * ImFileLoadToMemory: a file's bytes, and padding_bytes zeros after them, in memory of the context's allocator.
 *
 * @param filename The file's path, as im_file_open takes it.
 * @param mode im_file_open's mode, normally "rb".
 * @param out_file_size Set to the file's size in bytes, without the padding, when it's given; 0 on a failure.
 * @param padding_bytes How many zeros follow the bytes, at least 0.
 * @return The memory, null where the file can't be read, or where it's empty with no padding as there'd be nothing
 *     to allocate. The caller frees it with free_array(view_of(cast[ptr[mut u8]](data), file size + padding_bytes)),
 *     as Hemera's allocators are given the size; upstream's IM_FREE isn't.
 */
im_file_load_to_memory :: fn(
    g : ptr[mut ImGuiContext],
    filename : string,
    mode : string,
    out_file_size : ptr[mut usize]? = null,
    padding_bytes : i32 = 0
) -> mut rawptr {
    match out_file_size {
        case Some(p) => p^ = 0
        case None => {}
    }

    f :: im_file_open(filename, mode) or_return null

    size :: im_file_get_size(f)
    if size == 0xFFFFFFFFFFFFFFFF {
        im_file_close(f)
        return null
    }
    file_size :: cast[usize](size)

    file_data, error :: new_array(u8, file_size + cast[usize](max(padding_bytes, 0)))
    if error != null || file_data.count == 0 {
        im_file_close(f)
        return null
    }
    if im_file_read(cast[mut rawptr](&file_data[0]), 1, size, f) != size {
        im_file_close(f)
        free_array(file_data)
        return null
    }
    // new_array's bytes are already zeros, upstream's memset of the padding

    im_file_close(f)
    match out_file_size {
        case Some(p) => p^ = file_size
        case None => {}
    }

    return cast[mut rawptr](&file_data[0])
}
