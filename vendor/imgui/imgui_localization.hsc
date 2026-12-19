package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section LOCALIZATION
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_LOCALIZATION_PORTED :: true

// [SECTION] LOCALIZATION

/**
 * ImGui::LocalizeRegisterEntries: set the texts localize_get_msg gives for some keys.
 *
 * @param entries The keys and their texts; upstream's pointer and count, a view here. A key given twice takes the last
 *     text. The texts are kept, not copied, so they have to last as long as the context, as string literals do.
 */
localize_register_entries :: fn(g : ptr[mut ImGuiContext], entries #escaping : ImGuiLocEntry[]) {
    for entry in entries {
        g.localization_table[cast[usize](entry.key)] = entry.text
    }
}
