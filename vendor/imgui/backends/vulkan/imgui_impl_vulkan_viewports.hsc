package imgui_impl_vulkan

import imgui from "vendor:imgui"

/*
 * MULTI-VIEWPORT / PLATFORM INTERFACE SUPPORT
 * This is an _advanced_ and _optional_ feature, allowing the backend to create and handle multiple viewports
 * simultaneously. If you are new to Dear ImGui or creating a new binding for Dear ImGui, it is recommended that you
 * completely ignore this section at first.
 */

/** Whether all of imgui_impl_vulkan_viewports.hsc is ported. */
IMGUI_IMPL_VULKAN_VIEWPORTS_PORTED :: false

/**
 * platform_io.renderer_create_window: a surface on the viewport's platform window (platform_io's
 * platform_create_vk_surface), and an HWindow with its swap chain, for a viewport the platform backend made.
 */
create_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    not_ported("ImGui_ImplVulkan_CreateWindow isn't ported")
}

/** platform_io.renderer_destroy_window: destroy the viewport's HWindow, render buffers and surface, if it owns them. */
destroy_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    not_ported("ImGui_ImplVulkan_DestroyWindow isn't ported")
}

/** platform_io.renderer_set_window_size: make the viewport's swap chain anew at size. */
set_window_size :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], size : imgui.ImVec2) {
    not_ported("ImGui_ImplVulkan_SetWindowSize isn't ported")
}

/** platform_io.renderer_render_window: acquire the viewport's next image and record and submit its draw data. */
render_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], render_arg : rawptr) {
    not_ported("ImGui_ImplVulkan_RenderWindow isn't ported")
}

/** platform_io.renderer_swap_buffers: present the viewport's image, remaking its swap chain when it's out of date. */
swap_buffers :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], render_arg : rawptr) {
    not_ported("ImGui_ImplVulkan_SwapBuffers isn't ported")
}

/** Install the renderer's viewport functions in platform_io. */
init_multi_viewport_support :: fn(g : ptr[mut imgui.ImGuiContext]) {
    not_ported("ImGui_ImplVulkan_InitMultiViewportSupport isn't ported")
}

/** Destroy every platform window's renderer data, through imgui's destroy_platform_windows. */
shutdown_multi_viewport_support :: fn(g : ptr[mut imgui.ImGuiContext]) {
    not_ported("ImGui_ImplVulkan_ShutdownMultiViewportSupport isn't ported")
}
