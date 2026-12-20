package imgui_impl_vulkan

import runtime from "base:runtime"
import memory from "std:memory"
import imgui from "vendor:imgui"
import vulkan as vk from "vendor:vulkan"

/*
 * MULTI-VIEWPORT / PLATFORM INTERFACE SUPPORT
 * This is an _advanced_ and _optional_ feature, allowing the backend to create and handle multiple viewports
 * simultaneously. If you are new to Dear ImGui or creating a new binding for Dear ImGui, it is recommended that you
 * completely ignore this section at first.
 */

/** Whether all of imgui_impl_vulkan_viewports.hsc is ported. */
IMGUI_IMPL_VULKAN_VIEWPORTS_PORTED :: true

/**
 * platform_io.renderer_create_window: a surface on the viewport's platform window (platform_io's
 * platform_create_vk_surface), and an HWindow with its swap chain, render pass, frames and semaphores
 * (h_create_or_resize_window) at the viewport's size, kept in a new ViewportData in the viewport's renderer_user_data.
 * The first viewport made also makes the pipeline every secondary viewport draws with (Data.PipelineForViewports), for
 * its surface's format with dynamic rendering, else for its render pass.
 *
 * When the surface can't be made, or the queue family can't present to it, the viewport is left with no renderer
 * data (and the surface destroyed), and the other viewport functions do nothing for it; a failed surface goes to
 * CheckVkResultFn first.
 *
 * @param viewport A viewport the platform backend made a window for, with no renderer data yet.
 */
create_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    bd :: backend_data_must(g)
    vd :: new(ViewportData)
    wd :: &vd.Window
    v :: &bd.VulkanInitInfo

    // Create surface
    platform_io :: imgui.get_platform_io(g)
    create_vk_surface :: platform_io.platform_create_vk_surface or_else {
        // Upstream calls it unchecked; init_multi_viewport_support asserts it's there when the platform has viewports
        assert(false, "Platform needs to setup the CreateVkSurface handler.")
        free(vd)
        return void
    }
    allocator : rawptr = match v.Allocator {
        case Some(callbacks) => cast[rawptr](callbacks)
        case None => null
    }
    err := cast[vk.VkResult](cast[u32](create_vk_surface(
        g,
        viewport,
        cast[rawptr](v.Instance),
        allocator,
        cast[ptr[mut u64]](&wd.Surface)
    )))
    check_vk_result(g, err)

    // Check if surface creation failed
    if err != .VK_SUCCESS || cast[u64](wd.Surface) == 0 {
        free(vd)
        return void
    }

    // Check for WSI support
    res : vk.VkBool32 = false
    _ = vk.vkGetPhysicalDeviceSurfaceSupportKHR(v.PhysicalDevice, v.QueueFamily, wd.Surface, &res)
    if !cast[bool](res) {
        // Error: no WSI support on physical device, clean up and return
        vk.vkDestroySurfaceKHR(v.Instance, wd.Surface, v.Allocator)
        free(vd)
        return void
    }
    viewport.renderer_user_data = cast[rawptr](vd)

    // Select Surface Format
    pipeline_info :: &v.PipelineInfoForViewports
    request_surface_image_formats : vk.VkFormat[..]
    defer runtime.array_free(&request_surface_image_formats)
    match pipeline_info.PipelineRenderingCreateInfo {
        case Some(rendering) => {
            match rendering.pColorAttachmentFormats {
                case Some(formats) => {
                    for format in view_of(formats, cast[usize](rendering.colorAttachmentCount)) {
                        runtime.array_add(&request_surface_image_formats, format)
                    }
                }
                case None => {}
            }
        }
        case None => {}
    }
    default_formats :: vk.VkFormat.[
        .VK_FORMAT_B8G8R8A8_UNORM,
        .VK_FORMAT_R8G8B8A8_UNORM,
        .VK_FORMAT_B8G8R8_UNORM,
        .VK_FORMAT_R8G8B8_UNORM
    ]
    for format in default_formats {
        runtime.array_add(&request_surface_image_formats, format)
    }

    request_surface_color_space :: vk.VkColorSpaceKHR.VK_COLOR_SPACE_SRGB_NONLINEAR_KHR
    wd.SurfaceFormat = h_select_surface_format(
        v.PhysicalDevice,
        wd.Surface,
        request_surface_image_formats,
        request_surface_color_space
    )

    /*
     * Select Present Mode
     * FIXME-VULKAN: Even though mailbox seems to get us maximum framerate with a single window, it halves framerate
     * with a second window etc. (w/ Nvidia and SDK 1.82.1)
     */
    present_modes :: vk.VkPresentModeKHR.[
        .VK_PRESENT_MODE_MAILBOX_KHR,
        .VK_PRESENT_MODE_IMMEDIATE_KHR,
        .VK_PRESENT_MODE_FIFO_KHR
    ]
    wd.PresentMode = h_select_present_mode(v.PhysicalDevice, wd.Surface, present_modes[0..<present_modes.count])
    // printf("[vulkan] Secondary window selected PresentMode = %d\n", wd->PresentMode);

    // Create SwapChain, RenderPass, Framebuffer, etc.
    wd.UseDynamicRendering = v.UseDynamicRendering
    wd.AttachmentDesc.loadOp = if (viewport.flags & imgui.ImGuiViewportFlags_NoRendererClear) != 0 {
        .VK_ATTACHMENT_LOAD_OP_DONT_CARE
    }
    else {
        .VK_ATTACHMENT_LOAD_OP_CLEAR
    }
    h_create_or_resize_window(
        g,
        v.Instance,
        v.PhysicalDevice,
        v.Device,
        wd,
        v.QueueFamily,
        v.Allocator,
        cast[i32](viewport.size.x),
        cast[i32](viewport.size.y),
        v.MinImageCount,
        pipeline_info.SwapChainImageUsage
    )
    vd.WindowOwned = true

    // Create pipeline (shared by all secondary viewports)
    if cast[u64](bd.PipelineForViewports) == 0 {
        if wd.UseDynamicRendering {
            /*
             * Upstream sets the sType of the info's own PipelineRenderingCreateInfo; here an info not given yet is
             * made, its sType set by vendor:vulkan.
             */
            rendering := pipeline_info.PipelineRenderingCreateInfo or_else vk.VkPipelineRenderingCreateInfo.{}
            rendering.sType = .VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO
            rendering.colorAttachmentCount = 1
            runtime.array_resize(&bd.PipelineRenderingCreateInfoColorAttachmentFormats, 1)
            bd.PipelineRenderingCreateInfoColorAttachmentFormats[0] = wd.SurfaceFormat.format
            rendering.pColorAttachmentFormats = &bd.PipelineRenderingCreateInfoColorAttachmentFormats[0]
            pipeline_info.PipelineRenderingCreateInfo = rendering
        }
        else {
            pipeline_info.RenderPass = wd.RenderPass
        }
        bd.PipelineForViewports = create_pipeline(
            g,
            v.Device,
            v.Allocator,
            cast[vk.VkPipelineCache](0),
            &v.PipelineInfoForViewports
        )
    }
}

/**
 * platform_io.renderer_destroy_window: destroy the viewport's renderer data: its HWindow (h_destroy_window, which
 * waits for the device to be idle) and surface when it owns them, as create_window's does, its render buffers, and
 * the ViewportData itself; the viewport's renderer_user_data is null after. A viewport with no data (the main
 * viewport once shutdown() freed its own) is only given a null renderer_user_data.
 *
 * @param viewport A viewport, with renderer data or none.
 */
destroy_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    /*
     * The main viewport (owned by the application) will always have RendererUserData == 0 since we didn't create the
     * data for it.
     */
    bd :: backend_data_must(g)
    if viewport.renderer_user_data != null {
        vd :: cast[ptr[mut ViewportData]](viewport.renderer_user_data)
        v :: &bd.VulkanInitInfo
        if vd.WindowOwned {
            h_destroy_window(v.Instance, v.Device, &vd.Window, v.Allocator)
            vk.vkDestroySurfaceKHR(v.Instance, vd.Window.Surface, v.Allocator)
        }
        destroy_window_render_buffers(v.Device, &vd.RenderBuffers, v.Allocator)
        free(vd)
    }
    viewport.renderer_user_data = null
}

/**
 * platform_io.renderer_set_window_size: make the viewport's swap chain anew (h_create_or_resize_window, which waits
 * for the device to be idle), at the size the surface reports, or at size where it leaves that to the swap chain.
 * Nothing for a viewport with no renderer data: the main viewport, whose swap chain is the application's.
 *
 * @param viewport The viewport resized, with renderer data or none.
 * @param size The viewport's new size, in pixels; truncated to whole pixels.
 */
set_window_size :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], size : imgui.ImVec2) {
    bd :: backend_data_must(g)
    // This is nullptr for the main viewport (which is left to the user/app to handle)
    if viewport.renderer_user_data == null {
        return void
    }
    vd :: cast[ptr[mut ViewportData]](viewport.renderer_user_data)
    v :: &bd.VulkanInitInfo
    wd :: &vd.Window
    wd.AttachmentDesc.loadOp = if (viewport.flags & imgui.ImGuiViewportFlags_NoRendererClear) != 0 {
        .VK_ATTACHMENT_LOAD_OP_DONT_CARE
    }
    else {
        .VK_ATTACHMENT_LOAD_OP_CLEAR
    }
    h_create_or_resize_window(
        g,
        v.Instance,
        v.PhysicalDevice,
        v.Device,
        &vd.Window,
        v.QueueFamily,
        v.Allocator,
        cast[i32](size.x),
        cast[i32](size.y),
        v.MinImageCount,
        v.PipelineInfoForViewports.SwapChainImageUsage
    )
}

/**
 * platform_io.renderer_render_window: acquire the viewport's next swap chain image (waiting as long as it takes),
 * wait for its frame's fence, and record and submit the viewport's draw data into it with PipelineForViewports,
 * cleared to opaque black first unless the viewport has ImGuiViewportFlags_NoRendererClear (with dynamic rendering it
 * always is). The submission waits on the frame's ImageAcquiredSemaphore and signals its RenderCompleteSemaphore and
 * fence, which swap_buffers' present waits on.
 *
 * A swap chain found out of date or suboptimal is made again at the viewport's size first thing the next call; out of
 * date, nothing is drawn this call, and swap_buffers presents nothing. Failed calls go to CheckVkResultFn. Nothing for
 * a viewport with no renderer data (the main viewport, which the application draws).
 *
 * @param viewport The viewport to draw, with its draw data from render(), and renderer data or none.
 * @param render_arg Unused: what render_platform_windows_default was given.
 */
render_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], render_arg : rawptr) {
    bd :: backend_data_must(g)
    if viewport.renderer_user_data == null {
        return void
    }
    vd :: cast[ptr[mut ViewportData]](viewport.renderer_user_data)
    wd :: &vd.Window
    v :: &bd.VulkanInitInfo
    err : vk.VkResult
    // What the begin and submit infos point at
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    if vd.SwapChainNeedRebuild || vd.SwapChainSuboptimal {
        h_create_or_resize_window(
            g,
            v.Instance,
            v.PhysicalDevice,
            v.Device,
            wd,
            v.QueueFamily,
            v.Allocator,
            cast[i32](viewport.size.x),
            cast[i32](viewport.size.y),
            v.MinImageCount,
            v.PipelineInfoForViewports.SwapChainImageUsage
        )
        vd.SwapChainNeedRebuild = false
        vd.SwapChainSuboptimal = false
    }

    // Bounds: SemaphoreIndex is below SemaphoreCount, the array's count, which the checks don't know
    if cast[usize](wd.SemaphoreIndex) >= wd.FrameSemaphores.count {
        assert(false, "imgui_impl_vulkan: the viewport's SemaphoreIndex is past its semaphores")
        return void
    }
    fsd :: &wd.FrameSemaphores[wd.SemaphoreIndex]
    {
        err = vk.vkAcquireNextImageKHR(
            v.Device,
            wd.Swapchain,
            0xFFFF_FFFF_FFFF_FFFF, // UINT64_MAX
            fsd.ImageAcquiredSemaphore,
            cast[vk.VkFence](0),
            &wd.FrameIndex
        )
        if err == .VK_ERROR_OUT_OF_DATE_KHR {
            // Since we are not going to swap this frame anyway, it's ok that recreation happens on next frame.
            vd.SwapChainNeedRebuild = true
            return void
        }
        if err == .VK_SUBOPTIMAL_KHR {
            vd.SwapChainSuboptimal = true
        }
        else {
            check_vk_result(g, err)
        }
    }
    // Bounds: the image acquired is below ImageCount, the array's count, which the checks don't know
    if cast[usize](wd.FrameIndex) >= wd.Frames.count {
        assert(false, "imgui_impl_vulkan: the swap chain gave an image past the viewport's frames")
        return void
    }
    fd :: &wd.Frames[wd.FrameIndex]
    {
        loop {
            err = vk.vkWaitForFences(v.Device, 1, &fd.Fence, true, 100)
            if err == .VK_SUCCESS {
                break
            }
            if err == .VK_TIMEOUT {
                continue
            }
            check_vk_result(g, err)
        }
        {
            err = vk.vkResetCommandPool(v.Device, fd.CommandPool, 0)
            check_vk_result(g, err)
            info := vk.VkCommandBufferBeginInfo.{}
            info.flags |= vk.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
            err = vk.vkBeginCommandBuffer(fd.CommandBuffer, &info)
            check_vk_result(g, err)
        }
        {
            clear_color :: f32.[0.0, 0.0, 0.0, 1.0]
            wd.ClearValue.color.float32 = clear_color
        }
        if v.UseDynamicRendering {
            // Transition swapchain image to a layout suitable for drawing.
            barrier := vk.VkImageMemoryBarrier.{}
            barrier.dstAccessMask = vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
            /*
             * Upstream: VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, which an image drawn for the first time since the swap chain
             * was made isn't in: it's VK_IMAGE_LAYOUT_UNDEFINED since upstream stopped transitioning new images
             * (#9496), and the validation layer reports every first frame. UNDEFINED is right from either layout, as
             * the attachment is cleared and its old contents aren't wanted.
             */
            barrier.oldLayout = .VK_IMAGE_LAYOUT_UNDEFINED
            barrier.newLayout = .VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
            barrier.image = fd.Backbuffer
            barrier.subresourceRange.aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT
            barrier.subresourceRange.levelCount = 1
            barrier.subresourceRange.layerCount = 1
            // The bindings take every array as a pointer, so an empty one still points at something
            no_memory_barrier := vk.VkMemoryBarrier.{}
            no_buffer_barrier := vk.VkBufferMemoryBarrier.{}
            vk.vkCmdPipelineBarrier(
                fd.CommandBuffer,
                vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | vk.VK_PIPELINE_STAGE_NONE,
                vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                0,
                0,
                &no_memory_barrier,
                0,
                &no_buffer_barrier,
                1,
                &barrier
            )

            attachment_info :: memory.new_value(
                vk.VkRenderingAttachmentInfo.{
                    imageView = fd.BackbufferView,
                    imageLayout = .VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                    resolveMode = vk.VK_RESOLVE_MODE_NONE,
                    loadOp = .VK_ATTACHMENT_LOAD_OP_CLEAR,
                    storeOp = .VK_ATTACHMENT_STORE_OP_STORE,
                    clearValue = wd.ClearValue,
                },
                from_frame
            )

            rendering_info := vk.VkRenderingInfo.{}
            rendering_info.renderArea.extent.width = cast[u32](wd.Width)
            rendering_info.renderArea.extent.height = cast[u32](wd.Height)
            rendering_info.layerCount = 1
            rendering_info.viewMask = 0
            rendering_info.colorAttachmentCount = 1
            rendering_info.pColorAttachments = attachment_info

            match bd.Functions.pfn_vkCmdBeginRenderingKHR {
                case Some(begin_rendering) => begin_rendering(fd.CommandBuffer, &rendering_info)
                // init asserts they're loaded with UseDynamicRendering
                case None => assert(false, "imgui_impl_vulkan: no vkCmdBeginRendering")
            }
        }
        else {
            info := vk.VkRenderPassBeginInfo.{}
            info.renderPass = wd.RenderPass
            info.framebuffer = fd.Framebuffer
            info.renderArea.extent.width = cast[u32](wd.Width)
            info.renderArea.extent.height = cast[u32](wd.Height)
            no_renderer_clear :: (viewport.flags & imgui.ImGuiViewportFlags_NoRendererClear) != 0
            info.clearValueCount = if no_renderer_clear { 0 } else { 1 }
            info.pClearValues = if no_renderer_clear { null } else { &wd.ClearValue }
            vk.vkCmdBeginRenderPass(fd.CommandBuffer, &info, .VK_SUBPASS_CONTENTS_INLINE)
        }
    }

    match viewport.draw_data {
        case Some(draw_data) => render_draw_data(g, draw_data, fd.CommandBuffer, bd.PipelineForViewports)
        // Upstream passes it unchecked; render_platform_windows_default only renders viewports Render gave draw data
        case None => assert(false, "imgui_impl_vulkan: a viewport to render with no draw data")
    }

    {
        if v.UseDynamicRendering {
            match bd.Functions.pfn_vkCmdEndRenderingKHR {
                case Some(end_rendering) => end_rendering(fd.CommandBuffer)
                case None => assert(false, "imgui_impl_vulkan: no vkCmdEndRendering")
            }

            // Transition image to a layout suitable for presentation
            barrier := vk.VkImageMemoryBarrier.{}
            barrier.srcAccessMask = vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
            barrier.oldLayout = .VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
            barrier.newLayout = .VK_IMAGE_LAYOUT_PRESENT_SRC_KHR
            barrier.image = fd.Backbuffer
            barrier.subresourceRange.aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT
            barrier.subresourceRange.levelCount = 1
            barrier.subresourceRange.layerCount = 1
            no_memory_barrier := vk.VkMemoryBarrier.{}
            no_buffer_barrier := vk.VkBufferMemoryBarrier.{}
            vk.vkCmdPipelineBarrier(
                fd.CommandBuffer,
                vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                vk.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                0,
                0,
                &no_memory_barrier,
                0,
                &no_buffer_barrier,
                1,
                &barrier
            )
        }
        else {
            vk.vkCmdEndRenderPass(fd.CommandBuffer)
        }
        {
            wait_stage :: memory.new_value(vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, from_frame)
            info := vk.VkSubmitInfo.{}
            info.waitSemaphoreCount = 1
            info.pWaitSemaphores = &fsd.ImageAcquiredSemaphore
            info.pWaitDstStageMask = wait_stage
            info.commandBufferCount = 1
            info.pCommandBuffers = &fd.CommandBuffer
            info.signalSemaphoreCount = 1
            info.pSignalSemaphores = &fsd.RenderCompleteSemaphore

            err = vk.vkEndCommandBuffer(fd.CommandBuffer)
            check_vk_result(g, err)
            err = vk.vkResetFences(v.Device, 1, &fd.Fence)
            check_vk_result(g, err)
            err = vk.vkQueueSubmit(v.Queue, 1, &info, fd.Fence)
            check_vk_result(g, err)
        }
    }
}

/**
 * platform_io.renderer_swap_buffers: present the image render_window drew, once its RenderCompleteSemaphore is
 * signalled, and move to the next set of semaphores. Out of date, the swap chain is made again by the next
 * render_window, and the semaphores stay; suboptimal, it's presented and made again the same way. Nothing when
 * render_window found it out of date, and for a viewport with no renderer data (the main viewport).
 *
 * @param viewport The viewport render_window drew this frame, with renderer data or none.
 * @param render_arg Unused: what render_platform_windows_default was given.
 */
swap_buffers :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], render_arg : rawptr) {
    bd :: backend_data_must(g)
    if viewport.renderer_user_data == null {
        return void
    }
    vd :: cast[ptr[mut ViewportData]](viewport.renderer_user_data)
    wd :: &vd.Window
    v :: &bd.VulkanInitInfo

    // Frame data became invalid in the middle of rendering
    if vd.SwapChainNeedRebuild {
        return void
    }

    // What the present info points at
    frame :: scratch_arena()
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    err : vk.VkResult
    present_index :: memory.new_value(wd.FrameIndex, from_frame)

    // Bounds: SemaphoreIndex is below SemaphoreCount, the array's count, which the checks don't know
    if cast[usize](wd.SemaphoreIndex) >= wd.FrameSemaphores.count {
        assert(false, "imgui_impl_vulkan: the viewport's SemaphoreIndex is past its semaphores")
        return void
    }
    fsd :: &wd.FrameSemaphores[wd.SemaphoreIndex]
    info := vk.VkPresentInfoKHR.{}
    info.waitSemaphoreCount = 1
    info.pWaitSemaphores = &fsd.RenderCompleteSemaphore
    info.swapchainCount = 1
    info.pSwapchains = &wd.Swapchain
    info.pImageIndices = present_index
    err = vk.vkQueuePresentKHR(v.Queue, &info)
    if err == .VK_ERROR_OUT_OF_DATE_KHR {
        vd.SwapChainNeedRebuild = true
        return void
    }
    if err == .VK_SUBOPTIMAL_KHR {
        vd.SwapChainSuboptimal = true
    }
    else {
        check_vk_result(g, err)
    }
    wd.SemaphoreIndex = (wd.SemaphoreIndex + 1) % wd.SemaphoreCount // Now we can use the next set of semaphores
}

/**
 * Install the renderer's viewport functions in platform_io (create_window, destroy_window, set_window_size,
 * render_window, swap_buffers); init() calls it. A platform backend with viewports
 * (ImGuiBackendFlags_PlatformHasViewports set already) must have set platform_io.platform_create_vk_surface, or this
 * asserts.
 */
init_multi_viewport_support :: fn(g : ptr[mut imgui.ImGuiContext]) {
    platform_io :: imgui.get_platform_io(g)
    if (imgui.get_io(g).backend_flags & imgui.ImGuiBackendFlags_PlatformHasViewports) != 0 {
        assert(platform_io.platform_create_vk_surface != null, "Platform needs to setup the CreateVkSurface handler.")
    }
    platform_io.renderer_create_window = create_window
    platform_io.renderer_destroy_window = destroy_window
    platform_io.renderer_set_window_size = set_window_size
    platform_io.renderer_render_window = render_window
    platform_io.renderer_swap_buffers = swap_buffers
}

/**
 * Destroy every viewport's platform window, the main viewport's included, through Dear ImGui's
 * destroy_platform_windows: the renderer's data through platform_io.renderer_destroy_window, then the platform's.
 * shutdown() calls it, before the platform backend's own shutdown.
 */
shutdown_multi_viewport_support :: fn(g : ptr[mut imgui.ImGuiContext]) {
    imgui.destroy_platform_windows(g)
}
