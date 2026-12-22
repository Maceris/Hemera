package vulkan_window

/*
 * macOS' side: Metal's surfaces, which a driver over Metal has (MoltenVK, KosmicKrisp). They're made on a CAMetalLayer,
 * which the window's view is given in place of the one window.present draws in.
 */
#if OS == .Mac {
    import window from "std:window"
    import vulkan as vk from "vendor:vulkan"

    /** The instance extension the system's surfaces need, beside VK_KHR_surface. */
    SURFACE_EXTENSION : cstring : vk.VK_EXT_METAL_SURFACE_EXTENSION_NAME

    /** libobjc, the Objective-C runtime. */
    OBJC :: #library("objc")

    objc_getClass #foreign(OBJC)            : fn(name : cstring) -> rawptr : ---
    sel_registerName #foreign(OBJC)         : fn(name : cstring) -> rawptr : ---
    objc_autoreleasePoolPush #foreign(OBJC) : fn() -> rawptr               : ---
    objc_autoreleasePoolPop #foreign(OBJC)  : fn(pool : rawptr)            : ---
    // Never called as this, but as a function of each method's type: none here takes anything on the stack
    objc_msgSend #foreign(OBJC) : fn(object : rawptr, selector : rawptr, a : rawptr) -> rawptr : ---

    GiveObject :: alias fn(object : rawptr, selector : rawptr) -> rawptr #calling_convention(.c) #no_context
    GiveDouble :: alias fn(object : rawptr, selector : rawptr) -> f64 #calling_convention(.c) #no_context
    AskObject  :: alias fn(object : rawptr, selector : rawptr, a : rawptr) -> bool #calling_convention(.c) #no_context
    TakeObject :: alias fn(object : rawptr, selector : rawptr, a #escaping : rawptr) #calling_convention(.c) #no_context
    TakeDouble :: alias fn(object : rawptr, selector : rawptr, a : f64) #calling_convention(.c) #no_context
    TakeBool   :: alias fn(object : rawptr, selector : rawptr, a : bool) #calling_convention(.c) #no_context

    /** What's kept for the surfaces: nothing. */
    SystemSurfaces :: struct {}

    /** objc_msgSend as a function of a method's type. */
    message :: fn[F]() -> F {
        return cast[F](cast[rawptr](objc_msgSend))
    }

    /** Call a method that takes nothing and gives an object. One of null's gives null. */
    send :: fn(object : rawptr, name : cstring) -> rawptr {
        return message[GiveObject]()(object, sel_registerName(name))
    }

    /**
     * A window's CAMetalLayer: its view's layer, made one unless it is already. At the window's scale, so that a pixel
     * of a swap chain's image is one of the display's; std/window keeps it so when the window's scale changes.
     *
     * @return The layer, the view's own; null when there's no such class.
     */
    metal_layer :: fn(handle #escaping : window.AppKitHandle) -> rawptr {
        class :: objc_getClass("CAMetalLayer")
        if class == null {
            return null
        }
        layer := send(handle.view, "layer")
        if layer != null && message[AskObject]()(layer, sel_registerName("isKindOfClass:"), class) {
            return layer
        }
        layer = send(class, "layer")
        if layer == null {
            return null
        }
        scale :: message[GiveDouble]()(handle.window, sel_registerName("backingScaleFactor"))
        message[TakeDouble]()(layer, sel_registerName("setContentsScale:"), scale)
        message[TakeObject]()(handle.view, sel_registerName("setLayer:"), layer)
        message[TakeBool]()(handle.view, sel_registerName("setWantsLayer:"), true)
        return layer
    }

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
            case AppKit(handle) => {
                create :: bit_cast[vk.PFN_vkCreateMetalSurfaceEXT?](vk.vkGetInstanceProcAddr(
                    instance,
                    "vkCreateMetalSurfaceEXT"
                ))
                    or_return .VK_ERROR_EXTENSION_NOT_PRESENT
                pool :: objc_autoreleasePoolPush()
                defer objc_autoreleasePoolPop(pool)
                layer :: metal_layer(handle)
                if layer == null {
                    return .VK_ERROR_INITIALIZATION_FAILED
                }
                info := vk.VkMetalSurfaceCreateInfoEXT.{pLayer = cast[ptr[vk.CAMetalLayer]](layer)}
                return create(instance, &info, allocator, surface)
            }
            case _ => return .VK_ERROR_INITIALIZATION_FAILED
        }
    }

    /** Close what was kept: nothing. */
    system_close_surfaces :: fn(system : ptr[mut SystemSurfaces]) {
        _ = system
    }
}
