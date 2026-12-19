package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section CONTEXT AND MEMORY ALLOCATORS: upstream's globals, which the port has none of. The current
 * context is the g every function is given (README, Writing the Code), and memory comes from Hemera's context's
 * allocator (README, Types: IM_NEW, IM_ALLOC), so SetAllocatorFunctions has nothing to set.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_CONTEXT_PORTED :: true

// [SECTION] CONTEXT AND MEMORY ALLOCATORS

/*
 * DLL users:
 * - Heaps and globals are not shared across DLL boundaries!
 * - You will need to call SetCurrentContext() + SetAllocatorFunctions() for each static/DLL boundary you are calling
 *   from.
 * - Same applies for hot-reloading mechanisms that are reliant on reloading DLL (note that many hot-reloading
 *   mechanisms work without DLL).
 * - Using Dear ImGui via a shared library is not recommended, because of function call overhead and because we don't
 *   guarantee backward nor forward ABI compatibility.
 * - Confused? In a debugger: add GImGui to your watch window and notice how its value changes depending on your current
 *   location (which DLL boundary you are in).
 */

/*
 * Current context pointer. Implicitly used by all Dear ImGui functions. Always assumed to be != NULL.
 * Upstream's static: ImGuiContext*   GImGui = NULL
 * Upstream keeps the current context in this global; the port has no mutable globals, so each function is given the
 * context as g (README, Writing the Code), and each thread passes its own.
 */

/*
 * Memory Allocator functions. Use SetAllocatorFunctions() to change them.
 * Upstream's statics: GImAllocatorAllocFunc = MallocWrapper, GImAllocatorFreeFunc = FreeWrapper,
 * GImAllocatorUserData = NULL
 * Upstream allocates through these; the port allocates from Hemera's context's allocator (README, Types), which a
 * program sets as it sets any other's.
 */
