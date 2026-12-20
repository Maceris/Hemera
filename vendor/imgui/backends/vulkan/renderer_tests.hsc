package imgui_impl_vulkan

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import testing from "std:testing"
import imgui from "vendor:imgui"
import vulkan as vk from "vendor:vulkan"

/*
 * The renderer's own tests, on the test device (test_device.hsc): a context set up with init() for the test target's
 * render pass, frames of Dear ImGui drawn through render_draw_data() and read back, and shutdown(), with nothing for
 * the validation layer throughout.
 */

/** The renderer tests' target's width, in pixels. */
RENDERER_TEST_WIDTH :: 160

/** The renderer tests' target's height, in pixels. */
RENDERER_TEST_HEIGHT :: 120

/** The renderer tests' clear colour: opaque magenta, which Dear ImGui's dark style draws nothing in. */
RENDERER_TEST_CLEAR :: f32.[1, 0, 1, 1]

/** What a test frame's draw records: the context, its draw data, and the device whose command buffer it's in. */
RendererTestFrame :: struct #scoped {
    g : ptr[mut imgui.ImGuiContext],
    draw_data : ptr[mut imgui.ImDrawData],
    device : ptr[TestDevice],
}

/**
 * render_test_frame's draw: render_draw_data() into the target's pass.
 *
 * @param command_buffer Not used: the device's, loaded from the heap, is given instead, as render_draw_data keeps it.
 * @param user_data The RendererTestFrame.
 */
record_draw_data :: fn(command_buffer : vk.VkCommandBuffer, user_data : rawptr) {
    frame :: cast[ptr[RendererTestFrame]](user_data)
    render_draw_data(frame.g, frame.draw_data, frame.device.command_buffer)
}

/**
 * A context drawing at the target's size with the default font, and the backend set up on the device for the target's
 * render pass (two images in flight, a pool of its own).
 *
 * @return The context, for shutdown() and destroy_context(); init()'s result says whether the backend is up.
 */
renderer_test_context :: fn(device : ptr[TestDevice], target : ptr[TestTarget]) -> ptr[mut imgui.ImGuiContext] {
    g :: imgui.create_context()
    g.io.ini_filename = ""
    g.io.display_size = f32.[RENDERER_TEST_WIDTH, RENDERER_TEST_HEIGHT]
    match g.io.fonts {
        case Some(atlas) => _ = imgui.font_atlas_add_font_default(atlas)
        case None => {}
    }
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
    info.PipelineInfoMain.RenderPass = target.render_pass
    _ = init(g, &info)
    return g
}

/**
 * One frame of Dear ImGui: a window with text, a line sampled nearest between two sampler callbacks, and text at a
 * size the atlas hasn't baked yet when big_text is set; then render().
 *
 * @return The frame's draw data.
 */
renderer_test_build_frame :: fn(g : ptr[mut imgui.ImGuiContext], big_text : bool) -> ptr[mut imgui.ImDrawData] {
    new_frame(g)
    imgui.new_frame(g)
    imgui.set_next_window_pos(g, f32.[8, 8])
    imgui.set_next_window_size(g, f32.[140, 100])
    if imgui.begin(g, "Vulkan") {
        imgui.text_unformatted(g, "Hello, Vulkan")
        platform_io :: imgui.get_platform_io(g)
        draw_list :: imgui.get_window_draw_list(g)
        match platform_io.draw_callback_set_sampler_nearest {
            case Some(nearest) => imgui.draw_list_add_callback(draw_list, nearest)
            case None => {}
        }
        imgui.text_unformatted(g, "Nearest")
        match platform_io.draw_callback_reset_render_state {
            case Some(reset) => imgui.draw_list_add_callback(draw_list, reset)
            case None => {}
        }
        if big_text {
            imgui.push_font(g, null, 40)
            imgui.text_unformatted(g, "Big")
            imgui.pop_font(g)
        }
    }
    imgui.end(g)
    imgui.render(g)
    return imgui.get_draw_data(g) or_else compute[ptr[mut imgui.ImDrawData]] {
            assert(false, "render() left no draw data")
            intrinsics.trap()
        }
}

/** How many of a frame's pixels aren't the clear colour. */
renderer_test_drawn_pixels :: fn(pixels : u8[]) -> usize {
    drawn : usize = 0
    at : usize = 0
    loop {
        if at + 3 < pixels.count {
            if pixels[at] != 255 || pixels[at + 1] != 0 || pixels[at + 2] != 255 {
                drawn += 1
            }
        }
        at += 4
    }
    while at < pixels.count
    return drawn
}

/**
 * The renderer draws Dear ImGui frames: init() sets the context up (flags, callbacks, the main viewport's data), the
 * font atlas is made through ImTextureData on the first frame and updated when new glyphs are baked, a frame's window
 * reaches the target, and shutdown() leaves the context as it was, with nothing for the validation layer.
 */
renderer_draws_frames #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    device :: open_test_device(t)?
    // end_test_device destroys the device before it looks at the messages, so what is left alive is reported
    return end_test_device(t, device, renderer_draws_frames_on(t, device))
}

/** renderer_draws_frames on its device. */
renderer_draws_frames_on :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    target := create_test_target(t, device, RENDERER_TEST_WIDTH, RENDERER_TEST_HEIGHT)?
    defer destroy_test_target(device, &target)

    g :: renderer_test_context(device, &target)
    defer imgui.destroy_context(g)
    testing.require(t, get_backend_data(g) != null, "init() keeps its data in the context")?
    testing.expect_eq(t, g.io.backend_renderer_name, "imgui_impl_vulkan", "init() names the backend")
    testing.expect(
        t,
        g.io.backend_flags & imgui.ImGuiBackendFlags_RendererHasTextures != 0,
        "init() says the backend updates textures"
    )
    testing.expect(t, imgui.get_main_viewport(g).renderer_user_data != null, "init() gives the main viewport data")

    // Frames: the atlas made on the first, then glyphs of a new size baked into it on the third
    drawn : usize = 0
    for each in 0..<4 {
        draw_data :: renderer_test_build_frame(g, each >= 2)
        frame := RendererTestFrame.{g = g, draw_data = draw_data, device = device}
        pixels :: render_test_frame(t, device, &target, RENDERER_TEST_CLEAR, record_draw_data, &frame)?
        drawn = renderer_test_drawn_pixels(pixels)
        runtime.free_array(pixels)
        testing.expect(t, get_render_state(g) == null, "the render state is only there during render_draw_data()")
    }
    testing.note(t, "% of % pixels drawn", drawn, RENDERER_TEST_WIDTH * RENDERER_TEST_HEIGHT)
    // The window is 140 by 100 at (8, 8), all of it drawn over the clear colour
    testing.expect(t, drawn >= 140 * 100, "the window reaches the target")

    atlas_textures : usize = 0
    for tex in imgui.get_platform_io(g).textures {
        testing.expect(t, tex.status == .OK, "a texture is up to date after a frame")
        testing.expect(t, tex.tex_id != imgui.ImTextureID_Invalid, "a texture has its descriptor set")
        atlas_textures += 1
    }
    testing.expect(t, atlas_textures > 0, "the font atlas is a texture")

    _ = vk.vkDeviceWaitIdle(device.device)
    shutdown(g)
    testing.expect(t, get_backend_data(g) == null, "shutdown() takes the data out of the context")
    testing.expect(t, g.io.backend_renderer_name == "", "shutdown() clears the backend's name")
    testing.expect(
        t,
        imgui.get_main_viewport(g).renderer_user_data == null,
        "shutdown() frees the main viewport's data"
    )
    for tex in imgui.get_platform_io(g).textures {
        testing.expect(t, tex.tex_id == imgui.ImTextureID_Invalid, "shutdown() destroys the textures")
    }
    return .Ok
}
