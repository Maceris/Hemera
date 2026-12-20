package imgui_impl_vulkan

import runtime from "base:runtime"
import memory from "std:memory"
import imgui from "vendor:imgui"
import vulkan as vk from "vendor:vulkan"

/*
 * Internal / Miscellaneous Vulkan Helpers, upstream's ImGui_ImplVulkanH_*: used by the example. Used by
 * multi-viewport features. PROBABLY NOT used by your own engine/app.
 *
 * You probably do NOT need to use or care about those functions.
 * WE DO NOT PROVIDE STRONG GUARANTEES OF BACKWARD/FORWARD COMPATIBILITY.
 * Those functions only exist because:
 *   1) they facilitate the readability and maintenance of the multiple main.cpp example files.
 *   2) the multi-viewport / platform window implementation needs them internally.
 * Your engine/app will likely _already_ have code to set up all that stuff (swap chain, render pass, frame buffers,
 * etc.). The h_* functions should NOT interact with any of the state used by the regular functions.
 */

/** Whether all of imgui_impl_vulkan_helpers.hsc is ported. */
IMGUI_IMPL_VULKAN_HELPERS_PORTED :: true

/**
 * Helper structure to hold the data needed by one rendering frame
 * (Used by example's main.cpp. Used by multi-viewport features. Probably NOT used by your own engine/app.)
 */
HFrame :: struct {
    CommandPool    : vk.VkCommandPool,
    CommandBuffer  : vk.VkCommandBuffer,
    Fence          : vk.VkFence,
    Backbuffer     : vk.VkImage,
    BackbufferView : vk.VkImageView,
    Framebuffer    : vk.VkFramebuffer,
}

/** The semaphores one frame in flight waits on and signals. */
HFrameSemaphores :: struct {
    ImageAcquiredSemaphore : vk.VkSemaphore,
    RenderCompleteSemaphore : vk.VkSemaphore,
}

/**
 * Helper structure to hold the data needed by one rendering context into one OS window
 * (Used by example's main.cpp. Used by multi-viewport features. Probably NOT used by your own engine/app.)
 * Its defaults are upstream's constructor's.
 */
HWindow :: struct {
    // Input
    UseDynamicRendering : bool,
    /** Surface created and destroyed by caller. */
    Surface : vk.VkSurfaceKHR,
    SurfaceFormat : vk.VkSurfaceFormatKHR,
    /**
     * Upstream: VK_PRESENT_MODE_MAX_ENUM_KHR, to ensure we get an error if user doesn't set this; vendor:vulkan's
     * enum has no MAX_ENUM, so None stands for it.
     */
    PresentMode : vk.VkPresentModeKHR?,
    /**
     * RenderPass creation: main attachment description. A format of VK_FORMAT_UNDEFINED will automatically use
     * SurfaceFormat.format.
     */
    AttachmentDesc : vk.VkAttachmentDescription = vk.VkAttachmentDescription.{
        format = .VK_FORMAT_UNDEFINED,
        samples = vk.VK_SAMPLE_COUNT_1_BIT,
        loadOp = .VK_ATTACHMENT_LOAD_OP_CLEAR,
        storeOp = .VK_ATTACHMENT_STORE_OP_STORE,
        stencilLoadOp = .VK_ATTACHMENT_LOAD_OP_DONT_CARE,
        stencilStoreOp = .VK_ATTACHMENT_STORE_OP_DONT_CARE,
        initialLayout = .VK_IMAGE_LAYOUT_UNDEFINED,
        finalLayout = .VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
    },
    /** RenderPass creation: clear value when using VK_ATTACHMENT_LOAD_OP_CLEAR. */
    ClearValue : vk.VkClearValue,

    // Internal
    /** Generally same as passed to h_create_or_resize_window() */
    Width      : i32,
    Height     : i32,
    Swapchain  : vk.VkSwapchainKHR,
    RenderPass : vk.VkRenderPass,
    /** Current frame being rendered to (0 <= FrameIndex < FrameInFlightCount) */
    FrameIndex : u32,
    /**
     * Number of simultaneous in-flight frames (returned by vkGetSwapchainImagesKHR, usually derived from
     * min_image_count)
     */
    ImageCount : u32,
    /** Number of simultaneous in-flight frames + 1, to be able to use it in vkAcquireNextImageKHR */
    SemaphoreCount : u32,
    /** Current set of swapchain wait semaphores we're using (needs to be distinct from per frame data) */
    SemaphoreIndex : u32,
    Frames : HFrame[..],
    FrameSemaphores : HFrameSemaphores[..],
}

/*
 * Upstream: the helpers' check_vk_result reads the current context, so the h_* functions that report a call's result
 * take the context as an optional first parameter.
 */
/**
 * Hand a Vulkan call's result to g's backend's InitInfo.CheckVkResultFn, as check_vk_result does; nothing happens
 * without a context, a backend or a function, as upstream's.
 *
 * @param g The context, or None.
 * @param err The call's result, every one of them (the function decides what's a failure).
 */
h_check_vk_result :: fn(g : ptr[mut imgui.ImGuiContext]?, err : vk.VkResult) {
    match g {
        case Some(context) => check_vk_result(context, err)
        case None => {}
    }
}

/**
 * Pick the swap chain's format: the first of request_formats, in their order, that the surface has with
 * request_color_space, else the surface's first format. A surface with one format gets it whatever was asked.
 *
 * @param physical_device A device the surface can be presented from.
 * @param surface The surface, made by the caller.
 * @param request_formats The formats wanted, most wanted first; not empty (asserts).
 * @param request_color_space The color space they're wanted in, usually VK_COLOR_SPACE_SRGB_NONLINEAR_KHR.
 * @return One of the surface's own formats, as it reports it.
 */
h_select_surface_format :: fn(
    physical_device : vk.VkPhysicalDevice,
    surface : vk.VkSurfaceKHR,
    request_formats : vk.VkFormat[],
    request_color_space : vk.VkColorSpaceKHR
) -> vk.VkSurfaceFormatKHR {
    // Upstream asserts g_FunctionsLoaded, which is always true here: vendor:vulkan links the loader
    assert(request_formats.count > 0, "no formats requested")

    /*
     * Per Spec Format and View Format are expected to be the same unless VK_IMAGE_CREATE_MUTABLE_BIT was set at image
     * creation. Assuming that the default behavior is without setting this bit, there is no need for separate
     * Swapchain image and image view format. Additionally several new color spaces were introduced with Vulkan Spec
     * v1.0.40, hence we must make sure that a format with the most widely available color space,
     * VK_COLOR_SPACE_SRGB_NONLINEAR_KHR, is found and used.
     */
    avail_count : u32 = 0
    _ = vk.vkGetPhysicalDeviceSurfaceFormatsKHR(physical_device, surface, &avail_count, null)
    avail_format, _ :: runtime.new_array(vk.VkSurfaceFormatKHR, cast[usize](avail_count))
    defer runtime.free_array(avail_format)
    // Upstream reads avail_format[0] whatever the count; a surface always has a format
    assert(avail_format.count > 0, "the surface has no formats")
    _ = vk.vkGetPhysicalDeviceSurfaceFormatsKHR(physical_device, surface, &avail_count, &avail_format[0])

    // When requesting several formats, the first found will be used
    if avail_count > 1 {
        for request_format in request_formats {
            for avail in avail_format {
                if avail.format == request_format && avail.colorSpace == request_color_space {
                    return avail
                }
            }
        }
    }

    // If none of the requested image formats could be found, use the first available
    return avail_format[0]
}

/**
 * Pick the swap chain's present mode: the first of request_modes, in their order, that the surface has.
 *
 * @param physical_device A device the surface can be presented from.
 * @param surface The surface, made by the caller.
 * @param request_modes The modes wanted, most wanted first; not empty (asserts).
 * @return That mode, or VK_PRESENT_MODE_FIFO_KHR when the surface has none of them, which every surface has.
 */
h_select_present_mode :: fn(
    physical_device : vk.VkPhysicalDevice,
    surface : vk.VkSurfaceKHR,
    request_modes : vk.VkPresentModeKHR[]
) -> vk.VkPresentModeKHR {
    // Upstream asserts g_FunctionsLoaded, which is always true here: vendor:vulkan links the loader
    assert(request_modes.count > 0, "no present modes requested")

    // Request a certain mode and confirm that it is available. If not use VK_PRESENT_MODE_FIFO_KHR which is mandatory
    avail_count : u32 = 0
    _ = vk.vkGetPhysicalDeviceSurfacePresentModesKHR(physical_device, surface, &avail_count, null)
    avail_modes, _ :: runtime.new_array(vk.VkPresentModeKHR, cast[usize](avail_count))
    defer runtime.free_array(avail_modes)
    if avail_modes.count > 0 {
        _ = vk.vkGetPhysicalDeviceSurfacePresentModesKHR(physical_device, surface, &avail_count, &avail_modes[0])
    }
    /*
     * for (uint32_t avail_i = 0; avail_i < avail_count; avail_i++)
     *    printf("[vulkan] avail_modes[%d] = %d\n", avail_i, avail_modes[avail_i]);
     */

    for request_mode in request_modes {
        for avail_mode in avail_modes {
            if request_mode == avail_mode {
                return request_mode
            }
        }
    }

    // Always available
    return .VK_PRESENT_MODE_FIFO_KHR
}

/**
 * Pick a physical device: the instance's first discrete GPU, else its first device. Upstream's require_descriptor_heap
 * parameter isn't ported, with descriptor heap mode.
 *
 * @param g The context whose backend's InitInfo.CheckVkResultFn hears of a call that fails, as upstream's current
 *     context; None (as before the context is made) or a context with no backend, and a failure goes unheard.
 * @param instance The instance; one with no devices asserts, as upstream's.
 * @return The device, a handle the instance owns (not destroyed by the caller).
 */
h_select_physical_device :: fn(g : ptr[mut imgui.ImGuiContext]?, instance : vk.VkInstance) -> vk.VkPhysicalDevice {
    gpu_count : u32 = 0
    err := vk.vkEnumeratePhysicalDevices(instance, &gpu_count, null)
    h_check_vk_result(g, err)
    assert(gpu_count > 0, "the instance has no physical devices")

    gpus, _ :: runtime.new_array(vk.VkPhysicalDevice, cast[usize](gpu_count))
    defer runtime.free_array(gpus)
    // Bounds: gpu_count > 0 above, but the array's count is what's proven
    assert(gpus.count > 0, "the instance has no physical devices")
    err = vk.vkEnumeratePhysicalDevices(instance, &gpu_count, &gpus[0])
    h_check_vk_result(g, err)

    /*
     * If a number >1 of GPUs got reported, find discrete GPU if present, or use first one available. This covers most
     * common cases (multi-gpu/integrated+dedicated graphics). Handling more complicated setups (multiple dedicated
     * GPUs) is out of scope of this sample.
     */
    fallback : vk.VkPhysicalDevice? = null
    for device in gpus {
        device_properties : vk.VkPhysicalDeviceProperties
        vk.vkGetPhysicalDeviceProperties(device, &device_properties)

        if device_properties.deviceType == .VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU {
            return device
        }
        if fallback is_none {
            fallback = device
        }
    }
    return fallback or_else gpus[0]
}

/**
 * Pick the queue family to draw and present with.
 *
 * @param physical_device The device.
 * @return The index of its first queue family with VK_QUEUE_GRAPHICS_BIT, or 0xFFFFFFFF (upstream's (uint32_t)-1) when
 *     it has none.
 */
h_select_queue_family_index :: fn(physical_device : vk.VkPhysicalDevice) -> u32 {
    count : u32 = 0
    vk.vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &count, null)
    queues_properties, _ :: runtime.new_array(vk.VkQueueFamilyProperties, cast[usize](count))
    defer runtime.free_array(queues_properties)
    if queues_properties.count == 0 {
        return 0xFFFFFFFF
    }
    vk.vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &count, &queues_properties[0])
    for properties, i in queues_properties {
        if properties.queueFlags & vk.VK_QUEUE_GRAPHICS_BIT != 0 {
            return cast[u32](i)
        }
    }
    return 0xFFFFFFFF
}

/**
 * Make each of wd's frames its command pool, primary command buffer and fence (made signaled), and each of its frame
 * semaphores its two semaphores. Called after h_create_window_swap_chain, which sized Frames and FrameSemaphores.
 *
 * @param g The context whose backend's InitInfo.CheckVkResultFn hears of a call that fails, as upstream's current
 *     context; None (as before the context is made) or a context with no backend, and a failure goes unheard.
 * @param physical_device Not VK_NULL_HANDLE (asserts); otherwise unused.
 * @param device The device to make them on; not VK_NULL_HANDLE (asserts).
 * @param wd The window, whose Frames (ImageCount of them) and FrameSemaphores (SemaphoreCount) are filled.
 * @param queue_family The queue family the command pools are for.
 * @param allocator Vulkan's allocation callbacks, or None for its own.
 */
h_create_window_command_buffers :: fn(
    g : ptr[mut imgui.ImGuiContext]?,
    physical_device : vk.VkPhysicalDevice,
    device : vk.VkDevice,
    wd : ptr[mut HWindow],
    queue_family : u32,
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    assert(cast[rawptr](physical_device) != null && cast[rawptr](device) != null, "no physical device or device")

    // Create Command Buffers
    err : vk.VkResult
    for i in 0..<wd.ImageCount {
        // Bounds: ImageCount is Frames' count, which h_create_window_swap_chain made it
        if cast[usize](i) >= wd.Frames.count {
            break
        }
        fd :: &wd.Frames[cast[usize](i)]
        {
            info := vk.VkCommandPoolCreateInfo.{flags = 0, queueFamilyIndex = queue_family}
            err = vk.vkCreateCommandPool(device, &info, allocator, &fd.CommandPool)
            h_check_vk_result(g, err)
        }
        {
            info := vk.VkCommandBufferAllocateInfo.{
                commandPool = fd.CommandPool,
                level = .VK_COMMAND_BUFFER_LEVEL_PRIMARY,
                commandBufferCount = 1,
            }
            err = vk.vkAllocateCommandBuffers(device, &info, &fd.CommandBuffer)
            h_check_vk_result(g, err)
        }
        {
            info := vk.VkFenceCreateInfo.{flags = vk.VK_FENCE_CREATE_SIGNALED_BIT}
            err = vk.vkCreateFence(device, &info, allocator, &fd.Fence)
            h_check_vk_result(g, err)
        }
    }

    for i in 0..<wd.SemaphoreCount {
        // Bounds: SemaphoreCount is FrameSemaphores' count, which h_create_window_swap_chain made it
        if cast[usize](i) >= wd.FrameSemaphores.count {
            break
        }
        fsd :: &wd.FrameSemaphores[cast[usize](i)]
        {
            info := vk.VkSemaphoreCreateInfo.{}
            err = vk.vkCreateSemaphore(device, &info, allocator, &fsd.ImageAcquiredSemaphore)
            h_check_vk_result(g, err)
            err = vk.vkCreateSemaphore(device, &info, allocator, &fsd.RenderCompleteSemaphore)
            h_check_vk_result(g, err)
        }
    }
}

/**
 * How many swap chain images a present mode needs.
 *
 * @return 3 for VK_PRESENT_MODE_MAILBOX_KHR, 2 for VK_PRESENT_MODE_FIFO_KHR and VK_PRESENT_MODE_FIFO_RELAXED_KHR, 1 for
 *     VK_PRESENT_MODE_IMMEDIATE_KHR; any other mode asserts (and gives 1 without asserts).
 */
h_get_min_image_count_from_present_mode :: fn(present_mode : vk.VkPresentModeKHR) -> i32 {
    if present_mode == .VK_PRESENT_MODE_MAILBOX_KHR {
        return 3
    }
    if present_mode == .VK_PRESENT_MODE_FIFO_KHR || present_mode == .VK_PRESENT_MODE_FIFO_RELAXED_KHR {
        return 2
    }
    if present_mode == .VK_PRESENT_MODE_IMMEDIATE_KHR {
        return 1
    }
    assert(false, "a present mode with no image count")
    return 1
}

/**
 * Make wd's swap chain anew, with its images' views, and unless UseDynamicRendering its render pass and framebuffers.
 * Also destroy old swap chain and in-flight frames data, if any: it waits for the device to be idle first, and the old
 * swap chain is passed to the new one as its oldSwapchain before it's destroyed. The frames' command buffers aren't
 * made: h_create_window_command_buffers does that (h_create_or_resize_window calls both).
 *
 * @param g The context whose backend's InitInfo.CheckVkResultFn hears of a call that fails, as upstream's current
 *     context; None (as before the context is made) or a context with no backend, and a failure goes unheard.
 * @param physical_device The device the surface is presented from.
 * @param device The device to make them on.
 * @param wd The window: its Surface, SurfaceFormat and PresentMode set (a PresentMode of None asserts when
 *     min_image_count is 0), and AttachmentDesc for the render pass. Width and Height become the swap chain's extent;
 *     ImageCount the swap chain's image count (at most 15, asserts), SemaphoreCount one more; Frames and
 *     FrameSemaphores are made that long, zeroed but for each frame's Backbuffer and BackbufferView (and Framebuffer).
 * @param allocator Vulkan's allocation callbacks, or None for its own.
 * @param w The width wanted, in pixels, used when the surface leaves the extent to the swap chain (Win32's doesn't:
 *     its extent is the window's client area).
 * @param h The height wanted, as w.
 * @param min_image_count The fewest images wanted; 0 for what the present mode needs
 *     (h_get_min_image_count_from_present_mode). Clamped to the surface's range.
 * @param image_usage Usage the images get beside VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT, e.g.
 *     VK_IMAGE_USAGE_TRANSFER_SRC_BIT to read them back; usually 0.
 */
h_create_window_swap_chain :: fn(
    g : ptr[mut imgui.ImGuiContext]?,
    physical_device : vk.VkPhysicalDevice,
    device : vk.VkDevice,
    wd : ptr[mut HWindow],
    allocator : ptr[vk.VkAllocationCallbacks]?,
    w : i32,
    h : i32,
    min_image_count : u32,
    image_usage : vk.VkImageUsageFlags
) {
    // What the create infos point at
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    err : vk.VkResult
    old_swapchain :: wd.Swapchain
    wd.Swapchain = cast[vk.VkSwapchainKHR](0)
    err = vk.vkDeviceWaitIdle(device)
    h_check_vk_result(g, err)

    /*
     * We don't use h_destroy_window() because we want to preserve the old swapchain to create the new one.
     * Destroy old Framebuffer
     */
    for &fd in wd.Frames {
        h_destroy_frame(device, fd, allocator)
    }
    for &fsd in wd.FrameSemaphores {
        h_destroy_frame_semaphores(device, fsd, allocator)
    }
    runtime.array_free(&wd.Frames)
    runtime.array_free(&wd.FrameSemaphores)
    wd.ImageCount = 0
    if cast[u64](wd.RenderPass) != 0 {
        vk.vkDestroyRenderPass(device, wd.RenderPass, allocator)
    }

    // If min image count was not specified, request different count of images dependent on selected present mode
    image_count_wanted := min_image_count
    if image_count_wanted == 0 {
        present_mode :: wd.PresentMode or_else {
            assert(false, "HWindow.PresentMode isn't set")
            return void
        }
        image_count_wanted = cast[u32](h_get_min_image_count_from_present_mode(present_mode))
    }

    // Create Swapchain
    {
        cap : vk.VkSurfaceCapabilitiesKHR
        err = vk.vkGetPhysicalDeviceSurfaceCapabilitiesKHR(physical_device, wd.Surface, &cap)
        h_check_vk_result(g, err)

        info := vk.VkSwapchainCreateInfoKHR.{}
        info.surface = wd.Surface
        info.minImageCount = image_count_wanted
        info.imageFormat = wd.SurfaceFormat.format
        info.imageColorSpace = wd.SurfaceFormat.colorSpace
        info.imageArrayLayers = 1
        info.imageUsage = vk.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | image_usage
        // Assume that graphics family == present family
        info.imageSharingMode = .VK_SHARING_MODE_EXCLUSIVE
        info.preTransform = if (cap.supportedTransforms & vk.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR) != 0 {
            vk.VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR
        }
        else {
            cap.currentTransform
        }
        if (cap.supportedCompositeAlpha & vk.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR) != 0 {
            info.compositeAlpha = vk.VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR
        }
        else if (cap.supportedCompositeAlpha & vk.VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR) != 0 {
            info.compositeAlpha = vk.VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR
        }
        else {
            assert(false, "No supported composite alpha mode found!")
        }
        // Upstream passes VK_PRESENT_MODE_MAX_ENUM_KHR when it isn't set, which vkCreateSwapchainKHR rejects
        info.presentMode = wd.PresentMode or_else {
            assert(false, "HWindow.PresentMode isn't set")
            return void
        }
        info.clipped = true
        info.oldSwapchain = old_swapchain
        if info.minImageCount < cap.minImageCount {
            info.minImageCount = cap.minImageCount
        }
        else if cap.maxImageCount != 0 && info.minImageCount > cap.maxImageCount {
            info.minImageCount = cap.maxImageCount
        }
        if cap.currentExtent.width == 0xffffffff {
            wd.Width = w
            wd.Height = h
            info.imageExtent.width = cast[u32](w)
            info.imageExtent.height = cast[u32](h)
        }
        else {
            wd.Width = cast[i32](cap.currentExtent.width)
            wd.Height = cast[i32](cap.currentExtent.height)
            info.imageExtent.width = cap.currentExtent.width
            info.imageExtent.height = cap.currentExtent.height
        }
        err = vk.vkCreateSwapchainKHR(device, &info, allocator, &wd.Swapchain)
        h_check_vk_result(g, err)
        err = vk.vkGetSwapchainImagesKHR(device, wd.Swapchain, &wd.ImageCount, null)
        h_check_vk_result(g, err)
        backbuffers : vk.VkImage[16]
        assert(wd.ImageCount >= image_count_wanted, "fewer swap chain images than asked for")
        assert(cast[usize](wd.ImageCount) < backbuffers.count, "more swap chain images than the helpers keep")
        err = vk.vkGetSwapchainImagesKHR(device, wd.Swapchain, &wd.ImageCount, &backbuffers[0])
        h_check_vk_result(g, err)

        wd.SemaphoreCount = wd.ImageCount + 1
        runtime.array_resize(&wd.Frames, cast[usize](wd.ImageCount))
        runtime.array_resize(&wd.FrameSemaphores, cast[usize](wd.SemaphoreCount))
        for &fd, i in wd.Frames {
            fd^ = HFrame.{}
            // Bounds: ImageCount < backbuffers.count, asserted above, but Frames' count is what's proven here
            if i < backbuffers.count {
                fd.Backbuffer = backbuffers[i]
            }
        }
        for &fsd in wd.FrameSemaphores {
            fsd^ = HFrameSemaphores.{}
        }
    }
    if cast[u64](old_swapchain) != 0 {
        vk.vkDestroySwapchainKHR(device, old_swapchain, allocator)
    }

    // Create the Render Pass
    if wd.UseDynamicRendering == false {
        attachment :: memory.new_value(wd.AttachmentDesc, from_frame)
        if attachment.format == .VK_FORMAT_UNDEFINED {
            attachment.format = wd.SurfaceFormat.format
        }
        color_attachment :: memory.new_value(
            vk.VkAttachmentReference.{attachment = 0, layout = .VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL},
            from_frame
        )
        subpass :: memory.new_value(
            vk.VkSubpassDescription.{
                pipelineBindPoint = .VK_PIPELINE_BIND_POINT_GRAPHICS,
                colorAttachmentCount = 1,
                pColorAttachments = color_attachment,
            },
            from_frame
        )
        dependency :: memory.new_value(
            vk.VkSubpassDependency.{
                srcSubpass = vk.VK_SUBPASS_EXTERNAL,
                dstSubpass = 0,
                srcStageMask = vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                dstStageMask = vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                srcAccessMask = 0,
                dstAccessMask = vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
            },
            from_frame
        )
        info := vk.VkRenderPassCreateInfo.{
            attachmentCount = 1,
            pAttachments = attachment,
            subpassCount = 1,
            pSubpasses = subpass,
            dependencyCount = 1,
            pDependencies = dependency,
        }
        err = vk.vkCreateRenderPass(device, &info, allocator, &wd.RenderPass)
        h_check_vk_result(g, err)

        /*
         * We do not create a pipeline by default as this is also used by examples' main.cpp,
         * but secondary viewport in multi-viewport mode may want to create one with:
         */
        /*
         * ImGui_ImplVulkan_CreatePipeline(device, allocator, VK_NULL_HANDLE, wd->RenderPass, VK_SAMPLE_COUNT_1_BIT,
         * &wd->Pipeline, v->Subpass);
         */
    }

    // Create The Image Views
    {
        info := vk.VkImageViewCreateInfo.{}
        info.viewType = .VK_IMAGE_VIEW_TYPE_2D
        info.format = wd.SurfaceFormat.format
        info.components.r = .VK_COMPONENT_SWIZZLE_R
        info.components.g = .VK_COMPONENT_SWIZZLE_G
        info.components.b = .VK_COMPONENT_SWIZZLE_B
        info.components.a = .VK_COMPONENT_SWIZZLE_A
        image_range :: vk.VkImageSubresourceRange.{
            aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT,
            baseMipLevel = 0,
            levelCount = 1,
            baseArrayLayer = 0,
            layerCount = 1,
        }
        info.subresourceRange = image_range
        for &fd in wd.Frames {
            info.image = fd.Backbuffer
            err = vk.vkCreateImageView(device, &info, allocator, &fd.BackbufferView)
            h_check_vk_result(g, err)
        }
    }

    // Create Framebuffer
    if wd.UseDynamicRendering == false {
        attachment :: memory.new_value(vk.VkImageView[1].{}, from_frame)
        info := vk.VkFramebufferCreateInfo.{}
        info.renderPass = wd.RenderPass
        info.attachmentCount = 1
        info.pAttachments = &attachment[0]
        info.width = cast[u32](wd.Width)
        info.height = cast[u32](wd.Height)
        info.layers = 1
        for &fd in wd.Frames {
            attachment[0] = fd.BackbufferView
            err = vk.vkCreateFramebuffer(device, &info, allocator, &fd.Framebuffer)
            h_check_vk_result(g, err)
        }
    }
}

/*
 * Create or resize window
 * - 2025/09/26: v1.92.4 added a trailing 'VkImageUsageFlags image_usage' parameter which is usually
 *   VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT.
 * - 2026/11/10: v1.93.1 removed a bunch of code transitioning swapchain image layout from `VK_IMAGE_LAYOUT_UNDEFINED`
 *   to `VK_IMAGE_LAYOUT_PRESENT_SRC_KHR`. (#9496)
 */
/**
 * Make wd's swap chain and everything that goes with it, or make them anew at a new size: h_create_window_swap_chain,
 * then h_create_window_command_buffers.
 *
 * @param g The context whose backend's InitInfo.CheckVkResultFn hears of a call that fails, as upstream's current
 *     context; None (as before the context is made) or a context with no backend, and a failure goes unheard.
 * @param instance Unused, as upstream's.
 * @param physical_device The device the surface is presented from.
 * @param device The device to make them on.
 * @param wd The window: its Surface (not VK_NULL_HANDLE, asserts), SurfaceFormat and PresentMode set by the caller.
 * @param queue_family The queue family the frames' command pools are for, which must be able to present to the
 *     surface.
 * @param allocator Vulkan's allocation callbacks, or None for its own.
 * @param width The width wanted, in pixels, where the surface leaves it to the swap chain.
 * @param height The height wanted, as width.
 * @param min_image_count The fewest swap chain images wanted; 0 for what the present mode needs.
 * @param image_usage Usage the images get beside VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT; usually 0.
 */
h_create_or_resize_window :: fn(
    g : ptr[mut imgui.ImGuiContext]?,
    instance : vk.VkInstance,
    physical_device : vk.VkPhysicalDevice,
    device : vk.VkDevice,
    wd : ptr[mut HWindow],
    queue_family : u32,
    allocator : ptr[vk.VkAllocationCallbacks]?,
    width : i32,
    height : i32,
    min_image_count : u32,
    image_usage : vk.VkImageUsageFlags
) {
    // Upstream asserts g_FunctionsLoaded, which is always true here: vendor:vulkan links the loader
    assert(cast[u64](wd.Surface) != 0, "HWindow.Surface isn't set")

    h_create_window_swap_chain(g, physical_device, device, wd, allocator, width, height, min_image_count, image_usage)
    h_create_window_command_buffers(g, physical_device, device, wd, queue_family, allocator)
}

/**
 * Destroy what h_create_or_resize_window made for wd, after waiting for the device to be idle: each frame's objects,
 * the semaphores, the render pass and the swap chain; Frames and FrameSemaphores are freed, and the handles and counts
 * zeroed. wd's Surface isn't destroyed: the caller made it and destroys it, after this.
 *
 * @param instance Unused, as upstream's.
 * @param device The device they were made on.
 * @param wd The window; one never made, or destroyed already, is left as it is.
 * @param allocator The allocation callbacks they were made with, or None.
 */
h_destroy_window :: fn(
    instance : vk.VkInstance,
    device : vk.VkDevice,
    wd : ptr[mut HWindow],
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    // FIXME: We could wait on the Queue if we had the queue in wd-> (otherwise VulkanH functions can't use globals)
    _ = vk.vkDeviceWaitIdle(device)
    // vkQueueWaitIdle(bd->Queue);

    for &fd in wd.Frames {
        h_destroy_frame(device, fd, allocator)
    }
    for &fsd in wd.FrameSemaphores {
        h_destroy_frame_semaphores(device, fsd, allocator)
    }
    runtime.array_free(&wd.Frames)
    runtime.array_free(&wd.FrameSemaphores)
    vk.vkDestroyRenderPass(device, wd.RenderPass, allocator)
    vk.vkDestroySwapchainKHR(device, wd.Swapchain, allocator)
    wd.RenderPass = cast[vk.VkRenderPass](0)
    wd.Swapchain = cast[vk.VkSwapchainKHR](0)
    wd.Width = 0
    wd.Height = 0
    wd.FrameIndex = 0
    wd.ImageCount = 0
    wd.SemaphoreCount = 0
    wd.SemaphoreIndex = 0
    /*
     * v1.92.6 (~2026-01-16): because wd->Surface is user provided we don't attempt to destroy it ourself.
     * vkDestroySurfaceKHR(instance, wd->Surface, allocator);
     */
}

/**
 * Destroy a frame's fence, command buffer and pool, back buffer view and framebuffer; the fence, buffer and pool
 * handles are zeroed (the view's and framebuffer's aren't, as upstream's). The back buffer image is the swap chain's.
 *
 * @param device The device they were made on, idle as far as they're concerned.
 * @param fd The frame; VK_NULL_HANDLE members are skipped by Vulkan.
 * @param allocator The allocation callbacks they were made with, or None.
 */
h_destroy_frame :: fn(device : vk.VkDevice, fd : ptr[mut HFrame], allocator : ptr[vk.VkAllocationCallbacks]?) {
    vk.vkDestroyFence(device, fd.Fence, allocator)
    vk.vkFreeCommandBuffers(device, fd.CommandPool, 1, &fd.CommandBuffer)
    vk.vkDestroyCommandPool(device, fd.CommandPool, allocator)
    fd.Fence = cast[vk.VkFence](0)
    fd.CommandBuffer = cast[vk.VkCommandBuffer](null)
    fd.CommandPool = cast[vk.VkCommandPool](0)

    vk.vkDestroyImageView(device, fd.BackbufferView, allocator)
    vk.vkDestroyFramebuffer(device, fd.Framebuffer, allocator)
}

/**
 * Destroy a frame's two semaphores, and zero their handles.
 *
 * @param device The device they were made on, no longer waiting on them.
 * @param fsd The frame's semaphores; VK_NULL_HANDLE ones are skipped by Vulkan.
 * @param allocator The allocation callbacks they were made with, or None.
 */
h_destroy_frame_semaphores :: fn(
    device : vk.VkDevice,
    fsd : ptr[mut HFrameSemaphores],
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    vk.vkDestroySemaphore(device, fsd.ImageAcquiredSemaphore, allocator)
    vk.vkDestroySemaphore(device, fsd.RenderCompleteSemaphore, allocator)
    fsd.ImageAcquiredSemaphore = cast[vk.VkSemaphore](0)
    fsd.RenderCompleteSemaphore = cast[vk.VkSemaphore](0)
}

/**
 * Destroy the render buffers (vertex and index buffers) of every viewport the backend has data for, in g's platform
 * IO; their ViewportData stays.
 *
 * @param g The context whose viewports they are.
 * @param device The device they were made on, idle as far as they're concerned.
 * @param allocator The allocation callbacks they were made with, or None.
 */
h_destroy_all_viewports_render_buffers :: fn(
    g : ptr[mut imgui.ImGuiContext],
    device : vk.VkDevice,
    allocator : ptr[vk.VkAllocationCallbacks]?
) {
    platform_io :: imgui.get_platform_io(g)
    for viewport in platform_io.viewports {
        if viewport.renderer_user_data != null {
            vd :: cast[ptr[mut ViewportData]](viewport.renderer_user_data)
            destroy_window_render_buffers(device, &vd.RenderBuffers, allocator)
        }
    }
}

/**
 * Access to Vulkan objects associated with a viewport (e.g. to export a screenshot).
 *
 * @param viewport The viewport.
 * @return Its HWindow, inside the backend's ViewportData for it (good until the backend destroys that), or None when
 *     the backend has no data for it.
 */
h_get_window_data_from_viewport :: fn(viewport : ptr[mut imgui.ImGuiViewport]) -> ptr[mut HWindow]? {
    if viewport.renderer_user_data == null {
        return null
    }
    vd :: cast[ptr[mut ViewportData]](viewport.renderer_user_data)
    return &vd.Window
}
