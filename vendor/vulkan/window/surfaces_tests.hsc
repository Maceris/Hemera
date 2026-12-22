package vulkan_window

import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"
import window from "std:window"
import vulkan as vk from "vendor:vulkan"

OpenWindow :: alias ptr[mut window.Window]

/** An instance with the system's surface extension, or the test skipped when the loader has none. */
test_instance :: fn(
    t : ptr[mut testing.T],
    arena #escaping : ptr[mut memory.Arena]
) -> Result[vk.VkInstance, testing.Stopped] {
    from_arena :: memory.arena_allocator(arena)
    extensions :: memory.new_value(
        cstring.[vk.VK_KHR_SURFACE_EXTENSION_NAME, SURFACE_EXTENSION, vk.VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME],
        from_arena
    )
    info := vk.VkInstanceCreateInfo.{ppEnabledExtensionNames = &extensions[0], enabledExtensionCount = 2}
    #if OS == .Mac {
        // The loader leaves out drivers over Metal unless it's asked for them
        info.enabledExtensionCount = 3
        info.flags = vk.VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR
    }
    instance : vk.VkInstance
    if vk.vkCreateInstance(&info, null, &instance) != .VK_SUCCESS {
        _ = testing.skip(t, "no Vulkan instance with the system's surface extension")
        return .Error(.Skipped)
    }
    return .Ok(instance)
}

/** The first physical device that presents to a surface from its first queue family, or None. */
presenting_device :: fn(instance : vk.VkInstance, surface : vk.VkSurfaceKHR) -> vk.VkPhysicalDevice? {
    count : u32 = 0
    _ = vk.vkEnumeratePhysicalDevices(instance, &count, null)
    devices, _ :: runtime.new_array(vk.VkPhysicalDevice, cast[usize](count))
    defer runtime.free_array(devices)
    if devices.count == 0 {
        return null
    }
    _ = vk.vkEnumeratePhysicalDevices(instance, &count, &devices[0])
    for device in devices {
        supported : vk.VkBool32 = false
        if vk.vkGetPhysicalDeviceSurfaceSupportKHR(device, 0, surface, &supported) == .VK_SUCCESS && supported {
            return device
        }
    }
    return null
}

/** Fail unless a surface is as big as its window, in pixels. */
expect_window_size :: fn(
    t : ptr[mut testing.T],
    device : vk.VkPhysicalDevice,
    surface : vk.VkSurfaceKHR,
    win : ptr[window.Window],
    location := #caller_location
) {
    capabilities : vk.VkSurfaceCapabilitiesKHR
    result :: vk.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(device, surface, &capabilities)
    testing.expect(t, result == .VK_SUCCESS, "the surface's capabilities", location)
    size :: window.size(win)
    testing.expect(t, capabilities.currentExtent.width == size.width, "the surface's width", location)
    testing.expect(t, capabilities.currentExtent.height == size.height, "the surface's height", location)
}

/**
 * Surfaces on two windows, one of them made twice, are as big as their windows, before and after one's resized; and
 * what they needed can be closed and used again.
 */
surfaces_follow_their_windows #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    arena :: memory.make_arena() or_else {
        return testing.require(t, false, "memory for the arena")
    }
    defer memory.free_arena(arena)
    first :: window.open(window.Options.{title = "first", width = 320, height = 240, visible = false}) or_else {
        return testing.skip(t, "no window: there's no display")
    }
    defer window.close(first)
    second :: window.open(window.Options.{title = "second", width = 200, height = 100, visible = false}) or_else {
        return testing.require(t, false, "a second window")
    }
    defer window.close(second)

    surfaces := Surfaces.{}
    for round in 0..<2 {
        _ = round
        instance :: test_instance(t, arena)?
        for win in OpenWindow.[first, second, first] {
            surface : vk.VkSurfaceKHR
            result :: create_surface(&surfaces, instance, win, null, &surface)
            testing.require(t, result == .VK_SUCCESS, "a surface on the window")?
            device :: presenting_device(instance, surface) or_else {
                vk.vkDestroySurfaceKHR(instance, surface, null)
                vk.vkDestroyInstance(instance, null)
                close_surfaces(&surfaces)
                return testing.skip(t, "no Vulkan device presents to the window")
            }
            expect_window_size(t, device, surface, win)
            old :: window.size(win)
            window.set_size(win, window.Size.{width = old.width + 60, height = old.height + 40})
            _ = window.poll_events(win)
            expect_window_size(t, device, surface, win)
            vk.vkDestroySurfaceKHR(instance, surface, null)
        }
        vk.vkDestroyInstance(instance, null)
        close_surfaces(&surfaces)
    }
    close_surfaces(&surfaces)
    return .Ok
}
