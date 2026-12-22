/*
 * Vulkan surfaces on std/window's windows, on each system it has a backend for: Win32's on Windows, XCB's on Linux and
 * Metal's on macOS.
 *
 * @example
 *     surfaces := vulkan_window.Surfaces.{}
 *     defer vulkan_window.close_surfaces(&surfaces)
 *     // The instance made with vk.VK_KHR_SURFACE_EXTENSION_NAME and vulkan_window.SURFACE_EXTENSION
 *     surface : vk.VkSurfaceKHR
 *     result :: vulkan_window.create_surface(&surfaces, instance, win, null, &surface)
 */

package vulkan_window
