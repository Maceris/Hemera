package vulkan_window

import window from "std:window"
import vulkan as vk from "vendor:vulkan"

/**
 * What a program's surfaces need for as long as there are any: on Linux, a connection of XCB's to the display, which
 * create_surface opens the first time. Nothing elsewhere. Made empty, with Surfaces.{}, and closed with close_surfaces;
 * a copy has the same connection, so only one is closed. Used from one thread at a time.
 */
Surfaces :: struct {
    system : SystemSurfaces,
}

/**
 * Make a Vulkan surface on a window. From then on the window shows what's presented to the surface, and
 * window.present mustn't be used on it.
 *
 * On macOS the window's view is given a CAMetalLayer, which a later surface on the same window uses again; this is
 * called on the program's first thread there, as all of std/window is.
 *
 * @param surfaces What the surface needs, which stays open until it's destroyed.
 * @param instance The instance, made with VK_KHR_surface and SURFACE_EXTENSION.
 * @param win The window, open until the surface is destroyed.
 * @param allocator Vulkan's allocation callbacks, or null for its own; the surface is destroyed with the same.
 * @param surface Where the surface goes, for vkDestroySurfaceKHR; left as it was unless this gives VK_SUCCESS.
 * @return VK_SUCCESS, or what the system's own command gave; VK_ERROR_EXTENSION_NOT_PRESENT on macOS when the
 *     instance has no SURFACE_EXTENSION; VK_ERROR_INITIALIZATION_FAILED when XCB isn't there or can't reach the
 *     display, or the window has no native handle of the system's.
 */
create_surface :: fn(
    surfaces : ptr[mut Surfaces],
    instance : vk.VkInstance,
    win : ptr[window.Window],
    allocator : ptr[vk.VkAllocationCallbacks]?,
    surface : ptr[mut vk.VkSurfaceKHR]
) -> vk.VkResult {
    return system_create_surface(&surfaces.system, instance, window.native_handle(win), allocator, surface)
}

/**
 * Close what the surfaces needed, once each is destroyed, and the instance too: a driver may still use it until then.
 *
 * @param surfaces The surfaces' own; empty afterwards, so it can be used again, and closing it again does nothing.
 */
close_surfaces :: fn(surfaces : ptr[mut Surfaces]) {
    system_close_surfaces(&surfaces.system)
}
