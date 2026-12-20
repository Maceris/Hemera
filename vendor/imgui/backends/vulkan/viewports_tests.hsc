package imgui_impl_vulkan

import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"
import window from "std:window"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import vulkan as vk from "vendor:vulkan"

/*
 * The renderer's viewport functions (imgui_impl_vulkan_viewports.hsc), driven as an application with a platform
 * backend drives them: Dear ImGui's update_platform_windows and render_platform_windows_default call them through
 * platform_io, over a mock platform backend of the tests' own whose platform windows are hidden std/window windows,
 * and whose platform_create_vk_surface makes a surface on one. A window placed outside the main viewport gets a
 * secondary viewport, which is drawn and presented for several frames, read back and compared with what backends/cpu
 * draws from the same frames, resized, destroyed, made again and left for shutdown() to destroy; on the test device,
 * whose validation layer reports anything wrong, leaks at vkDestroyDevice and vkDestroyInstance included. Skipped
 * without a display, but for a viewport the platform gives no surface, which needs none.
 */

// [SECTION] A mock platform backend

/** A mock platform window: where and how big Dear ImGui last made it, and the hidden window behind it, if any. */
MockPlatformWindow :: struct {
    /** A hidden window as big as the viewport, when the mock opens windows (the Vulkan context's); None otherwise. */
    opened : ptr[mut window.Window]?,
    /** Where Dear ImGui put it, in its own coordinates: the window isn't moved. */
    pos : imgui.ImVec2,
    /** Its size, in pixels, which the window has too. */
    size : imgui.ImVec2,
}

/** The mock platform's state, in io.backend_platform_user_data. */
MockPlatform :: struct {
    /** Whether a platform window is a hidden std/window window, so a surface can be made on it. */
    open_windows : bool,
    /** The main viewport's platform window: a record only, at (0, 0), as big as the display. */
    main : MockPlatformWindow,
    /** How many platform windows are open, besides the main one. */
    window_count : i32,
    /** How many surfaces platform_create_vk_surface made. */
    surface_count : i32,
}

/** The mock's state on a context it's installed on. */
mock_platform :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut MockPlatform] {
    assert(g.io.backend_platform_user_data != null, "the mock platform isn't installed")
    return cast[ptr[mut MockPlatform]](g.io.backend_platform_user_data)
}

/** A viewport's mock platform window: the record platform_user_data points at. */
mock_platform_window :: fn(viewport : ptr[imgui.ImGuiViewport]) -> ptr[mut MockPlatformWindow] {
    assert(viewport.platform_user_data != null, "a viewport with no mock platform window")
    return cast[ptr[mut MockPlatformWindow]](viewport.platform_user_data)
}

/**
 * Install the mock platform on a context before its first frame: ImGuiConfigFlags_ViewportsEnable, the platform's
 * handlers and ImGuiBackendFlags_PlatformHasViewports, one monitor of 1920 × 1080, and the main viewport's window.
 *
 * @param open_windows Whether its platform windows are hidden std/window windows, which surfaces can be made on.
 */
mock_platform_install :: fn(g : ptr[mut imgui.ImGuiContext], open_windows : bool) {
    bd :: new(MockPlatform)
    bd.open_windows = open_windows
    bd.main.size = g.io.display_size
    g.io.backend_platform_user_data = cast[rawptr](bd)
    g.io.config_flags |= imgui.ImGuiConfigFlags_ViewportsEnable
    g.io.backend_flags |= imgui.ImGuiBackendFlags_PlatformHasViewports

    monitor := imgui.ImGuiPlatformMonitor.{}
    monitor.dpi_scale = 1.0
    monitor.main_size = f32.[1920, 1080]
    monitor.work_size = f32.[1920, 1040]
    runtime.array_add(&g.platform_io.monitors, monitor)
    imgui.get_main_viewport(g).platform_user_data = cast[rawptr](&bd.main)

    platform_io :: &g.platform_io
    platform_io.platform_create_window = mock_create_window
    platform_io.platform_destroy_window = mock_destroy_window
    platform_io.platform_show_window = mock_show_window
    platform_io.platform_set_window_pos = mock_set_window_pos
    platform_io.platform_get_window_pos = mock_get_window_pos
    platform_io.platform_set_window_size = mock_set_window_size
    platform_io.platform_get_window_size = mock_get_window_size
    platform_io.platform_set_window_title = mock_set_window_title
    platform_io.platform_create_vk_surface = mock_create_vk_surface
}

/** Undo mock_platform_install, after the renderer's shutdown, as a platform backend's shutdown comes after it. */
mock_platform_shutdown :: fn(g : ptr[mut imgui.ImGuiContext]) {
    bd :: mock_platform(g)
    imgui.destroy_platform_windows(g)
    imgui.platform_io_clear_platform_handlers(&g.platform_io)
    g.io.backend_flags &= ~imgui.ImGuiBackendFlags_PlatformHasViewports
    g.io.backend_platform_user_data = null
    free(bd)
}

/**
 * Platform_CreateWindow: a record of the viewport's place and size, and a hidden window that size if the mock opens
 * them.
 */
mock_create_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    bd :: mock_platform(g)
    record :: new(MockPlatformWindow)
    record.pos = viewport.pos
    record.size = viewport.size
    if bd.open_windows {
        match window.open(window.Options.{title = "imgui_impl_vulkan viewport", visible = false}) {
            case Ok(opened) => {
                // Options' size is at 100% scale; set_size is in pixels
                window.set_size(
                    opened,
                    window.Size.{width = cast[u32](viewport.size.x), height = cast[u32](viewport.size.y)}
                )
                _ = window.poll_events(opened)
                record.opened = opened
            }
            case Error(_) => {}
        }
    }
    viewport.platform_user_data = cast[rawptr](record)
    viewport.platform_handle = cast[rawptr](record)
    bd.window_count += 1
}

/** Platform_DestroyWindow: the record freed, and its window closed; the main viewport's record is the mock's. */
mock_destroy_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    bd :: mock_platform(g)
    if viewport.platform_user_data != null && viewport.platform_user_data != cast[rawptr](&bd.main) {
        record :: mock_platform_window(viewport)
        match record.opened {
            case Some(opened) => window.close(opened)
            case None => {}
        }
        free(record)
        bd.window_count -= 1
    }
    viewport.platform_user_data = null
    viewport.platform_handle = null
}

/** Platform_ShowWindow: nothing; the windows stay hidden. */
mock_show_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {}

/** Platform_SetWindowPos: the record moved. */
mock_set_window_pos :: fn(
    g : ptr[mut imgui.ImGuiContext],
    viewport : ptr[mut imgui.ImGuiViewport],
    pos : imgui.ImVec2
) {
    mock_platform_window(viewport).pos = pos
}

/** Platform_GetWindowPos: where the record is. */
mock_get_window_pos :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> imgui.ImVec2 {
    return mock_platform_window(viewport).pos
}

/** Platform_SetWindowSize: the record resized, and its window to as many pixels. */
mock_set_window_size :: fn(
    g : ptr[mut imgui.ImGuiContext],
    viewport : ptr[mut imgui.ImGuiViewport],
    size : imgui.ImVec2
) {
    record :: mock_platform_window(viewport)
    record.size = size
    match record.opened {
        case Some(opened) => {
            window.set_size(opened, window.Size.{width = cast[u32](size.x), height = cast[u32](size.y)})
            _ = window.poll_events(opened)
        }
        case None => {}
    }
}

/** Platform_GetWindowSize: the record's size. */
mock_get_window_size :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> imgui.ImVec2 {
    return mock_platform_window(viewport).size
}

/** Platform_SetWindowTitle: nothing. */
mock_set_window_title :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], title : string) {}

/**
 * Platform_CreateVkSurface: a surface on the viewport's hidden window, made with the instance and allocator the
 * renderer gives; VK_ERROR_INITIALIZATION_FAILED for a viewport with none, and off Windows.
 */
mock_create_vk_surface :: fn(
    g : ptr[mut imgui.ImGuiContext],
    viewport : ptr[mut imgui.ImGuiViewport],
    vk_instance : rawptr,
    vk_allocator : rawptr,
    out_vk_surface : ptr[mut u64]
) -> i32 {
    failed :: cast[i32](cast[u32](vk.VkResult.VK_ERROR_INITIALIZATION_FAILED))
    opened :: mock_platform_window(viewport).opened or_return failed
    #if OS == .Windows {
        match window.native_handle(opened) {
            case Win32(handle) => {
                info := vk.VkWin32SurfaceCreateInfoKHR.{hinstance = handle.instance, hwnd = handle.window}
                allocator : ptr[vk.VkAllocationCallbacks]? = if vk_allocator == null {
                    null
                }
                else {
                    cast[ptr[vk.VkAllocationCallbacks]](vk_allocator)
                }
                err :: vk.vkCreateWin32SurfaceKHR(
                    cast[vk.VkInstance](vk_instance),
                    &info,
                    allocator,
                    cast[ptr[mut vk.VkSurfaceKHR]](out_vk_surface)
                )
                if err == .VK_SUCCESS {
                    mock_platform(g).surface_count += 1
                }
                return cast[i32](cast[u32](err))
            }
            case _ => return failed
        }
    }
    #else {
        return failed
    }
}

// [SECTION] Frames

/** The main viewport's size, in pixels. */
VIEWPORTS_MAIN_WIDTH :: 320
VIEWPORTS_MAIN_HEIGHT :: 240

/** Where the window that gets a viewport of its own goes: right of the main viewport, so outside it. */
VIEWPORTS_OUT_POS :: f32.[400, 40]

/** A context for the viewport tests, as upstream's example sets one up with viewports: square, opaque windows. */
new_viewports_context :: fn() -> ptr[mut imgui.ImGuiContext] {
    g :: new_test_context(VIEWPORTS_MAIN_WIDTH, VIEWPORTS_MAIN_HEIGHT)
    g.style.window_rounding = 0.0
    g.style.colors[cast[usize](imgui.ImGuiCol.WindowBg)][3] = 1.0
    return g
}

/**
 * A frame: when shown, a window of size outside the main viewport, with text and widgets; rendered, and the platform
 * windows updated (update_platform_windows), which makes, resizes and destroys them, and the renderer's with them.
 *
 * @return The window, or None when it isn't shown.
 */
viewports_frame :: fn(
    g : ptr[mut imgui.ImGuiContext],
    size : imgui.ImVec2,
    shown : bool
) -> ptr[mut imgui.ImGuiWindow]? {
    imgui.new_frame(g)
    out : ptr[mut imgui.ImGuiWindow]? = null
    if shown {
        imgui.set_next_window_pos(g, VIEWPORTS_OUT_POS, .Always)
        imgui.set_next_window_size(g, size, .Always)
        _ = imgui.begin(g, "Out", null, imgui.ImGuiWindowFlags_NoSavedSettings)
        imgui.text_unformatted(g, "A window in a viewport of its own")
        _ = imgui.button(g, "Button")
        value : f32 = 0.25
        _ = imgui.slider_float(g, "Slider", &value, 0, 1)
        out = imgui.get_current_window(g)
        imgui.end(g)
    }
    imgui.render(g)
    imgui.update_platform_windows(g)
    return out
}

// [SECTION] Reading a viewport back

/**
 * Copy the image render_window last drew into a viewport's swap chain (before swap_buffers presents it) into the
 * target's readback buffer, and read it: the image goes from VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, where render_window left
 * it, to TRANSFER_SRC_OPTIMAL and back. The swap chain needs VK_IMAGE_USAGE_TRANSFER_SRC_BIT.
 *
 * @param target A target as big as the swap chain: only its readback buffer is used.
 * @return The pixels, red first, for runtime.free_array; Error(Failed) when a call fails.
 */
read_back_viewport :: fn(
    t : ptr[mut testing.T],
    device : ptr[mut TestDevice],
    wd : ptr[HWindow],
    target : ptr[TestTarget]
) -> Result[u8[], testing.Stopped] {
    if cast[usize](wd.FrameIndex) >= wd.Frames.count {
        testing.fail(t, "the viewport's image has a frame")
        return .Error(.Failed)
    }
    image :: wd.Frames[wd.FrameIndex].Backbuffer
    command_buffer :: device.command_buffer
    require_vk(t, vk.vkResetCommandBuffer(command_buffer, 0), "vkResetCommandBuffer")?
    begin_info := vk.VkCommandBufferBeginInfo.{flags = vk.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT}
    require_vk(t, vk.vkBeginCommandBuffer(command_buffer, &begin_info), "vkBeginCommandBuffer")?
    transition_image(
        command_buffer,
        image,
        .VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
        .VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
        vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
        vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
        vk.VK_PIPELINE_STAGE_TRANSFER_BIT,
        vk.VK_ACCESS_TRANSFER_READ_BIT
    )
    region := vk.VkBufferImageCopy.{
        imageSubresource = vk.VkImageSubresourceLayers.{aspectMask = vk.VK_IMAGE_ASPECT_COLOR_BIT, layerCount = 1},
        imageExtent = vk.VkExtent3D.{width = target.width, height = target.height, depth = 1},
    }
    vk.vkCmdCopyImageToBuffer(command_buffer, image, .VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, target.readback, 1, &region)
    transition_image(
        command_buffer,
        image,
        .VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
        .VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
        vk.VK_PIPELINE_STAGE_TRANSFER_BIT,
        0,
        vk.VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
        0
    )
    // The host reads the buffer once the copy's done
    barrier := vk.VkBufferMemoryBarrier.{
        srcAccessMask = vk.VK_ACCESS_TRANSFER_WRITE_BIT,
        dstAccessMask = vk.VK_ACCESS_HOST_READ_BIT,
        srcQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
        dstQueueFamilyIndex = vk.VK_QUEUE_FAMILY_IGNORED,
        buffer = target.readback,
        size = cast[vk.VkDeviceSize](vk.VK_WHOLE_SIZE),
    }
    // The bindings take every array as a pointer, so the empty ones still point at something
    no_memory_barrier := vk.VkMemoryBarrier.{}
    no_image_barrier := vk.VkImageMemoryBarrier.{}
    vk.vkCmdPipelineBarrier(
        command_buffer,
        vk.VK_PIPELINE_STAGE_TRANSFER_BIT,
        vk.VK_PIPELINE_STAGE_HOST_BIT,
        0,
        0,
        &no_memory_barrier,
        1,
        &barrier,
        0,
        &no_image_barrier
    )
    submit_test_commands(t, device)?

    mapped : rawptr = null
    require_vk(
        t,
        vk.vkMapMemory(device.device, target.readback_memory, 0, cast[vk.VkDeviceSize](vk.VK_WHOLE_SIZE), 0, &mapped),
        "vkMapMemory"
    )?
    pixels, _ :: runtime.new_array(u8, cast[usize](target.width) * cast[usize](target.height) * 4)
    bgra :: wd.SurfaceFormat.format == .VK_FORMAT_B8G8R8A8_UNORM
    for byte, i in view_of(cast[ptr[u8]](mapped), pixels.count) {
        // Red first, as the comparison takes it, whichever the swap chain's format
        channel :: i % 4
        at :: if bgra && channel == 0 { i + 2 } else if bgra && channel == 2 { i - 2 } else { i }
        // Bounds: the count is a whole number of pixels, so the pixel's other channel is in it too
        if at < pixels.count {
            pixels[at] = byte
        }
    }
    vk.vkUnmapMemory(device.device, target.readback_memory)
    return .Ok(pixels)
}

// [SECTION] The tests

/** The window's two sizes: the size it's made at, and the one it's resized to. */
VIEWPORTS_SIZES :: f32[2].[f32.[240, 160], f32.[320, 200]]

/** Frames drawn at each size: more than the swap chain has images, so each image is drawn more than once. */
VIEWPORTS_FRAMES :: 6

/**
 * A window out of the main viewport, with its render pass: the renderer makes its viewport's surface (through the
 * platform), swap chain and pipeline; draws and presents it for several frames, as backends/cpu draws it; makes it
 * again at the window's new size; destroys it with the window; and shutdown() destroys the one made again after.
 */
vulkan_viewports_render_pass #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return viewports_test(t, false)
}

/** The same, with dynamic rendering: the viewports' pipeline is made for their swap chain's format. */
vulkan_viewports_dynamic_rendering #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return viewports_test(t, true)
}

/**
 * A platform window with no surface (the mock's records, which have no window): the renderer gives up on the viewport,
 * leaving it no renderer data, and draws, presents, resizes and destroys nothing for it, while Dear ImGui goes on
 * using the platform window. Needs no display.
 */
vulkan_viewports_without_a_surface #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    device :: open_test_device(t)?
    return end_test_device(t, device, viewports_without_a_surface(t, device))
}

viewports_without_a_surface :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    g :: new_viewports_context()
    defer imgui.destroy_context(g)
    mock_platform_install(g, false)
    defer mock_platform_shutdown(g)
    info := InitInfo.{
        ApiVersion = vk.VK_API_VERSION_1_3,
        Instance = device.instance,
        PhysicalDevice = device.physical_device,
        Device = device.device,
        QueueFamily = device.queue_family,
        Queue = device.queue,
        DescriptorPoolSize = IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE,
        MinImageCount = 2,
        ImageCount = 2,
    }
    testing.require(t, init(g, &info), "init")?
    defer {
        _ = vk.vkDeviceWaitIdle(device.device)
        shutdown(g)
    }
    mock :: mock_platform(g)
    for size, phase in VIEWPORTS_SIZES {
        for frame_index in 0..<3 {
            out :: viewports_frame(g, size, true) or_return testing.require(t, false, "the window was shown")
            imgui.render_platform_windows_default(g)
            viewport :: cast[ptr[mut imgui.ImGuiViewport]](imgui.window_must_viewport(out))
            testing.note(t, "at size %, frame %", phase, frame_index)
            testing.expect(t, viewport != imgui.get_main_viewport(g), "the window has its own viewport")
            testing.expect(t, viewport.renderer_user_data == null, "with no renderer data")
            testing.end_note(t)
        }
    }
    testing.expect_eq(t, mock.window_count, 1, "its platform window was made")
    testing.expect_eq(t, mock.surface_count, 0, "with no surface")
    testing.expect_eq(t, cast[u64](backend_data_must(g).PipelineForViewports), cast[u64](0), "nor a pipeline for it")
    for frame_index in 0..<5 {
        _ = viewports_frame(g, VIEWPORTS_SIZES[0], false)
        imgui.render_platform_windows_default(g)
    }
    testing.expect_eq(t, mock.window_count, 0, "its platform window destroyed with the window")
    return .Ok
}

viewports_test :: fn(t : ptr[mut testing.T], dynamic : bool) -> testing.Outcome {
    // A window first: without a display there's none, and the test is skipped
    probe :: window.open(
        window.Options.{title = "imgui_impl_vulkan tests", width = 64, height = 64, visible = false}
    ) or_else {
        return testing.skip(t, "no window: there's no display")
    }
    window.close(probe)
    device :: open_test_device_with(t, TestDeviceOptions.{surface = true})?
    if dynamic && !device.dynamic_rendering {
        close_test_device(device)
        return testing.skip(t, "the device has no dynamic rendering")
    }
    return end_test_device(t, device, viewports_render(t, device, dynamic))
}

viewports_render :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice], dynamic : bool) -> testing.Outcome {
    // The Vulkan side: the mock's platform windows are windows, with surfaces
    g :: new_viewports_context()
    defer imgui.destroy_context(g)
    mock_platform_install(g, true)
    defer mock_platform_shutdown(g)
    info := InitInfo.{
        ApiVersion = vk.VK_API_VERSION_1_3,
        Instance = device.instance,
        PhysicalDevice = device.physical_device,
        Device = device.device,
        QueueFamily = device.queue_family,
        Queue = device.queue,
        DescriptorPoolSize = IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE,
        MinImageCount = 2,
        ImageCount = 2,
        UseDynamicRendering = dynamic,
        PipelineInfoForViewports = PipelineInfo.{SwapChainImageUsage = vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT},
    }
    testing.require(t, init(g, &info), "init")?
    initialized := true
    defer {
        if initialized {
            _ = vk.vkDeviceWaitIdle(device.device)
            shutdown(g)
        }
    }
    testing.expect(t, g.platform_io.renderer_create_window != null, "init installs the viewport functions")
    bd :: backend_data_must(g)
    mock :: mock_platform(g)

    // The CPU side: the same frames, its platform windows records only
    cpu :: new_cpu_ui(VIEWPORTS_MAIN_WIDTH, VIEWPORTS_MAIN_HEIGHT)
    defer free_cpu_ui(cpu)
    cpu.g.style.window_rounding = 0.0
    cpu.g.style.colors[cast[usize](imgui.ImGuiCol.WindowBg)][3] = 1.0
    mock_platform_install(cpu.g, false)
    defer mock_platform_shutdown(cpu.g)
    cpu.g.io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasViewports
    cpu_target := imgui_impl_cpu.Target.{}
    defer imgui_impl_cpu.free_target(&cpu_target)

    out_viewport_id : imgui.ImGuiID = 0
    for size, phase in VIEWPORTS_SIZES {
        for frame_index in 0..<VIEWPORTS_FRAMES {
            out :: viewports_frame(g, size, true) or_return testing.require(t, false, "the window was shown")
            cpu_out :: viewports_frame(cpu.g, size, true) or_return testing.require(t, false, "on the CPU too")
            viewport :: cast[ptr[mut imgui.ImGuiViewport]](imgui.window_must_viewport(out))
            out_viewport_id = viewport.id
            if frame_index == 0 {
                // A window outside the main viewport gets one of its own once it's been placed
                testing.require(t, viewport != imgui.get_main_viewport(g), "the window has its own viewport")?
                testing.require(t, viewport.renderer_user_data != null, "with the renderer's data")?
                vd :: cast[ptr[mut ViewportData]](viewport.renderer_user_data)
                testing.expect(t, vd.WindowOwned, "whose window the renderer made")
                testing.expect_ne(t, cast[u64](vd.Window.Surface), cast[u64](0), "on the platform's surface")
                testing.expect_ne(t, cast[u64](vd.Window.Swapchain), cast[u64](0), "with a swap chain")
                testing.expect_eq(t, vd.Window.Width, cast[i32](size.x), "the viewport's width")
                testing.expect_eq(t, vd.Window.Height, cast[i32](size.y), "and height")
                testing.expect_ne(t, cast[u64](bd.PipelineForViewports), cast[u64](0), "and the viewports' pipeline")
            }
            if frame_index < VIEWPORTS_FRAMES - 1 {
                imgui.render_platform_windows_default(g)
                continue
            }

            // The last frame at each size, drawn as render_platform_windows_default draws it, read back between
            vd :: cast[ptr[mut ViewportData]](viewport.renderer_user_data)
            wd :: &vd.Window
            testing.require_eq(t, wd.Width, cast[i32](size.x), "the swap chain is the viewport's width")?
            testing.require_eq(t, wd.Height, cast[i32](size.y), "and its height")?
            testing.require(
                t,
                wd.SurfaceFormat.format == .VK_FORMAT_B8G8R8A8_UNORM
                    || wd.SurfaceFormat.format == .VK_FORMAT_R8G8B8A8_UNORM,
                "the swap chain's format is one the test reads"
            )?
            render_window(g, viewport, null)
            testing.require(t, !vd.SwapChainNeedRebuild, "the swap chain wasn't out of date")?
            target := create_test_target(t, device, cast[u32](wd.Width), cast[u32](wd.Height))?
            defer destroy_test_target(device, &target)
            drawn :: read_back_viewport(t, device, wd, &target)?
            defer runtime.free_array(drawn)
            swap_buffers(g, viewport, null)

            cpu_viewport :: imgui.window_must_viewport(cpu_out)
            cpu_draw_data :: cpu_viewport.draw_data or_return testing.require(t, false, "the CPU viewport's draw data")
            imgui_impl_cpu.target_clear(
                &cpu_target,
                cast[usize](size.x),
                cast[usize](size.y),
                imgui.im_col32(0, 0, 0, 255)
            )
            imgui_impl_cpu.render_draw_data(&cpu_target, &cpu.renderer, cpu_draw_data)
            name :: if dynamic { "viewport_dynamic" } else { "viewport_render_pass" }
            testing.note(t, "at size %", phase)
            _ = expect_matches_cpu(t, name, &cpu_target, drawn, WINDOWS_LIMITS)
            testing.end_note(t)
        }
    }
    testing.expect_eq(t, mock.window_count, 1, "one platform window, resized")
    testing.expect_eq(t, mock.surface_count, 1, "one surface")

    // The window gone, its platform window goes, the renderer's data first
    for frame_index in 0..<5 {
        _ = viewports_frame(g, VIEWPORTS_SIZES[0], false)
        imgui.render_platform_windows_default(g)
    }
    testing.expect_eq(t, mock.window_count, 0, "its platform window destroyed")
    for each in g.viewports {
        testing.expect_ne(t, each.id, out_viewport_id, "and its viewport, once unused for two frames")
    }

    // Back, and left for shutdown
    for frame_index in 0..<3 {
        _ = viewports_frame(g, VIEWPORTS_SIZES[0], true)
        imgui.render_platform_windows_default(g)
    }
    testing.expect_eq(t, mock.window_count, 1, "the window has a platform window again")
    testing.expect_eq(t, mock.surface_count, 2, "on a new surface")
    _ = vk.vkDeviceWaitIdle(device.device)
    shutdown(g)
    initialized = false
    testing.expect_eq(t, mock.window_count, 0, "shutdown destroyed the platform windows")
    testing.expect(t, g.platform_io.renderer_create_window == null, "and cleared the renderer's handlers")
    return .Ok
}
