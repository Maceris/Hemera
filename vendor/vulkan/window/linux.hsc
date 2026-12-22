package vulkan_window

/*
 * Linux's side: XCB's surfaces. std/window speaks to the X server itself and has no connection of XCB's to give, but a
 * window's number is the server's, so any connection to it will do: this opens one, to DISPLAY's display. libxcb is
 * loaded as it's first needed, so a program needs nothing of it to be built.
 */
#if OS == .Linux {
    import window from "std:window"
    import vulkan as vk from "vendor:vulkan"

    /** The instance extension the system's surfaces need, beside VK_KHR_surface. */
    SURFACE_EXTENSION : cstring : vk.VK_KHR_XCB_SURFACE_EXTENSION_NAME

    /** libc, which the Vulkan loader links too. */
    LIBC :: #library("c")

    /** Load a library, dlopen(3): its handle, or null. */
    dlopen #foreign(LIBC) : fn(path : cstring, mode : i32) -> rawptr : ---
    /** Find a loaded library's symbol, dlsym(3): its address, or null. */
    dlsym #foreign(LIBC) : fn(library : rawptr, name : cstring) -> rawptr : ---

    /** dlopen's RTLD_NOW. */
    RTLD_NOW : i32 : 2

    // SPEC: https://xcb.freedesktop.org/manual/group__XCB__Core__API.html
    xcb_connect_t :: alias fn(
        display : cstring?,
        screen : ptr[mut i32]?
    ) -> ptr[mut vk.xcb_connection_t]? #calling_convention(.c) #no_context
    xcb_connection_has_error_t :: alias fn(
        connection : ptr[mut vk.xcb_connection_t]
    ) -> i32 #calling_convention(.c) #no_context
    xcb_disconnect_t :: alias fn(connection : ptr[mut vk.xcb_connection_t]) #calling_convention(.c) #no_context

    /** What's kept for the surfaces. */
    SystemSurfaces :: struct {
        /** The connection they're made with; null before the first. */
        connection : ptr[mut vk.xcb_connection_t]?,
        /** What closes it, there whenever it is. */
        disconnect : xcb_disconnect_t?,
    }

    /**
     * Open the connection, unless it's open.
     *
     * @return It; null without libxcb, or when the display can't be reached.
     */
    connect :: fn(system : ptr[mut SystemSurfaces]) -> ptr[mut vk.xcb_connection_t]? {
        if system.connection is_some {
            return system.connection
        }
        // Never closed: the driver uses it too, and has it loaded for as long as it's there itself
        library :: dlopen("libxcb.so.1", RTLD_NOW)
        if library == null {
            return null
        }
        xcb_connect :: bit_cast[xcb_connect_t?](dlsym(library, "xcb_connect")) or_return null
        has_error :: bit_cast[xcb_connection_has_error_t?](dlsym(library, "xcb_connection_has_error")) or_return null
        disconnect :: bit_cast[xcb_disconnect_t?](dlsym(library, "xcb_disconnect")) or_return null
        // One that failed is given all the same, and is disconnected as any other
        made :: xcb_connect(null, null) or_return null
        if has_error(made) != 0 {
            disconnect(made)
            return null
        }
        system.connection = made
        system.disconnect = disconnect
        return made
    }

    /** Make a surface on a window's native handle, as create_surface says. */
    system_create_surface :: fn(
        system : ptr[mut SystemSurfaces],
        instance : vk.VkInstance,
        native #escaping : window.NativeHandle,
        allocator : ptr[vk.VkAllocationCallbacks]?,
        surface : ptr[mut vk.VkSurfaceKHR]
    ) -> vk.VkResult {
        match native {
            case X11(handle) => {
                connection :: connect(system) or_return .VK_ERROR_INITIALIZATION_FAILED
                info := vk.VkXcbSurfaceCreateInfoKHR.{connection = connection, window = handle.window}
                return vk.vkCreateXcbSurfaceKHR(instance, &info, allocator, surface)
            }
            case _ => return .VK_ERROR_INITIALIZATION_FAILED
        }
    }

    /** Close the connection, if it's open. */
    system_close_surfaces :: fn(system : ptr[mut SystemSurfaces]) {
        match system.connection {
            case Some(connection) => {
                match system.disconnect {
                    case Some(disconnect) => disconnect(connection)
                    case None => {}
                }
            }
            case None => {}
        }
        system^ = SystemSurfaces.{}
    }
}
