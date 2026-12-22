package vulkan_window

// Windows' side: Win32's surfaces, which need nothing kept
#if OS == .Windows {
    import window from "std:window"
    import vulkan as vk from "vendor:vulkan"

    /** The instance extension the system's surfaces need, beside VK_KHR_surface. */
    SURFACE_EXTENSION : cstring : vk.VK_KHR_WIN32_SURFACE_EXTENSION_NAME

    /** What's kept for the surfaces: nothing. */
    SystemSurfaces :: struct {}

    /** Make a surface on a window's native handle, as create_surface says. */
    system_create_surface :: fn(
        system : ptr[mut SystemSurfaces],
        instance : vk.VkInstance,
        native #escaping : window.NativeHandle,
        allocator : ptr[vk.VkAllocationCallbacks]?,
        surface : ptr[mut vk.VkSurfaceKHR]
    ) -> vk.VkResult {
        _ = system
        match native {
            case Win32(handle) => {
                info := vk.VkWin32SurfaceCreateInfoKHR.{hinstance = handle.instance, hwnd = handle.window}
                return vk.vkCreateWin32SurfaceKHR(instance, &info, allocator, surface)
            }
            case _ => return .VK_ERROR_INITIALIZATION_FAILED
        }
    }

    /** Close what was kept: nothing. */
    system_close_surfaces :: fn(system : ptr[mut SystemSurfaces]) {
        _ = system
    }
}
