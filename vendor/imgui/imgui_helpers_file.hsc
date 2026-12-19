package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (File functions)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_FILE_PORTED :: false

// [SECTION] MISC HELPERS/UTILITIES (File functions)

im_file_open :: fn(filename : string, mode : string) -> ImFileHandle {
    not_ported("ImFileOpen isn't ported")
}

/*
 * We should in theory be using fseeko()/ftello() with off_t and _fseeki64()/_ftelli64() with __int64, waiting for the
 * PR that does that in a very portable pre-C++11 zero-warnings way.
 */
im_file_close :: fn(file : ImFileHandle) -> bool {
    not_ported("ImFileClose isn't ported")
}

im_file_get_size :: fn(file : ImFileHandle) -> u64 {
    not_ported("ImFileGetSize isn't ported")
}

im_file_read :: fn(data : rawptr, size : u64, count : u64, file : ImFileHandle) -> u64 {
    not_ported("ImFileRead isn't ported")
}

im_file_write :: fn(data : rawptr, size : u64, count : u64, file : ImFileHandle) -> u64 {
    not_ported("ImFileWrite isn't ported")
}

/*
 * Helper: Load file content into memory
 * Memory allocated with IM_ALLOC(), must be freed by user using IM_FREE() == ImGui::MemFree()
 * This can't really be used with "rt" because fseek size won't match read size.
 */
im_file_load_to_memory :: fn(
    g : ptr[mut ImGuiContext],
    filename : string,
    mode : string,
    out_file_size : ptr[mut usize]? = null,
    padding_bytes : i32 = 0
) -> rawptr {
    not_ported("ImFileLoadToMemory isn't ported")
}
