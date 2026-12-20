package imgui_vulkan

import compiler from "base:compiler"
import runtime from "base:runtime"
import c_string from "std:c_string"
import io
import memory from "std:memory"
import os from "std:os"
import window from "std:window"
import imgui from "vendor:imgui"
import imgui_impl_vulkan from "vendor:imgui/backends/vulkan"
import imgui_impl_window from "vendor:imgui/backends/window"
import imgui_demo from "vendor:imgui/demo"
import vulkan as vk from "vendor:vulkan"

/*
 * Dear ImGui: standalone example application for Windows API + Vulkan, from upstream's
 * examples/example_win32_vulkan/main.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt,
 * over std/window (the window, its events and its native handles) and backends/window (the platform backend) in
 * place of Win32 and imgui_impl_win32. Built through the Vulkan backend's build package:
 *
 *     hemera vendor/imgui/backends/vulkan/build --targets=example     builds build/bin/imgui_vulkan
 *
 * A debug build (--debug) turns the validation layer on, as upstream's _DEBUG build does, and prints what it reports.
 *
 * Learn about Dear ImGui:
 * - FAQ                  https://dearimgui.com/faq
 * - Getting Started      https://dearimgui.com/getting-started
 * - Documentation        https://dearimgui.com/docs (same as your local docs/ folder).
 * - Introduction, links and more at the top of imgui.cpp
 *
 * Important note to the reader who wishes to integrate imgui_impl_vulkan.cpp/.h in their own engine/app.
 * - Common imgui_impl_vulkan functions and structures are used to interface with backends/vulkan.
 *   You will use those if you want to use this rendering backend in your engine/app.
 * - Helper h_* functions and H* structures are only used by this example (main.hsc) and by
 *   the backend itself (backends/vulkan), but should PROBABLY NOT be used by your own engine/app code.
 * Read comments in imgui_impl_vulkan.hsc.
 */

// #define APP_USE_UNLIMITED_FRAME_RATE
/** Whether the validation layer is on and reports to standard error: in a debug build, as upstream's _DEBUG. */
APP_USE_VULKAN_DEBUG_REPORT :: #run compiler.current_build_options().configuration == .Debug

/** The longest validation message printed, in bytes. */
DEBUG_REPORT_MESSAGE_LIMIT :: 65536

/**
 * Data: upstream's statics (g_Instance and the rest), in one struct main owns, which every function is given
 * (Upstream's Statics, in the README).
 */
App :: struct {
    /** Vulkan's allocation callbacks; None for its own, as upstream's example leaves it. */
    allocator       : ptr[vk.VkAllocationCallbacks]?,
    instance        : vk.VkInstance,
    physical_device : vk.VkPhysicalDevice,
    device          : vk.VkDevice,
    /** The queue family drawn and presented with; 0xFFFFFFFF until one is picked. */
    queue_family : u32 = 0xFFFFFFFF,
    queue : vk.VkQueue,
    /** The validation layer's callback, in a debug build; VK_NULL_HANDLE otherwise. */
    debug_report : vk.VkDebugReportCallbackEXT,
    /** The instance's extension commands, which the debug report's are. */
    procs : vk.VulkanInstanceProcs,
    pipeline_cache : vk.VkPipelineCache,
    descriptor_pool : vk.VkDescriptorPool,

    main_window_data : imgui_impl_vulkan.HWindow,
    min_image_count : u32 = 2,
    /** Set when the swap chain is out of date, until the next resize makes it anew. */
    swap_chain_rebuild : bool,
    /** What a frame's create and submit infos point at, emptied each frame. */
    frame_arena : ptr[mut memory.Arena],
}

/**
 * InitInfo.CheckVkResultFn: print a result that isn't VK_SUCCESS to standard error, and end the program if it's an
 * error (negative).
 */
check_vk_result :: fn(err : vk.VkResult) {
    if err == .VK_SUCCESS {
        return void
    }
    code :: cast[i32](cast[u32](err))
    eprintf("[vulkan] Error: VkResult = %\n", code)
    if code < 0 {
        // Upstream abort()s
        os.exit(1)
    }
}

/**
 * The validation layer's callback, in a debug build: print what it reports to standard error.
 *
 * @return VK_FALSE: the call it's about goes on.
 */
debug_report #calling_convention(.c) :: fn(
    flags : vk.VkDebugReportFlagsEXT,
    object_type : vk.VkDebugReportObjectTypeEXT,
    object : u64,
    location : usize,
    message_code : i32,
    p_layer_prefix : cstring?,
    p_message : cstring?,
    p_user_data : rawptr
) -> vk.VkBool32 {
    message :: match p_message {
        case Some(text) => c_string.to_string(text, DEBUG_REPORT_MESSAGE_LIMIT) or_else "(too long to print)"
        case None => ""
    }
    eprintf("[vulkan] Debug report from ObjectType: %\nMessage: %\n\n", cast[u32](object_type), message)
    return false
}

/** Whether an extension is among properties, by its name. */
is_extension_available :: fn(properties : vk.VkExtensionProperties[], extension : cstring) -> bool {
    name :: c_string.to_string(extension, cast[usize](vk.VK_MAX_EXTENSION_NAME_SIZE)) or_return false
    for &p in properties {
        if extension_name(&p.extensionName) == name {
            return true
        }
    }
    return false
}

/** An extension's name, up to its terminator, from its properties' fixed-size field. */
extension_name :: fn(field : ptr[u8[256]]) -> string {
    for byte, i in field^ {
        if byte == 0 {
            return string_of(&field[0], cast[usize](i))
        }
    }
    return string_of(&field[0], 256)
}

/**
 * Make the instance (with the validation layer and its debug report in a debug build), pick the physical device and
 * its queue family, make the device with one queue, and the descriptor pool. Each failure ends the program.
 *
 * @param app Where they go.
 * @param instance_extensions The instance extensions the window needs; those this adds are added to it.
 */
setup_vulkan :: fn(app : ptr[mut App], instance_extensions : ptr[mut cstring[..]]) {
    // What the create infos point at
    frame :: memory.make_arena() or_else {
        eprintln("no memory for the arena")
        os.exit(1)
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    err : vk.VkResult

    // Create Vulkan Instance
    {
        create_info := vk.VkInstanceCreateInfo.{}

        // Enumerate available extensions
        properties_count : u32 = 0
        _ = vk.vkEnumerateInstanceExtensionProperties(null, &properties_count, null)
        properties, _ :: runtime.new_array(vk.VkExtensionProperties, cast[usize](properties_count), from_frame)
        if properties.count > 0 {
            err = vk.vkEnumerateInstanceExtensionProperties(null, &properties_count, &properties[0])
            check_vk_result(err)
        }

        // Enable required extensions
        if is_extension_available(properties, vk.VK_KHR_GET_PHYSICAL_DEVICE_PROPERTIES_2_EXTENSION_NAME) {
            runtime.array_add(instance_extensions, vk.VK_KHR_GET_PHYSICAL_DEVICE_PROPERTIES_2_EXTENSION_NAME)
        }
        if is_extension_available(properties, vk.VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME) {
            runtime.array_add(instance_extensions, vk.VK_KHR_PORTABILITY_ENUMERATION_EXTENSION_NAME)
            create_info.flags |= vk.VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR
        }

        /*
         * Enabling validation layers
         * Hemera: an #if reads a #run constant before the target's options are known, so this is an if
         */
        if APP_USE_VULKAN_DEBUG_REPORT {
            layers :: memory.new_value(cstring.["VK_LAYER_KHRONOS_validation"], from_frame)
            create_info.enabledLayerCount = 1
            create_info.ppEnabledLayerNames = &layers[0]
            runtime.array_add(instance_extensions, vk.VK_EXT_DEBUG_REPORT_EXTENSION_NAME)
        }

        // Create Vulkan Instance
        create_info.enabledExtensionCount = cast[u32](instance_extensions.count)
        if instance_extensions.count > 0 {
            create_info.ppEnabledExtensionNames = &instance_extensions[0]
        }
        err = vk.vkCreateInstance(&create_info, app.allocator, &app.instance)
        check_vk_result(err)
        vk.load_instance_procs(app.instance, &app.procs)

        /*
         * Setup the debug report callback
         * Hemera: an #if reads a #run constant before the target's options are known, so this is an if
         */
        if APP_USE_VULKAN_DEBUG_REPORT {
            f_vkCreateDebugReportCallbackEXT :: app.procs.vkCreateDebugReportCallbackEXT or_else {
                assert(false, "vkCreateDebugReportCallbackEXT isn't there")
                return void
            }
            debug_report_ci := vk.VkDebugReportCallbackCreateInfoEXT.{
                flags = vk.VK_DEBUG_REPORT_ERROR_BIT_EXT
                    | vk.VK_DEBUG_REPORT_WARNING_BIT_EXT
                    | vk.VK_DEBUG_REPORT_PERFORMANCE_WARNING_BIT_EXT,
                pfnCallback = debug_report,
                pUserData = null,
            }
            err = f_vkCreateDebugReportCallbackEXT(app.instance, &debug_report_ci, app.allocator, &app.debug_report)
            check_vk_result(err)
        }
    }

    // Select Physical Device (GPU)
    app.physical_device = imgui_impl_vulkan.h_select_physical_device(null, app.instance)
    if cast[rawptr](app.physical_device) == null {
        eprintln("No Vulkan device supports the requested configuration.")
        os.exit(1)
    }

    // Select graphics queue family
    app.queue_family = imgui_impl_vulkan.h_select_queue_family_index(app.physical_device)
    assert(app.queue_family != 0xFFFFFFFF, "the device has no graphics queue")

    // Create Logical Device (with 1 queue)
    {
        device_extensions : cstring[..]
        runtime.resizable(&device_extensions).allocator = from_frame
        runtime.array_add(&device_extensions, vk.VK_KHR_SWAPCHAIN_EXTENSION_NAME)

        // Enumerate physical device extensions
        properties_count : u32 = 0
        _ = vk.vkEnumerateDeviceExtensionProperties(app.physical_device, null, &properties_count, null)
        properties, _ :: runtime.new_array(vk.VkExtensionProperties, cast[usize](properties_count), from_frame)
        if properties.count > 0 {
            _ = vk.vkEnumerateDeviceExtensionProperties(app.physical_device, null, &properties_count, &properties[0])
        }
        if is_extension_available(properties, vk.VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME) {
            runtime.array_add(&device_extensions, vk.VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME)
        }

        queue_priority :: memory.new_value(f32.[1.0], from_frame)
        queue_info :: memory.new_value(
            vk.VkDeviceQueueCreateInfo.[
                vk.VkDeviceQueueCreateInfo.{
                    queueFamilyIndex = app.queue_family,
                    queueCount = 1,
                    pQueuePriorities = &queue_priority[0],
                }
            ],
            from_frame
        )
        // Bounds: VK_KHR_swapchain is always in it, but what was known of its count was forgotten by the calls since
        if device_extensions.count == 0 {
            return void
        }
        create_info := vk.VkDeviceCreateInfo.{
            queueCreateInfoCount = cast[u32](queue_info.count),
            pQueueCreateInfos = &queue_info[0],
            enabledExtensionCount = cast[u32](device_extensions.count),
            ppEnabledExtensionNames = &device_extensions[0],
        }
        err = vk.vkCreateDevice(app.physical_device, &create_info, app.allocator, &app.device)
        check_vk_result(err)
        vk.vkGetDeviceQueue(app.device, app.queue_family, 0, &app.queue)
    }

    /*
     * Create Descriptor Pool
     * If you wish to load e.g. additional textures you may need to alter pool sizes and maxSets.
     */
    {
        pool_sizes :: memory.new_value(
            vk.VkDescriptorPoolSize.[
                vk.VkDescriptorPoolSize.{
                    type = .VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE,
                    descriptorCount = imgui_impl_vulkan.IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE,
                },
                vk.VkDescriptorPoolSize.{
                    type = .VK_DESCRIPTOR_TYPE_SAMPLER,
                    descriptorCount = imgui_impl_vulkan.IMGUI_IMPL_VULKAN_MINIMUM_SAMPLER_POOL_SIZE,
                }
            ],
            from_frame
        )
        pool_info := vk.VkDescriptorPoolCreateInfo.{flags = vk.VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT}
        pool_info.maxSets = 0
        for pool_size in pool_sizes^ {
            pool_info.maxSets += pool_size.descriptorCount
        }
        pool_info.poolSizeCount = cast[u32](pool_sizes.count)
        pool_info.pPoolSizes = &pool_sizes[0]
        err = vk.vkCreateDescriptorPool(app.device, &pool_info, app.allocator, &app.descriptor_pool)
        check_vk_result(err)
    }
}

/*
 * All the h_* structures/functions are optional helpers used by the demo.
 * Your real engine/app may not use them.
 */
/**
 * Set a window's Vulkan side up: check the queue family can present to the surface (ending the program if not), pick
 * its format and present mode, and make its swap chain, render pass, framebuffers and frames.
 *
 * @param app The device, made by setup_vulkan.
 * @param wd The window's HWindow, given surface.
 * @param surface The window's surface, which the caller destroys after h_destroy_window.
 * @param width Its drawing area's width, in pixels.
 * @param height Its height, likewise.
 */
setup_vulkan_window :: fn(
    app : ptr[mut App],
    wd : ptr[mut imgui_impl_vulkan.HWindow],
    surface : vk.VkSurfaceKHR,
    width : i32,
    height : i32
) {
    // Check for WSI support
    res : vk.VkBool32 = false
    _ = vk.vkGetPhysicalDeviceSurfaceSupportKHR(app.physical_device, app.queue_family, surface, &res)
    if res != true {
        eprintln("Error no WSI support on physical device 0")
        os.exit(1)
    }

    // Select Surface Format
    request_surface_image_format :: vk.VkFormat.[
        .VK_FORMAT_B8G8R8A8_UNORM,
        .VK_FORMAT_R8G8B8A8_UNORM,
        .VK_FORMAT_B8G8R8_UNORM,
        .VK_FORMAT_R8G8B8_UNORM
    ]
    request_surface_color_space :: vk.VkColorSpaceKHR.VK_COLORSPACE_SRGB_NONLINEAR_KHR
    wd.Surface = surface
    wd.SurfaceFormat = imgui_impl_vulkan.h_select_surface_format(
        app.physical_device,
        wd.Surface,
        request_surface_image_format[0..<request_surface_image_format.count],
        request_surface_color_space
    )

    /*
     * Select Present Mode
     * #ifdef APP_USE_UNLIMITED_FRAME_RATE
     *    VkPresentModeKHR present_modes[] = { VK_PRESENT_MODE_MAILBOX_KHR, VK_PRESENT_MODE_IMMEDIATE_KHR,
     *    VK_PRESENT_MODE_FIFO_KHR };
     * #else
     */
    present_modes :: vk.VkPresentModeKHR.[.VK_PRESENT_MODE_FIFO_KHR]
    // #endif
    wd.PresentMode = imgui_impl_vulkan.h_select_present_mode(
        app.physical_device,
        wd.Surface,
        present_modes[0..<present_modes.count]
    )
    // printf("[vulkan] Selected PresentMode = %d\n", wd->PresentMode);

    // Create SwapChain, RenderPass, Framebuffer, etc.
    assert(app.min_image_count >= 2, "a swap chain needs 2 images")
    imgui_impl_vulkan.h_create_or_resize_window(
        null,
        app.instance,
        app.physical_device,
        app.device,
        wd,
        app.queue_family,
        app.allocator,
        width,
        height,
        app.min_image_count,
        0
    )
}

/** Destroy what setup_vulkan made: the descriptor pool, the debug report, the device and the instance. */
cleanup_vulkan :: fn(app : ptr[mut App]) {
    vk.vkDestroyDescriptorPool(app.device, app.descriptor_pool, app.allocator)

    // Hemera: an #if reads a #run constant before the target's options are known, so this is an if
    if APP_USE_VULKAN_DEBUG_REPORT {
        // Remove the debug report callback
        match app.procs.vkDestroyDebugReportCallbackEXT {
            case Some(f_vkDestroyDebugReportCallbackEXT) => {
                f_vkDestroyDebugReportCallbackEXT(app.instance, app.debug_report, app.allocator)
            }
            case None => {}
        }
    }

    vk.vkDestroyDevice(app.device, app.allocator)
    vk.vkDestroyInstance(app.instance, app.allocator)
}

/** Destroy a window's Vulkan side: what setup_vulkan_window made, then its surface. */
cleanup_vulkan_window :: fn(app : ptr[mut App], wd : ptr[mut imgui_impl_vulkan.HWindow]) {
    imgui_impl_vulkan.h_destroy_window(app.instance, app.device, wd, app.allocator)
    vk.vkDestroySurfaceKHR(app.instance, wd.Surface, app.allocator)
}

/**
 * Draw a frame into the window's next swap chain image: wait for its frame's fence, record the render pass, cleared
 * to wd.ClearValue, with draw_data's commands in it, and submit it. An out-of-date swap chain sets
 * app.swap_chain_rebuild, and draws nothing.
 */
frame_render :: fn(
    g : ptr[mut imgui.ImGuiContext],
    app : ptr[mut App],
    wd : ptr[mut imgui_impl_vulkan.HWindow],
    draw_data : ptr[mut imgui.ImDrawData]
) {
    from_frame :: memory.arena_allocator(app.frame_arena)
    // Bounds: SemaphoreIndex < SemaphoreCount, FrameSemaphores' count
    if cast[usize](wd.SemaphoreIndex) >= wd.FrameSemaphores.count {
        return void
    }
    image_acquired_semaphore :: wd.FrameSemaphores[cast[usize](wd.SemaphoreIndex)].ImageAcquiredSemaphore
    render_complete_semaphore :: wd.FrameSemaphores[cast[usize](wd.SemaphoreIndex)].RenderCompleteSemaphore
    err := vk.vkAcquireNextImageKHR(
        app.device,
        wd.Swapchain,
        0xFFFFFFFFFFFFFFFF,
        image_acquired_semaphore,
        cast[vk.VkFence](0),
        &wd.FrameIndex
    )
    if err == .VK_ERROR_OUT_OF_DATE_KHR || err == .VK_SUBOPTIMAL_KHR {
        app.swap_chain_rebuild = true
    }
    if err == .VK_ERROR_OUT_OF_DATE_KHR {
        return void
    }
    if err != .VK_SUBOPTIMAL_KHR {
        check_vk_result(err)
    }

    // Bounds: the image vkAcquireNextImageKHR gives is one of the swap chain's, so FrameIndex < Frames' count
    if cast[usize](wd.FrameIndex) >= wd.Frames.count {
        return void
    }
    fd :: &wd.Frames[cast[usize](wd.FrameIndex)]
    {
        // wait indefinitely instead of periodically checking
        err = vk.vkWaitForFences(app.device, 1, &fd.Fence, true, 0xFFFFFFFFFFFFFFFF)
        check_vk_result(err)

        err = vk.vkResetFences(app.device, 1, &fd.Fence)
        check_vk_result(err)
    }
    {
        err = vk.vkResetCommandPool(app.device, fd.CommandPool, 0)
        check_vk_result(err)
        info := vk.VkCommandBufferBeginInfo.{}
        info.flags |= vk.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
        err = vk.vkBeginCommandBuffer(fd.CommandBuffer, &info)
        check_vk_result(err)
    }
    {
        info := vk.VkRenderPassBeginInfo.{}
        info.renderPass = wd.RenderPass
        info.framebuffer = fd.Framebuffer
        info.renderArea.extent.width = cast[u32](wd.Width)
        info.renderArea.extent.height = cast[u32](wd.Height)
        info.clearValueCount = 1
        info.pClearValues = memory.new_value(wd.ClearValue, from_frame)
        vk.vkCmdBeginRenderPass(fd.CommandBuffer, &info, .VK_SUBPASS_CONTENTS_INLINE)
    }

    // Record dear imgui primitives into command buffer
    imgui_impl_vulkan.render_draw_data(g, draw_data, fd.CommandBuffer)

    // Submit command buffer
    vk.vkCmdEndRenderPass(fd.CommandBuffer)
    {
        wait_stage :: memory.new_value(vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, from_frame)
        info := vk.VkSubmitInfo.{}
        info.waitSemaphoreCount = 1
        info.pWaitSemaphores = memory.new_value(image_acquired_semaphore, from_frame)
        info.pWaitDstStageMask = wait_stage
        info.commandBufferCount = 1
        info.pCommandBuffers = &fd.CommandBuffer
        info.signalSemaphoreCount = 1
        info.pSignalSemaphores = memory.new_value(render_complete_semaphore, from_frame)

        err = vk.vkEndCommandBuffer(fd.CommandBuffer)
        check_vk_result(err)
        err = vk.vkQueueSubmit(app.queue, 1, &info, fd.Fence)
        check_vk_result(err)
    }
}

/**
 * Present the image frame_render drew, and move on to the next frame's semaphores; nothing while the swap chain waits
 * to be made anew. An out-of-date swap chain sets app.swap_chain_rebuild.
 */
frame_present :: fn(app : ptr[mut App], wd : ptr[mut imgui_impl_vulkan.HWindow]) {
    if app.swap_chain_rebuild {
        return void
    }
    from_frame :: memory.arena_allocator(app.frame_arena)
    // Bounds: SemaphoreIndex < SemaphoreCount, FrameSemaphores' count
    if cast[usize](wd.SemaphoreIndex) >= wd.FrameSemaphores.count {
        return void
    }
    render_complete_semaphore :: wd.FrameSemaphores[cast[usize](wd.SemaphoreIndex)].RenderCompleteSemaphore
    info := vk.VkPresentInfoKHR.{}
    info.waitSemaphoreCount = 1
    info.pWaitSemaphores = memory.new_value(render_complete_semaphore, from_frame)
    info.swapchainCount = 1
    info.pSwapchains = memory.new_value(wd.Swapchain, from_frame)
    info.pImageIndices = memory.new_value(wd.FrameIndex, from_frame)
    err :: vk.vkQueuePresentKHR(app.queue, &info)
    if err == .VK_ERROR_OUT_OF_DATE_KHR || err == .VK_SUBOPTIMAL_KHR {
        app.swap_chain_rebuild = true
    }
    if err == .VK_ERROR_OUT_OF_DATE_KHR {
        return void
    }
    if err != .VK_SUBOPTIMAL_KHR {
        check_vk_result(err)
    }
    // Now we can use the next set of semaphores
    wd.SemaphoreIndex = (wd.SemaphoreIndex + 1) % wd.SemaphoreCount
}

/*
 * FIXME: This code would ideally be inside imgui_impl_win32.cpp, it would create a dependency on Vulkan headers in
 * imgui_impl_win32.cpp
 */
/**
 * platform_io.platform_create_vk_surface: make a Vulkan surface on a viewport's Win32 window, its
 * platform_handle_raw (HWND), for the renderer's secondary viewports.
 *
 * @param vk_instance The VkInstance (a pointer-like handle).
 * @param vk_allocator The VkAllocationCallbacks, or null.
 * @param out_vk_surface Where the VkSurfaceKHR goes.
 * @return vkCreateWin32SurfaceKHR's VkResult, as an integer: 0 on success; VK_ERROR_EXTENSION_NOT_PRESENT off
 *     Windows.
 */
create_vk_surface :: fn(
    g : ptr[mut imgui.ImGuiContext],
    viewport : ptr[mut imgui.ImGuiViewport],
    vk_instance : rawptr,
    vk_allocator : rawptr,
    out_vk_surface : ptr[mut u64]
) -> i32 {
    #if OS == .Windows {
        create_info := vk.VkWin32SurfaceCreateInfoKHR.{}
        create_info.hwnd = viewport.platform_handle_raw
        create_info.hinstance = GetModuleHandleW(null)
        allocator : ptr[vk.VkAllocationCallbacks]? = if vk_allocator == null {
            null
        }
        else {
            cast[ptr[vk.VkAllocationCallbacks]](vk_allocator)
        }
        // The surface is a u64 as platform_io's callback has it, upstream's ImU64; so is the handle
        return cast[i32](cast[u32](vk.vkCreateWin32SurfaceKHR(
            cast[vk.VkInstance](vk_instance),
            &create_info,
            allocator,
            cast[ptr[mut vk.VkSurfaceKHR]](out_vk_surface)
        )))
    }
    #else {
        return cast[i32](cast[u32](vk.VkResult.VK_ERROR_EXTENSION_NOT_PRESENT))
    }
}

/*
 * Upstream calls the Win32 API directly here. std has no GetModuleHandle (std/window gives a window's own module, but
 * this has only the viewport), so the example declares the one function itself, on Windows only.
 */
#if OS == .Windows {
    /** kernel32.dll, where GetModuleHandleW is. */
    KERNEL32 :: #library("kernel32")

    /**
     * The handle of a module the program has loaded.
     *
     * @param module_name Its name, UTF-16, zero-terminated; null for the program's own.
     * @return Its HMODULE (an HINSTANCE), or null when it isn't loaded.
     */
    GetModuleHandleW #foreign(KERNEL32) : fn(module_name : ptr[u16]?) -> rawptr : ---
}

/**
 * Main code: open the window, set Vulkan and Dear ImGui up on it, and draw the demo and the example's windows each
 * frame until the window's closed; then take it all down.
 *
 * @return 0, or 1 when the window or its surface couldn't be made.
 */
main :: fn() -> int {
    /*
     * Create application window
     * Make process DPI aware and obtain main monitor scale: std/window opens a DPI-aware window, sized at its scale
     */
    win :: match window.open(window.Options.{title = "Dear ImGui Win32+Vulkan Example", width = 1280, height = 800}) {
        case Ok(made) => made
        case Error(error) => {
            eprintf("couldn't open a window: %\n", error)
            return 1
        }
    }
    main_scale :: window.scale(win)

    app :: new(App)
    defer free(app)
    app.frame_arena = memory.make_arena() or_else {
        eprintln("no memory for the arena")
        return 1
    }
    defer memory.free_arena(app.frame_arena)

    extensions : cstring[..]
    defer runtime.array_free(&extensions)
    runtime.array_add(&extensions, vk.VK_KHR_SURFACE_EXTENSION_NAME)
    runtime.array_add(&extensions, vk.VK_KHR_WIN32_SURFACE_EXTENSION_NAME)
    setup_vulkan(app, &extensions)

    // Create Window Surface
    surface : vk.VkSurfaceKHR
    native :: match window.native_handle(win) {
        case Win32(handle) => handle
        case _ => {
            eprintln("Failed to create Vulkan surface.")
            return 1
        }
    }
    create_info := vk.VkWin32SurfaceCreateInfoKHR.{hwnd = native.window, hinstance = native.instance}
    if vk.vkCreateWin32SurfaceKHR(app.instance, &create_info, null, &surface) != .VK_SUCCESS {
        eprintln("Failed to create Vulkan surface.")
        return 1
    }

    /*
     * Show the window: std/window shows it once it's opened
     * Upstream passes 1280x800 at main_scale, with a FIXME to retrieve the client size from the window itself; here
     * it's the window's own size.
     */
    wd :: &app.main_window_data
    size :: window.size(win)
    setup_vulkan_window(app, wd, surface, cast[i32](size.width), cast[i32](size.height))

    // Setup Dear ImGui context
    _ = imgui.debug_check_version_and_data_layout(
        imgui.DEAR_IMGUI_VERSION,
        size_of(imgui.ImGuiIO),
        size_of(imgui.ImGuiStyle),
        size_of(imgui.ImVec2),
        size_of(imgui.ImVec4),
        size_of(imgui.ImDrawVert),
        size_of(imgui.ImDrawIdx)
    )
    g :: imgui.create_context()
    io :: imgui.get_io(g)
    // Enable Keyboard Controls
    io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard
    // Enable Gamepad Controls
    io.config_flags |= imgui.ImGuiConfigFlags_NavEnableGamepad
    // Enable Docking
    io.config_flags |= imgui.ImGuiConfigFlags_DockingEnable
    // Until imgui_impl_vulkan_viewports.hsc and backends/window's viewports are ported
    if imgui_impl_vulkan.IMGUI_IMPL_VULKAN_VIEWPORTS_PORTED {
        // Enable Multi-Viewport / Platform Windows
        io.config_flags |= imgui.ImGuiConfigFlags_ViewportsEnable
    }
    /*
     * io.ConfigFlags |= ImGuiConfigFlags_ViewportsNoTaskBarIcons;
     * io.ConfigFlags |= ImGuiConfigFlags_ViewportsNoMerge;
     */

    // Setup Dear ImGui style
    style :: imgui.get_style(g)
    imgui.style_colors_dark(style)
    /*
     * ImGui::StyleColorsLight();
     * Default to 13.0f when unspecified, which allows crisp legacy font for non-4K screens.
     * style.FontSizeBase = 16.0f;
     */
    style.frame_rounding = 3.0
    style.grab_rounding = 3.0

    // Setup scaling
    /*
     * Bake a fixed style scale. (until we have a solution for dynamic style scaling, changing this requires resetting
     * Style + calling this again)
     */
    imgui.style_scale_all_sizes(style, main_scale)
    /*
     * Set initial font scale. (in docking branch: using io.config_dpi_scale_fonts=true automatically overrides this for
     * every window depending on the current monitor)
     */
    style.font_scale_dpi = main_scale
    /*
     * [Experimental] Automatically overwrite style.font_scale_dpi in begin() when Monitor DPI changes. This will scale
     * fonts but _NOT_ scale sizes/padding for now.
     */
    io.config_dpi_scale_fonts = true
    // [Experimental] Scale Dear ImGui and Platform Windows when Monitor DPI changes.
    io.config_dpi_scale_viewports = true

    /*
     * When viewports are enabled we tweak WindowRounding/WindowBg so platform windows can look identical to regular
     * ones.
     */
    if (io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0 {
        style.window_rounding = 0.0
        style.colors[cast[usize](imgui.ImGuiCol.WindowBg)][3] = 1.0
    }

    // Setup Platform/Renderer backends
    bd :: imgui_impl_window.init(io, win)
    imgui.get_platform_io(g).platform_create_vk_surface = create_vk_surface

    init_info := imgui_impl_vulkan.InitInfo.{}
    /*
     * Pass in your value of VkApplicationInfo::apiVersion, otherwise will default to header version.
     * init_info.ApiVersion = VK_API_VERSION_1_3;
     */
    init_info.Instance = app.instance
    init_info.PhysicalDevice = app.physical_device
    init_info.Device = app.device
    init_info.QueueFamily = app.queue_family
    init_info.Queue = app.queue
    init_info.PipelineCache = app.pipeline_cache
    init_info.DescriptorPool = app.descriptor_pool
    init_info.MinImageCount = app.min_image_count
    init_info.ImageCount = wd.ImageCount
    init_info.Allocator = app.allocator
    init_info.PipelineInfoMain.RenderPass = wd.RenderPass
    init_info.PipelineInfoMain.Subpass = 0
    init_info.PipelineInfoMain.MSAASamples = vk.VK_SAMPLE_COUNT_1_BIT
    init_info.CheckVkResultFn = check_vk_result
    _ = imgui_impl_vulkan.init(g, &init_info)

    /*
     * Load Fonts
     * - If fonts are not explicitly loaded, Dear ImGui will select an embedded font: either AddFontDefaultVector() or
     *   AddFontDefaultBitmap(). This selection is based on (style.FontSizeBase * style.FontScaleMain *
     *   style.FontScaleDpi) reaching a threshold.
     * - You can load multiple fonts and use push_font()/pop_font() to select them.
     * - If a file cannot be loaded, AddFont functions will return null. Please handle those errors in your code (e.g.
     *   use an assertion, display an error and quit).
     * - Read 'docs/FONTS.md' for more instructions and details.
     * - Use '#define IMGUI_ENABLE_FREETYPE' in your imconfig file to use FreeType for higher quality font rendering.
     * - Remember that in C/C++ if you want to include a backslash \ in a string literal you need to write a double
     *   backslash \\ !
     */
    /*
     * io.Fonts->AddFontDefaultVector();
     * io.Fonts->AddFontDefaultBitmap();
     * io.Fonts->AddFontFromFileTTF("c:\\Windows\\Fonts\\segoeui.ttf");
     * io.Fonts->AddFontFromFileTTF("../../misc/fonts/DroidSans.ttf");
     * io.Fonts->AddFontFromFileTTF("../../misc/fonts/Roboto-Medium.ttf");
     * io.Fonts->AddFontFromFileTTF("../../misc/fonts/Cousine-Regular.ttf");
     * ImFont* font = io.Fonts->AddFontFromFileTTF("c:\\Windows\\Fonts\\ArialUni.ttf");
     * IM_ASSERT(font != nullptr);
     */

    // Our state
    show_demo_window := true
    show_another_window := false
    clear_color := f32.[0.45, 0.55, 0.60, 1.00]
    // Upstream's statics of the "Hello, world!" window, and the demo's
    f : f32 = 0.0
    counter : i32 = 0
    demo := imgui_demo.DemoState.{}

    // Main loop
    done := false
    loop {
        if done {
            break
        }
        memory.reset_arena(app.frame_arena)

        /*
         * Poll and handle messages (inputs, window resize, etc.)
         * See handle_event() below for how to dispatch events to the window backend.
         * Upstream polls while minimized too; this waits for the window to come back, as there's nothing to draw.
         */
        events :: if window.is_minimized(win) { window.wait_events(win) } else { window.poll_events(win) }
        for event in events {
            if !handle_event(app, g, win, event) {
                done = true
            }
        }
        if done {
            break
        }

        // Start the Dear ImGui frame
        imgui_impl_vulkan.new_frame(g)
        imgui_impl_window.new_frame(io, bd)
        imgui.new_frame(g)

        /*
         * 1. Show the big demo window (Most of the sample code is in show_demo_window()! You can browse its code to
         * learn more about Dear ImGui!).
         */
        if show_demo_window {
            imgui_demo.show_demo_window(g, &demo, &show_demo_window)
        }

        // 2. Show a simple window that we create ourselves. We use a Begin/End pair to create a named window.
        {
            // Create a window called "Hello, world!" and append into it.
            _ = imgui.begin(g, "Hello, world!")

            // Display some text (you can use format strings too)
            imgui.text(g, "This is some useful text.")
            // Edit bools storing our window open/close state
            _ = imgui.checkbox(g, "Demo Window", &show_demo_window)
            _ = imgui.checkbox(g, "Another Window", &show_another_window)

            // Edit 1 float using a slider from 0.0f to 1.0f
            _ = imgui.slider_float(g, "float", &f, 0.0, 1.0)
            // Edit 3 floats representing a color
            _ = imgui.color_edit3(g, "clear color", cast[ptr[mut f32[3]]](&clear_color))

            // Buttons return true when clicked (most widgets return true when edited/activated)
            if imgui.button(g, "Button") {
                counter += 1
            }
            imgui.same_line(g)
            imgui.text(g, "counter = %", counter)

            imgui.text(g, "Application average %{.3} ms/frame (%{.1} FPS)", 1000.0 / io.framerate, io.framerate)
            imgui.end(g)
        }

        // 3. Show another simple window.
        if show_another_window {
            /*
             * Pass a pointer to our bool variable (the window will have a closing button that will clear the bool when
             * clicked)
             */
            _ = imgui.begin(g, "Another Window", &show_another_window)
            imgui.text(g, "Hello from another window!")
            if imgui.button(g, "Close Me") {
                show_another_window = false
            }
            imgui.end(g)
        }

        // Rendering
        imgui.render(g)
        main_draw_data :: imgui.get_draw_data(g) or_else {
            continue
        }
        main_is_minimized :: main_draw_data.display_size[0] <= 0.0 || main_draw_data.display_size[1] <= 0.0
        wd.ClearValue.color.float32[0] = clear_color[0] * clear_color[3]
        wd.ClearValue.color.float32[1] = clear_color[1] * clear_color[3]
        wd.ClearValue.color.float32[2] = clear_color[2] * clear_color[3]
        wd.ClearValue.color.float32[3] = clear_color[3]
        if !main_is_minimized {
            frame_render(g, app, wd, main_draw_data)
        }

        // Update and Render additional Platform Windows
        if (io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0 {
            imgui.update_platform_windows(g)
            imgui.render_platform_windows_default(g)
        }

        // Present Main Platform Window
        if !main_is_minimized {
            frame_present(app, wd)
        }
    }

    // Cleanup
    err :: vk.vkDeviceWaitIdle(app.device)
    check_vk_result(err)
    imgui_impl_vulkan.shutdown(g)
    imgui_impl_window.shutdown(io, bd)
    imgui_demo.free_demo_state(&demo)
    imgui.destroy_context(g)

    cleanup_vulkan_window(app, &app.main_window_data)
    cleanup_vulkan(app)

    window.close(win)

    return 0
}

/*
 * Helper functions
 *
 * The window's event handler, upstream's WndProc
 * You can read the io.want_capture_mouse, io.want_capture_keyboard flags to tell if Dear ImGui wants to use your
 * inputs.
 * - When io.want_capture_mouse is true, do not dispatch mouse input data to your main application, or clear/overwrite
 *   your copy of the mouse data.
 * - When io.want_capture_keyboard is true, do not dispatch keyboard input data to your main application, or
 *   clear/overwrite your copy of the keyboard data.
 * Generally you may always pass all inputs to Dear ImGui, and hide them from your application based on those two flags.
 */
/**
 * Give an event to the window backend, and make the swap chain anew when the window's size changed (or it came back
 * from being minimized while the swap chain waited to be made anew).
 *
 * @return False when the window was asked to close (upstream's WM_DESTROY quits), true otherwise.
 */
handle_event :: fn(
    app : ptr[mut App],
    g : ptr[mut imgui.ImGuiContext],
    win : ptr[mut window.Window],
    event : window.Event
) -> bool {
    imgui_impl_window.process_event(imgui.get_io(g), event)

    match event {
        // Upstream's WM_SIZE, which comes on a restore too
        case Resized(_) => resize_swap_chain(app, g, win)
        case Restored => resize_swap_chain(app, g, win)
        case CloseRequested => return false
        // Upstream's WM_SYSCOMMAND turns off the Alt application menu; std/window has none
        case _ => {}
    }
    return true
}

/** Resize swap chain, if the window's drawing area isn't the swap chain's size or the swap chain is out of date. */
resize_swap_chain :: fn(app : ptr[mut App], g : ptr[mut imgui.ImGuiContext], win : ptr[mut window.Window]) {
    if cast[rawptr](app.device) == null || window.is_minimized(win) {
        return void
    }
    size :: window.size(win)
    fb_width :: cast[i32](size.width)
    fb_height :: cast[i32](size.height)
    wd :: &app.main_window_data
    if fb_width > 0 && fb_height > 0 && (app.swap_chain_rebuild || wd.Width != fb_width || wd.Height != fb_height) {
        imgui_impl_vulkan.set_min_image_count(g, app.min_image_count)
        imgui_impl_vulkan.h_create_or_resize_window(
            g,
            app.instance,
            app.physical_device,
            app.device,
            wd,
            app.queue_family,
            app.allocator,
            fb_width,
            fb_height,
            app.min_image_count,
            0
        )
        wd.FrameIndex = 0
        app.swap_chain_rebuild = false
    }
}
