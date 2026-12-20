package imgui_impl_vulkan

import runtime from "base:runtime"
import io from "std:io"
import memory from "std:memory"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import window from "std:window"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import imgui_demo from "vendor:imgui/demo"
import vulkan as vk from "vendor:vulkan"

/*
 * The backend's GPU tests, on test_device.hsc's device: frames built with Dear ImGui, rendered by this backend into
 * an offscreen target and read back, and compared with what backends/cpu rasterizes from the same frames; and the
 * backend's behaviour (textures made, updated and destroyed as ImTextureData asks, buffers growing, clip rects, the
 * draw callbacks, user textures, both kinds of pipeline, shutdown), each test failing on anything the validation layer
 * reports, leaks at vkDestroyDevice included. The swap chain helpers have a test of their own, on a window.
 *
 * A GPU rasterizes edges and blends a little differently from the CPU backend's rules, so the images are compared by
 * their mean difference and their worst tile's, under limits measured on the machines they run on (see
 * WINDOWS_LIMITS). A failing comparison writes both images, and their difference, as BMPs in the system's temporary
 * folder, under imgui_impl_vulkan_tests, and says where; with IMGUI_IMPL_VULKAN_TESTS_DUMP set, every comparison
 * writes them and prints what it measured.
 */

SANS :: #file_data("../../../../apps/compiler/test/back_end/fonts/NotoSans-Regular.ttf")

/** The clear colour both backends start each frame from, as the spike's: red, green, blue. */
CLEAR_RED :: 115
CLEAR_GREEN :: 140
CLEAR_BLUE :: 153

/** The CPU backend's ImTextureID for the user texture, which its renderer is given by hand. */
CPU_USER_TEXTURE : imgui.ImTextureID : 0x7000_0000

/** A comparison's side, in pixels: the mean difference is taken over each square of it, and the worst kept. */
TILE :: 16

/**
 * How far the Vulkan backend's image may be from the CPU backend's, in 0 to 255 a channel, red, green and blue: the
 * mean over the whole image, and the worst TILE × TILE tile's mean. Both sample at pixel centres, so what differs is
 * the rounding of blends and of coverage on shared edges: on an RTX 3080 no frame's mean passed 0.014, no tile's 0.38,
 * and no channel differed by more than 16 (a few demo pixels; 1 elsewhere). The limits leave about 8 times that for
 * other GPUs, and catch a misplaced glyph or a wrong texel, which move a tile's mean by tens.
 */
Limits :: struct {
    mean : f32,
    tile : f32,
}

/** The two windows' frames, text and widgets and a user texture: measured mean 0.014, worst tile 0.21. */
WINDOWS_LIMITS :: Limits.{mean = 0.1, tile = 3}

/** The demo window's frames: measured mean 0.004, worst tile 0.38. */
DEMO_LIMITS :: Limits.{mean = 0.1, tile = 3}

/** Frames of text at many sizes, while the font atlas grows: measured mean 0.007, worst tile 0.19. */
FONT_LIMITS :: Limits.{mean = 0.1, tile = 3}

/** Filled rectangles, axis-aligned on whole pixels: no edge for rasterizers to differ on. */
RECT_LIMITS :: Limits.{mean = 0.01, tile = 0.5}

// [SECTION] Contexts on each backend

/** A context with Noto Sans at 16 pixels, no .ini file, and a display of width × height. */
new_test_context :: fn(width : u32, height : u32) -> ptr[mut imgui.ImGuiContext] {
    g :: imgui.create_context()
    g.io.ini_filename = ""
    g.io.display_size = f32.[cast[f32](width), cast[f32](height)]
    g.io.delta_time = 1.0 / 60.0
    match g.io.fonts {
        case Some(atlas) => {
            cfg := imgui.ImFontConfig.{}
            // The font's data is the program's: the atlas mustn't free it
            cfg.font_data_owned_by_atlas = false
            _ = imgui.font_atlas_add_font_from_memory_ttf(atlas, SANS[0..<SANS.count], 16, &cfg)
        }
        case None => {}
    }
    return g
}

/** A context drawn by this backend into a test target. */
VulkanUi :: struct {
    g : ptr[mut imgui.ImGuiContext],
    target : TestTarget,
    /** Whether the backend's pipeline is for dynamic rendering into the target, not for its render pass. */
    dynamic : bool,
    /** Whether init ran, so close_vulkan_ui shuts it down. */
    initialized : bool,
}

/** What open_vulkan_ui gives init, besides the device and the target. */
VulkanUiOptions :: struct {
    /** Dynamic rendering: PipelineInfoMain.PipelineRenderingCreateInfo, not the target's render pass. */
    dynamic : bool,
    /** The caller's descriptor pool, for InitInfo.DescriptorPool; 0 for the backend's own, of DescriptorPoolSize. */
    pool : vk.VkDescriptorPool,
    /**
     * Leave the main pipeline out of InitInfo (neither a render pass nor rendering formats), for create_main_pipeline.
     */
    no_pipeline : bool,
}

/** The main pipeline's info for a test target: its render pass, or its format with dynamic rendering. */
pipeline_info_for :: fn(target : ptr[TestTarget], dynamic : bool, from : runtime.Allocator) -> PipelineInfo {
    info := PipelineInfo.{}
    if dynamic {
        info.PipelineRenderingCreateInfo = vk.VkPipelineRenderingCreateInfo.{
            colorAttachmentCount = 1,
            pColorAttachmentFormats = memory.new_value(TEST_TARGET_FORMAT, from),
        }
    }
    else {
        info.RenderPass = target.render_pass
    }
    return info
}

/**
 * Open a context drawn by this backend into a new width × height target on device, the backend initialized as
 * upstream's example does (MinImageCount and ImageCount 2), with options.
 *
 * @return The context's fixture, for close_vulkan_ui; Error(Failed) when the target can't be made.
 */
open_vulkan_ui :: fn(
    t : ptr[mut testing.T],
    device : ptr[mut TestDevice],
    width : u32,
    height : u32,
    options : VulkanUiOptions = VulkanUiOptions.{}
) -> Result[ptr[mut VulkanUi], testing.Stopped] {
    frame :: memory.make_arena() or_else {
        testing.fail(t, "no memory for the arena")
        return .Error(.Failed)
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)

    target := create_test_target(t, device, width, height)?
    ui :: new(VulkanUi)
    ui.target = target
    ui.dynamic = options.dynamic
    ui.g = new_test_context(width, height)

    info := InitInfo.{
        ApiVersion = vk.VK_API_VERSION_1_3,
        Instance = device.instance,
        PhysicalDevice = device.physical_device,
        Device = device.device,
        QueueFamily = device.queue_family,
        Queue = device.queue,
        MinImageCount = 2,
        ImageCount = 2,
        UseDynamicRendering = options.dynamic,
    }
    if cast[u64](options.pool) != 0 {
        info.DescriptorPool = options.pool
    }
    else {
        info.DescriptorPoolSize = IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE + 8
    }
    if !options.no_pipeline {
        info.PipelineInfoMain = pipeline_info_for(&ui.target, options.dynamic, from_frame)
    }
    ui.initialized = init(ui.g, &info)
    if !ui.initialized {
        close_vulkan_ui(ui, device)
        testing.fail(t, "init failed")
        return .Error(.Failed)
    }
    return .Ok(ui)
}

/** Shut the backend down (the device idle first), destroy the context and the target, and free the fixture. */
close_vulkan_ui :: fn(ui : ptr[mut VulkanUi], device : ptr[TestDevice]) {
    _ = vk.vkDeviceWaitIdle(device.device)
    if ui.initialized {
        shutdown(ui.g)
    }
    imgui.destroy_context(ui.g)
    destroy_test_target(device, &ui.target)
    free(ui)
}

/** What record_vulkan_frame draws. */
VulkanFrame :: struct #scoped {
    g : ptr[mut imgui.ImGuiContext],
    draw_data : ptr[mut imgui.ImDrawData],
    /** Its command_buffer, loaded from the heap, is what render_draw_data is given: it keeps the handle. */
    device : ptr[mut TestDevice],
}

/**
 * render_test_frame's draw: the backend's render_draw_data, with its own pipeline, into the device's command buffer
 * (command_buffer, which it is).
 */
record_vulkan_frame :: fn(command_buffer : vk.VkCommandBuffer, user_data : rawptr) {
    frame :: cast[ptr[mut VulkanFrame]](user_data)
    render_draw_data(frame.g, frame.draw_data, frame.device.command_buffer)
}

/** The clear colour as Vulkan takes it. */
clear_color :: fn() -> f32[4] {
    return f32.[cast[f32](CLEAR_RED) / 255, cast[f32](CLEAR_GREEN) / 255, cast[f32](CLEAR_BLUE) / 255, 1]
}

/**
 * Render the context's last frame (after imgui.render) with this backend into its target, and read it back.
 *
 * @return The pixels, red first, for runtime.free_array; Error(Failed) when a call fails or there's no draw data.
 */
render_vulkan :: fn(
    t : ptr[mut testing.T],
    ui : ptr[mut VulkanUi],
    device : ptr[mut TestDevice]
) -> Result[u8[], testing.Stopped] {
    draw_data :: imgui.get_draw_data(ui.g) or_else {
        testing.fail(t, "render left no draw data")
        return .Error(.Failed)
    }
    frame := VulkanFrame.{g = ui.g, draw_data = draw_data, device = device}
    return render_test_frame_with(t, device, &ui.target, clear_color(), record_vulkan_frame, &frame, ui.dynamic)
}

/** A context drawn by backends/cpu. */
CpuUi :: struct {
    g        : ptr[mut imgui.ImGuiContext],
    renderer : imgui_impl_cpu.Renderer,
    target   : imgui_impl_cpu.Target,
    width    : u32,
    height   : u32,
}

/** A context drawn by backends/cpu into a width × height target, for free_cpu_ui. */
new_cpu_ui :: fn(width : u32, height : u32) -> ptr[mut CpuUi] {
    ui :: new(CpuUi)
    ui.g = new_test_context(width, height)
    ui.width = width
    ui.height = height
    imgui_impl_cpu.init(&ui.renderer, &ui.g.io)
    return ui
}

free_cpu_ui :: fn(ui : ptr[mut CpuUi]) {
    imgui_impl_cpu.shutdown(&ui.renderer, &ui.g.io, &ui.g.platform_io)
    imgui_impl_cpu.free_target(&ui.target)
    imgui.destroy_context(ui.g)
    free(ui)
}

/** Render the context's last frame with backends/cpu into its target, cleared first. */
render_cpu :: fn(ui : ptr[mut CpuUi]) {
    imgui_impl_cpu.target_clear(
        &ui.target,
        cast[usize](ui.width),
        cast[usize](ui.height),
        imgui.im_col32(CLEAR_RED, CLEAR_GREEN, CLEAR_BLUE, 255)
    )
    match imgui.get_draw_data(ui.g) {
        case Some(draw_data) => imgui_impl_cpu.render_draw_data(&ui.target, &ui.renderer, draw_data)
        case None => {}
    }
}

/** Give backends/cpu a user texture, drawn by an ImTextureID, as the Vulkan side's add_texture does. */
add_cpu_texture :: fn(ui : ptr[mut CpuUi], id : imgui.ImTextureID, pixels : u8[], width : i32, height : i32) {
    texture :: new(imgui_impl_cpu.Texture)
    texture.id = id
    texture.width = width
    texture.height = height
    for byte in pixels {
        runtime.array_add(&texture.pixels, byte)
    }
    // The renderer frees it with its own at shutdown
    runtime.array_add(&ui.renderer.textures, texture)
}

// [SECTION] Comparing images

/** How two images differ, in 0 to 255 a channel (red, green, blue). */
Difference :: struct {
    /** The mean over every channel of every pixel. */
    mean : f32,
    /** The worst TILE × TILE tile's mean, and its top left pixel. */
    tile : f32,
    tile_x : usize,
    tile_y : usize,
    /** The most any channel of any pixel differs. */
    most : u8,
}

/** How one pixel differs: its channels' differences added up, and the largest. */
PixelDifference :: struct {
    total : u64,
    most : u8,
}

/**
 * How a pixel of the CPU backend's image differs from the Vulkan one's, red, green and blue.
 *
 * @param at The pixel's first byte in both; nothing differs past either's end.
 */
pixel_difference :: fn(cpu : u8[], gpu : u8[], at : usize) -> PixelDifference {
    difference := PixelDifference.{}
    if cpu.count >= 4 && at <= cpu.count - 4 && gpu.count >= 4 && at <= gpu.count - 4 {
        // The CPU's blue is first, the GPU's red
        cpu_channels :: u8.[cpu[at + 2], cpu[at + 1], cpu[at]]
        gpu_channels :: u8.[gpu[at], gpu[at + 1], gpu[at + 2]]
        for a, channel in cpu_channels {
            b :: gpu_channels[channel]
            d :: if a > b { a - b } else { b - a }
            difference.total += cast[u64](d)
            difference.most = max(difference.most, d)
        }
    }
    return difference
}

/**
 * How the Vulkan image differs from the CPU backend's.
 *
 * @param cpu Blue first, as backends/cpu draws, width × height.
 * @param gpu Red first, as the test target reads back, the same size.
 */
measure_difference :: fn(cpu : u8[], gpu : u8[], width : usize, height : usize) -> Difference {
    difference := Difference.{}
    if cpu.count < width * height * 4 || gpu.count < width * height * 4 || width == 0 || height == 0 {
        difference.mean = 255
        difference.tile = 255
        return difference
    }
    total : u64 = 0
    tiles_across :: (width + TILE - 1) / TILE
    tiles_down :: (height + TILE - 1) / TILE
    for tile_y in 0..<tiles_down {
        for tile_x in 0..<tiles_across {
            tile_total : u64 = 0
            tile_count : u64 = 0
            for y in (tile_y * TILE)..<min((tile_y + 1) * TILE, height) {
                for x in (tile_x * TILE)..<min((tile_x + 1) * TILE, width) {
                    pixel :: pixel_difference(cpu, gpu, (y * width + x) * 4)
                    tile_total += pixel.total
                    difference.most = max(difference.most, pixel.most)
                    tile_count += 3
                }
            }
            total += tile_total
            if tile_count > 0 {
                tile_mean :: cast[f32](tile_total) / cast[f32](tile_count)
                if tile_mean > difference.tile {
                    difference.tile = tile_mean
                    difference.tile_x = tile_x * TILE
                    difference.tile_y = tile_y * TILE
                }
            }
        }
    }
    difference.mean = cast[f32](total) / cast[f32](width * height * 3)
    return difference
}

/** Where the comparisons' images go: imgui_impl_vulkan_tests in the system's temporary folder, made if need be. */
dump_folder :: fn() -> string {
    temporary :: os.temporary_directory() or_else {
        return ""
    }
    defer strings.free_string(temporary)
    folder :: strings.concat(string.[temporary, "/imgui_impl_vulkan_tests"]) or_else {
        return ""
    }
    _ = os.make_directory(folder)
    return folder
}

/** Whether IMGUI_IMPL_VULKAN_TESTS_DUMP is set: every comparison writes its images and prints what it measured. */
dump_always :: fn() -> bool {
    match os.get_environment("IMGUI_IMPL_VULKAN_TESTS_DUMP") {
        case Ok(_) => return true
        case Error(_) => return false
    }
}

/**
 * Write a comparison's images as BMPs: name_cpu.bmp, name_vulkan.bmp and name_difference.bmp (each pixel's largest
 * channel difference, times 4, in grey).
 *
 * @return Where they went, the caller's for strings.free_string; "" when they couldn't be written.
 */
dump_images :: fn(name : string, cpu : u8[], gpu : u8[], width : usize, height : usize) -> string {
    folder :: dump_folder()
    if folder == "" {
        return ""
    }
    difference, _ :: runtime.new_array(u8, width * height * 4)
    defer runtime.free_array(difference)
    at : usize = 0
    loop {
        shown :: cast[u8](min(cast[u32](pixel_difference(cpu, gpu, at).most) * 4, 255))
        if difference.count >= 4 && at <= difference.count - 4 {
            difference[at] = shown
            difference[at + 1] = shown
            difference[at + 2] = shown
            difference[at + 3] = 255
        }
        at += 4
    }
    while at < difference.count
    written := true
    paths :: string.["_cpu.bmp", "_vulkan.bmp", "_difference.bmp"]
    for suffix, i in paths {
        path :: strings.concat(string.[folder, "/", name, suffix]) or_else ""
        defer strings.free_string(path)
        image :: if i == 0 { cpu } else if i == 1 { gpu } else { difference }
        written = write_test_bmp(path, image, width, height, i == 0) && written
    }
    if !written {
        strings.free_string(folder)
        return ""
    }
    return folder
}

/**
 * Expect the Vulkan backend's image of a frame to be within limits of the CPU backend's; when it isn't, write both
 * where a person can look, and say where.
 *
 * @param name The frame's, for the images' file names: letters, digits and underscores.
 * @param cpu backends/cpu's target.
 * @param gpu The test target's pixels, the same size.
 * @return Whether it was within the limits.
 */
expect_matches_cpu :: fn(
    t : ptr[mut testing.T],
    name : string,
    cpu : ptr[imgui_impl_cpu.Target],
    gpu : u8[],
    limits : Limits,
    location := #caller_location
) -> bool {
    difference :: measure_difference(cpu.pixels, gpu, cpu.width, cpu.height)
    within :: difference.mean <= limits.mean && difference.tile <= limits.tile
    dump :: dump_always()
    if within && !dump {
        return true
    }
    folder :: dump_images(name, cpu.pixels, gpu, cpu.width, cpu.height)
    defer strings.free_string(folder)
    if dump {
        io.println(
            strings.format(
                "%: mean % (limit %), worst tile % at (%, %) (limit %), most %; images in %",
                name,
                difference.mean,
                limits.mean,
                difference.tile,
                difference.tile_x,
                difference.tile_y,
                limits.tile,
                difference.most,
                folder
            )
                or_else ""
        )
    }
    if within {
        return true
    }
    testing.note(
        t,
        "%: mean difference % (limit %), worst tile % at (%, %) (limit %); the images are %_cpu.bmp and %_vulkan.bmp in %",
        name,
        difference.mean,
        limits.mean,
        difference.tile,
        difference.tile_x,
        difference.tile_y,
        limits.tile,
        name,
        name,
        if folder == "" { "(nowhere: they couldn't be written)" } else { folder }
    )
    testing.fail(t, "the Vulkan backend's image isn't the CPU backend's", location)
    return false
}

// [SECTION] Frames

/** The user texture's pixels: a gradient, red across and green down, under a checker of white and clear. */
user_texture_pixels :: fn(width : u32, height : u32) -> u8[] {
    pixels, _ :: runtime.new_array(u8, cast[usize](width) * cast[usize](height) * 4)
    for y in 0..<height {
        for x in 0..<width {
            at :: (cast[usize](y) * cast[usize](width) + cast[usize](x)) * 4
            if pixels.count < 4 || at > pixels.count - 4 {
                continue
            }
            checker :: ((x / 8) + (y / 8)) % 2 == 0
            pixels[at] = if checker { 255 } else { cast[u8](x * 255 / max(width - 1, 1)) }
            pixels[at + 1] = if checker { 255 } else { cast[u8](y * 255 / max(height - 1, 1)) }
            pixels[at + 2] = if checker { 255 } else { 64 }
            pixels[at + 3] = if checker { 128 } else { 255 }
        }
    }
    return pixels
}

/** What the two windows' frames keep from one to the next. */
WindowsState :: struct {
    checked : bool = true,
    value : f32 = 0.25,
    /** Drawn in the second window; ImTextureID_Invalid for none. */
    user_texture : imgui.ImTextureID,
}

/** The two windows' frame size. */
WINDOWS_WIDTH :: 640
WINDOWS_HEIGHT :: 400

/**
 * A frame of two windows: text, a button, a checkbox, a slider, a progress bar, coloured text, and the user texture.
 */
windows_frame :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut WindowsState]) {
    g.style.window_rounding = 6
    g.style.frame_rounding = 3
    imgui.new_frame(g)
    imgui.set_next_window_pos(g, f32.[20, 20], .Always)
    imgui.set_next_window_size(g, f32.[330, 260], .Always)
    if imgui.begin(g, "Dear ImGui, in Hemera") {
        imgui.text_unformatted(g, "Begin, End, Text, Button and SameLine,")
        imgui.text_unformatted(g, "drawn by the Vulkan backend.")
        _ = imgui.button(g, "Click me")
        imgui.same_line(g)
        imgui.text(g, "value %{.2}", state.value)
        _ = imgui.checkbox(g, "A checkbox", &state.checked)
        _ = imgui.slider_float(g, "A slider", &state.value, 0, 1)
        imgui.progress_bar(g, 0.6)
        imgui.text_colored(g, f32.[1, 0.5, 0.2, 1], "Coloured text")
        imgui.bullet_text(g, "A bullet")
        _ = imgui.button(g, "A wide button", f32.[-1, 0])
    }
    imgui.end(g)
    imgui.set_next_window_pos(g, f32.[370, 40], .Always)
    imgui.set_next_window_size(g, f32.[250, 300], .Always)
    if imgui.begin(g, "A user texture###texture") {
        // None without a user texture: a command must have one
        if state.user_texture != imgui.ImTextureID_Invalid {
            imgui.image(g, imgui.ImTextureRef.{tex_id = state.user_texture}, f32.[128, 128])
            imgui.same_line(g)
            // Magnified, so texels are sampled between
            imgui.image(g, imgui.ImTextureRef.{tex_id = state.user_texture}, f32.[64, 128], f32.[0.25, 0], f32.[0.5, 1])
        }
        imgui.text_unformatted(g, "Rounded corners: AddRect,")
        imgui.text_unformatted(g, "AddRectFilled, PathArcToFast.")
    }
    imgui.end(g)
    imgui.render(g)
}

/** A user texture's side, in texels. */
USER_TEXTURE_SIZE :: 64

/**
 * The two windows, three frames of them, rendered by this backend (with dynamic rendering or the render pass) and by
 * backends/cpu, each frame compared.
 */
compare_windows :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice], dynamic : bool) -> testing.Outcome {
    ui :: open_vulkan_ui(t, device, WINDOWS_WIDTH, WINDOWS_HEIGHT, VulkanUiOptions.{dynamic = dynamic})?
    defer close_vulkan_ui(ui, device)
    cpu :: new_cpu_ui(WINDOWS_WIDTH, WINDOWS_HEIGHT)
    defer free_cpu_ui(cpu)

    pixels :: user_texture_pixels(USER_TEXTURE_SIZE, USER_TEXTURE_SIZE)
    defer runtime.free_array(pixels)
    texture := create_test_texture(t, device, USER_TEXTURE_SIZE, USER_TEXTURE_SIZE, pixels)?
    defer destroy_test_texture(device, &texture)
    set :: add_texture(ui.g, texture.view, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
    defer remove_texture(ui.g, set)
    add_cpu_texture(cpu, CPU_USER_TEXTURE, pixels, USER_TEXTURE_SIZE, USER_TEXTURE_SIZE)

    vulkan_state := WindowsState.{user_texture = cast[imgui.ImTextureID](set)}
    cpu_state := WindowsState.{user_texture = CPU_USER_TEXTURE}
    for frame in 0..<3 {
        windows_frame(ui.g, &vulkan_state)
        windows_frame(cpu.g, &cpu_state)
        gpu :: render_vulkan(t, ui, device)?
        render_cpu(cpu)
        name :: strings.format("windows_%_frame_%", if dynamic { "dynamic" } else { "render_pass" }, frame) or_else ""
        _ = expect_matches_cpu(t, name, &cpu.target, gpu, WINDOWS_LIMITS)
        strings.free_string(name)
        runtime.free_array(gpu)
    }
    return .Ok
}

/** The demo window's frame size: the demo opens at (650, 20), 550 × 680. */
DEMO_WIDTH :: 1220
DEMO_HEIGHT :: 720

/** A frame of the demo window, its Widgets header opened by the frame after the first. */
demo_frame :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut imgui_demo.DemoState], frame : i32) {
    if frame == 1 {
        // The header's open state, in the window's storage under its ID, as clicking it would set it
        match imgui.find_window_by_name(g, "Dear ImGui Demo") {
            case Some(demo) => imgui.storage_set_int(&demo.state_storage, imgui.window_get_id(g, demo, "Widgets"), 1)
            case None => {}
        }
    }
    imgui.new_frame(g)
    open := true
    imgui_demo.show_demo_window(g, state, &open)
    imgui.render(g)
}

/** The demo window, with its Widgets header open, rendered by both backends and compared. */
compare_demo :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    ui :: open_vulkan_ui(t, device, DEMO_WIDTH, DEMO_HEIGHT)?
    defer close_vulkan_ui(ui, device)
    cpu :: new_cpu_ui(DEMO_WIDTH, DEMO_HEIGHT)
    defer free_cpu_ui(cpu)
    vulkan_state := imgui_demo.DemoState.{}
    defer imgui_demo.free_demo_state(&vulkan_state)
    cpu_state := imgui_demo.DemoState.{}
    defer imgui_demo.free_demo_state(&cpu_state)

    vertices_closed : i32 = 0
    for frame in cast[i32](0)..<4 {
        demo_frame(ui.g, &vulkan_state, frame)
        demo_frame(cpu.g, &cpu_state, frame)
        gpu :: render_vulkan(t, ui, device)?
        render_cpu(cpu)
        name :: strings.format("demo_frame_%", frame) or_else ""
        _ = expect_matches_cpu(t, name, &cpu.target, gpu, DEMO_LIMITS)
        strings.free_string(name)
        runtime.free_array(gpu)
        draw_data :: imgui.get_draw_data(ui.g) or_return testing.require(t, false, "render left draw data")
        if frame == 0 {
            vertices_closed = draw_data.total_vtx_count
        }
    }
    draw_data :: imgui.get_draw_data(ui.g) or_return testing.require(t, false, "render left draw data")
    return testing.require_gt(t, draw_data.total_vtx_count, vertices_closed, "the Widgets header opened")
}

// [SECTION] Against the CPU backend

/** The two windows, by the render pass pipeline, are what backends/cpu draws. */
vulkan_draws_the_windows_as_cpu_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, compare_windows(t, device, false))
}

/** The same with dynamic rendering, where the device has it. */
vulkan_draws_the_windows_as_cpu_does_with_dynamic_rendering #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    if !device.dynamic_rendering {
        close_test_device(device)
        return testing.skip(t, "the device has no dynamic rendering")
    }
    return end_test_device(t, device, compare_windows(t, device, true))
}

/** The demo window is what backends/cpu draws. */
vulkan_draws_the_demo_as_cpu_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, compare_demo(t, device))
}

// [SECTION] Textures

/** What a frame's textures asked of the backend, counted before it rendered. */
TextureRequests :: struct {
    creates : i32,
    updates : i32,
    destroys : i32,
}

/** Count what a frame's textures ask, before they're rendered. */
count_texture_requests :: fn(g : ptr[mut imgui.ImGuiContext], requests : ptr[mut TextureRequests]) {
    for tex in g.platform_io.textures {
        match tex.status {
            case .WantCreate => requests.creates += 1
            case .WantUpdates => requests.updates += 1
            case .WantDestroy => requests.destroys += 1
            case _ => {}
        }
    }
}

/** A frame of text at a size, with letters the atlas hasn't had: Latin, Greek and Cyrillic. */
font_frame :: fn(g : ptr[mut imgui.ImGuiContext], frame : i32) {
    imgui.new_frame(g)
    imgui.set_next_window_pos(g, f32.[10, 10], .Always)
    imgui.set_next_window_size(g, f32.[620, 460], .Always)
    if imgui.begin(g, "Sizes") {
        imgui.text_unformatted(g, "Every frame a new size, and new letters:")
        size :: 14 + cast[f32](frame) * 9
        imgui.push_font(g, null, size)
        imgui.text(g, "% px: Hemera", size)
        if frame % 3 == 0 {
            imgui.text_unformatted(g, "ΑΒΓΔΕΖ αβγδεζ")
        }
        else if frame % 3 == 1 {
            imgui.text_unformatted(g, "АБВГДЕ абвгде")
        }
        else {
            imgui.text_unformatted(g, "ÀÉÎÕÜ àéîõü")
        }
        imgui.pop_font(g)
    }
    imgui.end(g)
    imgui.render(g)
}

/**
 * The font atlas's texture made, updated with each new glyph (a partial update), made anew larger as the sizes grow,
 * and the old one destroyed, all through ImTextureData; each frame what backends/cpu draws from the same requests.
 */
vulkan_makes_updates_and_destroys_textures #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, textures_through_frames(t, device))
}

textures_through_frames :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    ui :: open_vulkan_ui(t, device, 640, 480)?
    defer close_vulkan_ui(ui, device)
    cpu :: new_cpu_ui(640, 480)
    defer free_cpu_ui(cpu)

    requests := TextureRequests.{}
    destroyed : i32 = 0
    frames :: cast[i32](14)
    // The last frames draw nothing new: the old textures' unused frames reach ImageCount, and they're destroyed
    for frame in cast[i32](0)..<(frames + 4) {
        font_frame(ui.g, min(frame, frames - 1))
        font_frame(cpu.g, min(frame, frames - 1))
        count_texture_requests(ui.g, &requests)
        gpu :: render_vulkan(t, ui, device)?
        render_cpu(cpu)
        name :: strings.format("font_frame_%", frame) or_else ""
        _ = expect_matches_cpu(t, name, &cpu.target, gpu, FONT_LIMITS)
        strings.free_string(name)
        runtime.free_array(gpu)
        // After render_draw_data, each texture is as it asked: made, up to date, or destroyed
        for tex in ui.g.platform_io.textures {
            if tex.status == .Destroyed {
                destroyed += 1
                testing.expect_eq(t, tex.tex_id, imgui.ImTextureID_Invalid, "a destroyed texture has no ID")
                testing.expect(t, tex.backend_user_data == null, "nor the backend's data")
            }
            else if tex.status != .WantDestroy {
                testing.expect_eq(t, tex.status, imgui.ImTextureStatus.OK, "a texture's requests are done")
                testing.expect_ne(t, tex.tex_id, imgui.ImTextureID_Invalid, "a texture made has an ID")
            }
        }
    }
    testing.expect_ge(t, requests.creates, 2, "the atlas's texture was made, and made anew larger")
    testing.expect_gt(t, requests.updates, 0, "new glyphs updated it")
    testing.expect_gt(t, requests.destroys, 0, "the smaller one was let go of")
    return testing.require_gt(t, destroyed, 0, "and destroyed")
}

/**
 * User textures: add_texture gives a descriptor set an image is drawn by, remove_texture frees it, and the pool's sets
 * are reused; with the caller's own descriptor pool, InitInfo.DescriptorPool.
 */
vulkan_adds_and_removes_user_textures #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, user_textures(t, device))
}

/** A frame of one image, the user texture by an ID, filling (0, 0) to (64, 64). */
image_frame :: fn(g : ptr[mut imgui.ImGuiContext], id : imgui.ImTextureID) {
    imgui.new_frame(g)
    background :: imgui.get_background_draw_list(g, imgui.get_main_viewport(g))
    imgui.draw_list_add_image(background, imgui.ImTextureRef.{tex_id = id}, f32.[0, 0], f32.[64, 64])
    imgui.render(g)
}

/** A pixel's red, green, blue and alpha, from pixels red first, width wide. */
pixel_at :: fn(pixels : u8[], width : usize, x : usize, y : usize) -> u8[4] {
    at :: (y * width + x) * 4
    if pixels.count >= 4 && at <= pixels.count - 4 {
        return u8.[pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]]
    }
    return u8.[0, 0, 0, 0]
}

/** A texture of one colour, for user_textures. */
solid_texture :: fn(
    t : ptr[mut testing.T],
    device : ptr[mut TestDevice],
    color : u8[4]
) -> Result[TestTexture, testing.Stopped] {
    pixels, _ :: runtime.new_array(u8, 8 * 8 * 4)
    defer runtime.free_array(pixels)
    for byte, i in pixels {
        pixels[i] = color[i % 4]
    }
    return create_test_texture(t, device, 8, 8, pixels)
}

user_textures :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    // The caller's pool, with room for the atlas and two more, and the samplers
    sizes :: vk.VkDescriptorPoolSize.[
        vk.VkDescriptorPoolSize.{type = .VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, descriptorCount = 3},
        vk.VkDescriptorPoolSize.{
            type = .VK_DESCRIPTOR_TYPE_SAMPLER,
            descriptorCount = IMGUI_IMPL_VULKAN_MINIMUM_SAMPLER_POOL_SIZE,
        }
    ]
    frame :: memory.make_arena() or_else {
        return testing.require(t, false, "memory for the arena")
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    pool_info := vk.VkDescriptorPoolCreateInfo.{
        flags = vk.VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT,
        maxSets = 3 + IMGUI_IMPL_VULKAN_MINIMUM_SAMPLER_POOL_SIZE,
        poolSizeCount = 2,
        pPoolSizes = &memory.new_value(sizes, from_frame)[0],
    }
    pool : vk.VkDescriptorPool
    require_vk(t, vk.vkCreateDescriptorPool(device.device, &pool_info, null, &pool), "vkCreateDescriptorPool")?
    defer vk.vkDestroyDescriptorPool(device.device, pool, null)

    ui :: open_vulkan_ui(t, device, 64, 64, VulkanUiOptions.{pool = pool})?
    defer close_vulkan_ui(ui, device)
    red := solid_texture(t, device, u8.[255, 0, 0, 255])?
    defer destroy_test_texture(device, &red)
    blue := solid_texture(t, device, u8.[0, 0, 255, 255])?
    defer destroy_test_texture(device, &blue)

    // The atlas takes one of the pool's three sets once the first frame is drawn, leaving two
    red_set := add_texture(ui.g, red.view, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
    testing.require_ne(t, cast[u64](red_set), cast[u64](0), "add_texture gives a descriptor set")?
    image_frame(ui.g, cast[imgui.ImTextureID](red_set))
    drawn :: render_vulkan(t, ui, device)?
    testing.expect_eq(t, pixel_at(drawn, 64, 32, 32), u8.[255, 0, 0, 255], "the image is the red texture")
    runtime.free_array(drawn)

    // Each set given back is there for the next: more add_texture calls than the pool holds
    for round in 0..<4 {
        remove_texture(ui.g, red_set)
        blue_set :: add_texture(ui.g, blue.view, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
        image_frame(ui.g, cast[imgui.ImTextureID](blue_set))
        blue_drawn :: render_vulkan(t, ui, device)?
        testing.expect_eq(t, pixel_at(blue_drawn, 64, 32, 32), u8.[0, 0, 255, 255], "the image is the blue texture")
        runtime.free_array(blue_drawn)
        remove_texture(ui.g, blue_set)
        red_set = add_texture(ui.g, red.view, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
    }
    remove_texture(ui.g, red_set)
    return .Ok
}

// [SECTION] Buffers, clip rects, callbacks

/** A frame of count filled rectangles, 4 × 3 pixels each, in rows, each its own colour, on the background. */
rects_frame :: fn(g : ptr[mut imgui.ImGuiContext], count : i32) {
    imgui.new_frame(g)
    background :: imgui.get_background_draw_list(g, imgui.get_main_viewport(g))
    across :: cast[i32](g.io.display_size.x) / 4
    for i in cast[i32](0)..<count {
        x :: cast[f32]((i % across) * 4)
        y :: cast[f32](((i / across) * 3) % cast[i32](g.io.display_size.y))
        color :: imgui.im_col32(cast[u32](i * 37) & 0xFF, cast[u32](i * 11) & 0xFF, cast[u32](i / 7) & 0xFF, 255)
        imgui.draw_list_add_rect_filled(background, f32.[x, y], f32.[x + 4, y + 3], color)
    }
    imgui.render(g)
}

/**
 * The vertex and index buffers grow with the frames: from a few rectangles to more than 65536 vertices (16-bit
 * indexes with ImDrawCmd.VtxOffset), each frame what backends/cpu draws, and each frame's buffers big enough.
 */
vulkan_grows_its_buffers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, growing_buffers(t, device))
}

growing_buffers :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    ui :: open_vulkan_ui(t, device, 640, 480)?
    defer close_vulkan_ui(ui, device)
    cpu :: new_cpu_ui(640, 480)
    defer free_cpu_ui(cpu)

    counts :: i32.[10, 10, 2000, 2000, 30000, 30000, 100]
    largest_vertices : vk.VkDeviceSize = 0
    for count, frame in counts {
        rects_frame(ui.g, count)
        rects_frame(cpu.g, count)
        gpu :: render_vulkan(t, ui, device)?
        render_cpu(cpu)
        name :: strings.format("rects_frame_%", frame) or_else ""
        _ = expect_matches_cpu(t, name, &cpu.target, gpu, RECT_LIMITS)
        strings.free_string(name)
        runtime.free_array(gpu)

        // This frame's buffers hold its vertices and indexes
        draw_data :: imgui.get_draw_data(ui.g) or_return testing.require(t, false, "render left draw data")
        user_data :: imgui.get_main_viewport(ui.g).renderer_user_data
        testing.require(t, user_data != null, "the main viewport has the backend's data")?
        viewport_data :: cast[ptr[mut ViewportData]](user_data)
        buffers :: &viewport_data.RenderBuffers
        testing.require_eq(t, buffers.Count, cast[u32](2), "a frame's buffers for each of ImageCount")?
        frame_index :: cast[usize](buffers.Index)
        if frame_index >= buffers.FrameRenderBuffers.count {
            return testing.require(t, false, "the frame's buffers are there")
        }
        rb :: &buffers.FrameRenderBuffers[frame_index]
        testing.expect_ge(
            t,
            rb.VertexBufferSize,
            cast[vk.VkDeviceSize](draw_data.total_vtx_count) * cast[vk.VkDeviceSize](size_of(imgui.ImDrawVert)),
            "the vertex buffer holds the frame's vertices"
        )
        testing.expect_ge(
            t,
            rb.IndexBufferSize,
            cast[vk.VkDeviceSize](draw_data.total_idx_count) * cast[vk.VkDeviceSize](size_of(imgui.ImDrawIdx)),
            "the index buffer holds its indexes"
        )
        largest_vertices = max(largest_vertices, rb.VertexBufferSize)
    }
    return testing.require_gt(
        t,
        largest_vertices,
        cast[vk.VkDeviceSize](65536) * cast[vk.VkDeviceSize](size_of(imgui.ImDrawVert)),
        "the buffers grew past 65536 vertices"
    )
}

/** Clip rects: a rectangle's area, filled where each clip lets it be, some partly off the target, one wholly. */
CLIPS :: f32[4].[
    f32.[10, 10, 60, 50],
    f32.[-40, 100, 30, 140],
    f32.[600, 440, 700, 520],
    f32.[700, 10, 800, 60],
    f32.[200, -30, 260, 20]
]

/** A frame of CLIPS, each clipping a rectangle twice its size, in its own colour. */
clips_frame :: fn(g : ptr[mut imgui.ImGuiContext]) {
    imgui.new_frame(g)
    background :: imgui.get_background_draw_list(g, imgui.get_main_viewport(g))
    for clip, i in CLIPS {
        imgui.draw_list_push_clip_rect(background, f32.[clip[0], clip[1]], f32.[clip[2], clip[3]])
        imgui.draw_list_add_rect_filled(
            background,
            f32.[clip[0] - 20, clip[1] - 20],
            f32.[clip[2] + 20, clip[3] + 20],
            imgui.im_col32(cast[u32](40 + i * 50), 200, cast[u32](250 - i * 40), 255)
        )
        imgui.draw_list_pop_clip_rect(background)
    }
    imgui.render(g)
}

/**
 * Clip rects are scissors: inside one its rectangle is drawn, outside the clear colour shows, and one partly or wholly
 * off the target is clamped to it (vkCmdSetScissor takes nothing outside it, which the validation layer checks).
 */
vulkan_clips_to_clip_rects #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, clips(t, device))
}

clips :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    ui :: open_vulkan_ui(t, device, 640, 480)?
    defer close_vulkan_ui(ui, device)
    cpu :: new_cpu_ui(640, 480)
    defer free_cpu_ui(cpu)
    clips_frame(ui.g)
    clips_frame(cpu.g)
    gpu :: render_vulkan(t, ui, device)?
    defer runtime.free_array(gpu)
    render_cpu(cpu)
    _ = expect_matches_cpu(t, "clips", &cpu.target, gpu, RECT_LIMITS)

    clear :: u8.[CLEAR_RED, CLEAR_GREEN, CLEAR_BLUE, 255]
    // The first clip, wholly on the target: its corners in, the pixels around it out
    inside :: u8.[40, 200, 250, 255]
    testing.expect_eq(t, pixel_at(gpu, 640, 10, 10), inside, "the clip's top left pixel is drawn")
    testing.expect_eq(t, pixel_at(gpu, 640, 59, 49), inside, "and its bottom right")
    testing.expect_eq(t, pixel_at(gpu, 640, 9, 10), clear, "the pixel left of it isn't")
    testing.expect_eq(t, pixel_at(gpu, 640, 10, 9), clear, "nor the one above")
    testing.expect_eq(t, pixel_at(gpu, 640, 60, 49), clear, "nor the one right")
    testing.expect_eq(t, pixel_at(gpu, 640, 59, 50), clear, "nor the one below")
    // Partly off the left, the bottom right and the top: clamped
    testing.expect_eq(t, pixel_at(gpu, 640, 0, 100), u8.[90, 200, 210, 255], "the clip off the left is drawn to it")
    testing.expect_eq(t, pixel_at(gpu, 640, 30, 100), clear, "and not past its right")
    testing.expect_eq(t, pixel_at(gpu, 640, 639, 479), u8.[140, 200, 170, 255], "the clip off the corner too")
    testing.expect_eq(t, pixel_at(gpu, 640, 230, 0), u8.[240, 200, 90, 255], "the clip off the top too")
    testing.expect_eq(t, pixel_at(gpu, 640, 230, 20), clear, "and not past its bottom")
    return .Ok
}

/** What test_callback saw, in its command's user data. */
CallbackSeen :: struct {
    calls : i32,
    /** The render state's command buffer, while render_draw_data ran the callback. */
    command_buffer : vk.VkCommandBuffer,
    /** Whether get_render_state gave one. */
    had_state : bool,
}

/**
 * A user callback: records what it sees, then breaks the state the backend set up (a 1 × 1 viewport), which the
 * ResetRenderState callback after it must set up again.
 */
test_callback :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {
    if cmd.user_callback_data == null {
        return void
    }
    seen :: cast[ptr[mut CallbackSeen]](cmd.user_callback_data)
    seen.calls += 1
    data :: parent_list.data or_return void
    g :: data.context_ or_return void
    state :: get_render_state(g) or_return void
    seen.had_state = true
    seen.command_buffer = state.CommandBuffer
    viewport := vk.VkViewport.{x = 0, y = 0, width = 1, height = 1, minDepth = 0, maxDepth = 1}
    vk.vkCmdSetViewport(state.CommandBuffer, 0, 1, &viewport)
}

/** Stripes 4 texels wide and 1 high: black, white, black, white. */
STRIPES :: u8.[0, 0, 0, 255, 255, 255, 255, 255, 0, 0, 0, 255, 255, 255, 255, 255]

/** Where callbacks_frame draws the stripes, each 64 × 16: nearest, linear, after a reset, after the user callback. */
STRIPES_AT :: f32.[0, 80, 160, 240]

/**
 * A frame of the stripes four times: with the nearest sampler; with the linear one; with nearest then
 * ResetRenderState (which sets linear again); and after test_callback broke the viewport, and ResetRenderState.
 */
callbacks_frame :: fn(
    g : ptr[mut imgui.ImGuiContext],
    stripes : imgui.ImTextureID,
    seen #escaping : ptr[mut CallbackSeen]
) {
    imgui.new_frame(g)
    background :: imgui.get_background_draw_list(g, imgui.get_main_viewport(g))
    platform_io :: &g.platform_io
    stripes_ref :: imgui.ImTextureRef.{tex_id = stripes}
    nearest :: platform_io.draw_callback_set_sampler_nearest or_else {
        return void
    }
    linear :: platform_io.draw_callback_set_sampler_linear or_else {
        return void
    }
    reset :: platform_io.draw_callback_reset_render_state or_else {
        return void
    }
    imgui.draw_list_add_callback(background, nearest)
    imgui.draw_list_add_image(background, stripes_ref, f32.[STRIPES_AT[0], 0], f32.[STRIPES_AT[0] + 64, 16])
    imgui.draw_list_add_callback(background, linear)
    imgui.draw_list_add_image(background, stripes_ref, f32.[STRIPES_AT[1], 0], f32.[STRIPES_AT[1] + 64, 16])
    imgui.draw_list_add_callback(background, nearest)
    imgui.draw_list_add_callback(background, reset)
    imgui.draw_list_add_image(background, stripes_ref, f32.[STRIPES_AT[2], 0], f32.[STRIPES_AT[2] + 64, 16])
    imgui.draw_list_add_callback(background, test_callback, seen)
    imgui.draw_list_add_callback(background, reset)
    imgui.draw_list_add_image(background, stripes_ref, f32.[STRIPES_AT[3], 0], f32.[STRIPES_AT[3] + 64, 16])
    imgui.render(g)
}

/**
 * The draw callbacks: platform_io's sampler callbacks pick nearest or linear sampling for what follows, and its
 * ResetRenderState callback sets the backend's state up again (linear sampling, the viewport) after a user callback
 * changed it; a user callback is called with the render state, from get_render_state.
 */
vulkan_runs_the_draw_callbacks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, callbacks(t, device))
}

callbacks :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    ui :: open_vulkan_ui(t, device, 320, 16)?
    defer close_vulkan_ui(ui, device)
    testing.require(t, ui.g.platform_io.draw_callback_set_sampler_nearest != null, "init sets the sampler callbacks")?
    testing.require(t, ui.g.platform_io.draw_callback_reset_render_state != null, "and the reset callback")?
    texture := create_test_texture(t, device, 4, 1, STRIPES[0..<STRIPES.count])?
    defer destroy_test_texture(device, &texture)
    set :: add_texture(ui.g, texture.view, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
    defer remove_texture(ui.g, set)

    seen :: new(CallbackSeen)
    defer free(seen)
    callbacks_frame(ui.g, cast[imgui.ImTextureID](set), seen)
    pixels :: render_vulkan(t, ui, device)?
    defer runtime.free_array(pixels)

    testing.expect_eq(t, seen.calls, 1, "the user callback was called once")
    testing.expect(t, seen.had_state, "with the render state")
    testing.expect(
        t,
        cast[rawptr](seen.command_buffer) == cast[rawptr](device.command_buffer),
        "whose command buffer is the one render_draw_data records into"
    )
    testing.expect(t, get_render_state(ui.g) == null, "and none after render_draw_data")

    /*
     * Each texel is 16 pixels wide: pixel 15's centre, 15.5, is texel 0.97, between texel 0's centre and texel 1's;
     * pixel 16's is 1.03. Nearest gives texel 0 then texel 1 (black, white); linear gives about 47% white, then 53%.
     */
    for at, i in STRIPES_AT {
        left :: pixel_at(pixels, 320, cast[usize](at) + 15, 8)[0]
        right :: pixel_at(pixels, 320, cast[usize](at) + 16, 8)[0]
        what :: if i == 1 { "linear" } else if i == 2 { "reset after nearest" } else { "reset after the user callback" }
        if i == 0 {
            testing.expect_eq(t, left, cast[u8](0), "nearest: the last pixel of the black texel is black")
            testing.expect_eq(t, right, cast[u8](255), "nearest: the first of the white texel is white")
            continue
        }
        if !testing.expect_within(t, left, cast[u8](110), cast[u8](130), what)
            || !testing.expect_within(t, right, cast[u8](125), cast[u8](145), what) {
            testing.note(
                t,
                "% gave % and % either side of the texels' edge, where linear gives 119.5 and 135.5",
                what,
                left,
                right
            )
        }
    }
    // The last stripes are whole: the viewport was set up again
    testing.expect_eq(
        t,
        pixel_at(pixels, 320, cast[usize](STRIPES_AT[3]) + 2, 8)[0],
        cast[u8](0),
        "the reset restored the viewport"
    )
    testing.expect_eq(t, pixel_at(pixels, 320, cast[usize](STRIPES_AT[3]) + 56, 8)[0], cast[u8](255), "all of it")
    return .Ok
}

// [SECTION] Pipelines, init and shutdown

/**
 * Without a render pass or rendering formats in InitInfo, init makes no pipeline, and create_main_pipeline makes it
 * later, as upstream allows; making it again replaces it. set_min_image_count with the count init had does nothing.
 */
vulkan_makes_its_main_pipeline_later #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, main_pipeline_later(t, device))
}

main_pipeline_later :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    frame :: memory.make_arena() or_else {
        return testing.require(t, false, "memory for the arena")
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    ui :: open_vulkan_ui(t, device, 64, 64, VulkanUiOptions.{no_pipeline = true})?
    defer close_vulkan_ui(ui, device)
    bd :: get_backend_data(ui.g) or_return testing.require(t, false, "init set the backend's data")
    testing.expect_eq(t, cast[u64](bd.Pipeline), cast[u64](0), "init made no pipeline")

    pipeline_info := pipeline_info_for(&ui.target, false, from_frame)
    create_main_pipeline(ui.g, &pipeline_info)
    testing.require_ne(t, cast[u64](bd.Pipeline), cast[u64](0), "create_main_pipeline made it")?
    // Again: the first is destroyed, which the validation layer would report at the end otherwise
    create_main_pipeline(ui.g, &pipeline_info)
    set_min_image_count(ui.g, 2)

    pixels := user_texture_pixels(8, 8)
    defer runtime.free_array(pixels)
    texture := create_test_texture(t, device, 8, 8, pixels)?
    defer destroy_test_texture(device, &texture)
    set :: add_texture(ui.g, texture.view, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
    defer remove_texture(ui.g, set)
    image_frame(ui.g, cast[imgui.ImTextureID](set))
    drawn :: render_vulkan(t, ui, device)?
    defer runtime.free_array(drawn)
    // Texel (0, 0) is the checker's white at half alpha over the clear colour
    corner :: pixel_at(drawn, 64, 0, 0)
    return testing.require(
        t,
        corner[0] > CLEAR_RED && corner[1] > CLEAR_GREEN && corner[2] > CLEAR_BLUE,
        "the pipeline draws"
    )
}

/**
 * Shutdown leaves nothing alive: after frames with the atlas's textures made and replaced, user textures added (one
 * left unremoved, which the backend's pool takes with it), and a second init on the same context, the device is
 * destroyed with nothing on it the validation layer reports; and the context's IO is as it was before init.
 */
vulkan_shuts_down_leaving_nothing_alive #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc isn't ported yet")
    }
    device :: open_test_device(t)?
    return end_test_device(t, device, shutdown_leaves_nothing(t, device))
}

shutdown_leaves_nothing :: fn(t : ptr[mut testing.T], device : ptr[mut TestDevice]) -> testing.Outcome {
    frame :: memory.make_arena() or_else {
        return testing.require(t, false, "memory for the arena")
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    ui :: open_vulkan_ui(t, device, 640, 480)?
    defer close_vulkan_ui(ui, device)
    pixels := user_texture_pixels(8, 8)
    defer runtime.free_array(pixels)
    texture := create_test_texture(t, device, 8, 8, pixels)?
    defer destroy_test_texture(device, &texture)

    for round in 0..<2 {
        kept :: add_texture(ui.g, texture.view, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
        removed :: add_texture(ui.g, texture.view, .VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
        remove_texture(ui.g, removed)
        for frame_index in cast[i32](0)..<6 {
            font_frame(ui.g, frame_index * 2)
            drawn :: render_vulkan(t, ui, device)?
            runtime.free_array(drawn)
        }
        testing.expect_ne(t, cast[u64](kept), cast[u64](0), "the kept texture has a set")

        _ = vk.vkDeviceWaitIdle(device.device)
        shutdown(ui.g)
        ui.initialized = false
        testing.expect(t, ui.g.io.backend_renderer_user_data == null, "shutdown takes the backend's data")
        testing.expect_eq(t, ui.g.io.backend_renderer_name, "", "and its name")
        testing.expect_eq(
            t,
            ui.g.io.backend_flags
                & (imgui.ImGuiBackendFlags_RendererHasVtxOffset | imgui.ImGuiBackendFlags_RendererHasTextures),
            cast[imgui.ImGuiBackendFlags](0),
            "and its flags"
        )
        for tex in ui.g.platform_io.textures {
            testing.expect_eq(t, tex.tex_id, imgui.ImTextureID_Invalid, "the atlas's texture is let go of")
        }
        if round == 0 {
            // Again, on the same context
            info := InitInfo.{
                ApiVersion = vk.VK_API_VERSION_1_3,
                Instance = device.instance,
                PhysicalDevice = device.physical_device,
                Device = device.device,
                QueueFamily = device.queue_family,
                Queue = device.queue,
                MinImageCount = 2,
                ImageCount = 2,
                DescriptorPoolSize = IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE + 8,
                PipelineInfoMain = pipeline_info_for(&ui.target, false, from_frame),
            }
            ui.initialized = init(ui.g, &info)
            testing.require(t, ui.initialized, "init works again after shutdown")?
        }
    }
    return .Ok
}

// [SECTION] The swap chain helpers, on a window

/** A window's surface, from its native handle: vkCreateWin32SurfaceKHR on Windows; None elsewhere, or when it fails. */
create_window_surface :: fn(device : ptr[TestDevice], opened : ptr[window.Window]) -> vk.VkSurfaceKHR? {
    #if OS == .Windows {
        match window.native_handle(opened) {
            case Win32(handle) => {
                info := vk.VkWin32SurfaceCreateInfoKHR.{hinstance = handle.instance, hwnd = handle.window}
                surface : vk.VkSurfaceKHR
                if vk.vkCreateWin32SurfaceKHR(device.instance, &info, null, &surface) != .VK_SUCCESS {
                    return null
                }
                return surface
            }
            case _ => return null
        }
    }
    #else {
        return null
    }
}

/** What the helpers' test keeps for its frames, as upstream's example keeps it in globals. */
WindowTest :: struct {
    wd : HWindow,
    /** Whether a frame found the swap chain out of date or suboptimal, so it's made again before the next. */
    rebuild : bool,
    /** How many frames were presented. */
    presented : i32,
}

/** Upstream's example's FrameRender: acquire an image, record the frame into its framebuffer, submit. */
window_frame_render :: fn(
    t : ptr[mut testing.T],
    device : ptr[TestDevice],
    test : ptr[mut WindowTest],
    g : ptr[mut imgui.ImGuiContext]
) -> testing.Outcome {
    frame :: memory.make_arena() or_else {
        return testing.require(t, false, "memory for the arena")
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    vk_device :: device.device
    wd :: &test.wd
    semaphore_index :: cast[usize](wd.SemaphoreIndex)
    if semaphore_index >= wd.FrameSemaphores.count {
        return testing.require(t, false, "a frame's semaphores are there")
    }
    semaphores :: wd.FrameSemaphores[semaphore_index]
    err :: vk.vkAcquireNextImageKHR(
        vk_device,
        wd.Swapchain,
        0xFFFF_FFFF_FFFF_FFFF,
        semaphores.ImageAcquiredSemaphore,
        cast[vk.VkFence](0),
        &wd.FrameIndex
    )
    if err == .VK_ERROR_OUT_OF_DATE_KHR || err == .VK_SUBOPTIMAL_KHR {
        test.rebuild = true
    }
    if err == .VK_ERROR_OUT_OF_DATE_KHR {
        return .Ok
    }
    if err != .VK_SUBOPTIMAL_KHR {
        require_vk(t, err, "vkAcquireNextImageKHR")?
    }
    image_index :: cast[usize](wd.FrameIndex)
    if image_index >= wd.Frames.count {
        return testing.require(t, false, "the image's frame is there")
    }
    fd :: &wd.Frames[image_index]
    require_vk(t, vk.vkWaitForFences(vk_device, 1, &fd.Fence, true, 0xFFFF_FFFF_FFFF_FFFF), "vkWaitForFences")?
    require_vk(t, vk.vkResetFences(vk_device, 1, &fd.Fence), "vkResetFences")?
    require_vk(t, vk.vkResetCommandPool(vk_device, fd.CommandPool, 0), "vkResetCommandPool")?
    begin_info := vk.VkCommandBufferBeginInfo.{flags = vk.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT}
    require_vk(t, vk.vkBeginCommandBuffer(fd.CommandBuffer, &begin_info), "vkBeginCommandBuffer")?
    pass_begin := vk.VkRenderPassBeginInfo.{
        renderPass = wd.RenderPass,
        framebuffer = fd.Framebuffer,
        renderArea = vk.VkRect2D.{extent = vk.VkExtent2D.{width = cast[u32](wd.Width), height = cast[u32](wd.Height)}},
        clearValueCount = 1,
        pClearValues = memory.new_value(wd.ClearValue, from_frame),
    }
    vk.vkCmdBeginRenderPass(fd.CommandBuffer, &pass_begin, .VK_SUBPASS_CONTENTS_INLINE)
    draw_data :: imgui.get_draw_data(g) or_return testing.require(t, false, "render left draw data")
    render_draw_data(g, draw_data, fd.CommandBuffer)
    vk.vkCmdEndRenderPass(fd.CommandBuffer)
    submit := vk.VkSubmitInfo.{
        waitSemaphoreCount = 1,
        pWaitSemaphores = memory.new_value(semaphores.ImageAcquiredSemaphore, from_frame),
        pWaitDstStageMask = memory.new_value(vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, from_frame),
        commandBufferCount = 1,
        pCommandBuffers = memory.new_value(fd.CommandBuffer, from_frame),
        signalSemaphoreCount = 1,
        pSignalSemaphores = memory.new_value(semaphores.RenderCompleteSemaphore, from_frame),
    }
    require_vk(t, vk.vkEndCommandBuffer(fd.CommandBuffer), "vkEndCommandBuffer")?
    return require_vk(t, vk.vkQueueSubmit(device.queue, 1, &submit, fd.Fence), "vkQueueSubmit")
}

/** Upstream's example's FramePresent: present the frame's image, and move to the next semaphores. */
window_frame_present :: fn(
    t : ptr[mut testing.T],
    device : ptr[TestDevice],
    test : ptr[mut WindowTest]
) -> testing.Outcome {
    if test.rebuild {
        return .Ok
    }
    frame :: memory.make_arena() or_else {
        return testing.require(t, false, "memory for the arena")
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    wd :: &test.wd
    semaphore_index :: cast[usize](wd.SemaphoreIndex)
    if semaphore_index >= wd.FrameSemaphores.count {
        return testing.require(t, false, "a frame's semaphores are there")
    }
    info := vk.VkPresentInfoKHR.{
        waitSemaphoreCount = 1,
        pWaitSemaphores = memory.new_value(wd.FrameSemaphores[semaphore_index].RenderCompleteSemaphore, from_frame),
        swapchainCount = 1,
        pSwapchains = memory.new_value(wd.Swapchain, from_frame),
        pImageIndices = memory.new_value(wd.FrameIndex, from_frame),
    }
    err :: vk.vkQueuePresentKHR(device.queue, &info)
    if err == .VK_ERROR_OUT_OF_DATE_KHR || err == .VK_SUBOPTIMAL_KHR {
        test.rebuild = true
    }
    if err == .VK_ERROR_OUT_OF_DATE_KHR {
        return .Ok
    }
    if err != .VK_SUBOPTIMAL_KHR {
        require_vk(t, err, "vkQueuePresentKHR")?
    }
    wd.SemaphoreIndex = (wd.SemaphoreIndex + 1) % wd.SemaphoreCount // Now we can use the next set of semaphores
    test.presented += 1
    return .Ok
}

/**
 * The swap chain helpers, as upstream's example uses them: a window (hidden), its surface, an HWindow made by
 * h_create_or_resize_window with the surface's format and FIFO, the backend initialized for its render pass, frames
 * rendered and presented, the window made again at another size, and everything destroyed. Skipped without a display.
 */
vulkan_helpers_present_to_a_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !IMGUI_IMPL_VULKAN_PORTED || !IMGUI_IMPL_VULKAN_HELPERS_PORTED {
        return testing.skip(t, "imgui_impl_vulkan.hsc or imgui_impl_vulkan_helpers.hsc isn't ported yet")
    }
    opened :: window.open(
        window.Options.{title = "imgui_impl_vulkan tests", width = 320, height = 240, visible = false}
    ) or_else {
        return testing.skip(t, "no window: there's no display")
    }
    defer window.close(opened)
    device :: open_test_device_with(t, TestDeviceOptions.{surface = true})?
    return end_test_device(t, device, present_to_a_window(t, device, opened))
}

present_to_a_window :: fn(
    t : ptr[mut testing.T],
    device : ptr[mut TestDevice],
    opened : ptr[mut window.Window]
) -> testing.Outcome {
    frame :: memory.make_arena() or_else {
        return testing.require(t, false, "memory for the arena")
    }
    defer memory.free_arena(frame)
    from_frame :: memory.arena_allocator(frame)
    surface :: create_window_surface(device, opened) or_return testing.require(t, false, "the window has a surface")
    defer vk.vkDestroySurfaceKHR(device.instance, surface, null)
    supported : vk.VkBool32 = false
    require_vk(
        t,
        vk.vkGetPhysicalDeviceSurfaceSupportKHR(device.physical_device, device.queue_family, surface, &supported),
        "vkGetPhysicalDeviceSurfaceSupportKHR"
    )?
    testing.require(t, cast[bool](supported), "the queue presents to the surface")?

    // Upstream's example's SetupVulkanWindow
    test := WindowTest.{}
    wd :: &test.wd
    wd.Surface = surface
    request_formats :: vk.VkFormat.[
        .VK_FORMAT_B8G8R8A8_UNORM,
        .VK_FORMAT_R8G8B8A8_UNORM,
        .VK_FORMAT_B8G8R8_UNORM,
        .VK_FORMAT_R8G8B8_UNORM
    ]
    wd.SurfaceFormat = h_select_surface_format(
        device.physical_device,
        surface,
        request_formats[0..<request_formats.count],
        .VK_COLOR_SPACE_SRGB_NONLINEAR_KHR
    )
    present_modes :: vk.VkPresentModeKHR.[.VK_PRESENT_MODE_FIFO_KHR]
    wd.PresentMode = h_select_present_mode(device.physical_device, surface, present_modes[0..<present_modes.count])
    testing.expect_eq(t, wd.PresentMode, vk.VkPresentModeKHR.VK_PRESENT_MODE_FIFO_KHR, "FIFO, which every surface has")
    min_image_count :: cast[u32](2)
    h_create_or_resize_window(
        device.instance,
        device.physical_device,
        device.device,
        wd,
        device.queue_family,
        null,
        320,
        240,
        min_image_count,
        0
    )
    defer h_destroy_window(device.instance, device.device, wd, null)
    testing.require_ne(t, cast[u64](wd.Swapchain), cast[u64](0), "the window has a swap chain")?
    testing.require_ne(t, cast[u64](wd.RenderPass), cast[u64](0), "and a render pass")?
    testing.require_ge(t, wd.ImageCount, min_image_count, "of at least min_image_count images")?
    testing.require_eq(t, wd.Frames.count, cast[usize](wd.ImageCount), "a frame for each")?

    g :: new_test_context(cast[u32](wd.Width), cast[u32](wd.Height))
    defer imgui.destroy_context(g)
    info := InitInfo.{
        ApiVersion = vk.VK_API_VERSION_1_3,
        Instance = device.instance,
        PhysicalDevice = device.physical_device,
        Device = device.device,
        QueueFamily = device.queue_family,
        Queue = device.queue,
        DescriptorPoolSize = IMGUI_IMPL_VULKAN_MINIMUM_SAMPLED_IMAGE_POOL_SIZE,
        MinImageCount = min_image_count,
        ImageCount = wd.ImageCount,
        PipelineInfoMain = PipelineInfo.{RenderPass = wd.RenderPass},
    }
    testing.require(t, init(g, &info), "init")?
    defer {
        _ = vk.vkDeviceWaitIdle(device.device)
        shutdown(g)
    }

    state := WindowsState.{}
    sizes :: i32[2].[i32.[320, 240], i32.[400, 300]]
    for size, i in sizes {
        if i > 0 {
            window.set_size(opened, window.Size.{width = cast[u32](size[0]), height = cast[u32](size[1])})
            _ = window.poll_events(opened)
            test.rebuild = true
        }
        for each in 0..<4 {
            _ = window.poll_events(opened)
            // Upstream's example's main loop: the swap chain made again at the window's size when it's out of date
            if test.rebuild {
                drawn :: window.size(opened)
                set_min_image_count(g, min_image_count)
                h_create_or_resize_window(
                    device.instance,
                    device.physical_device,
                    device.device,
                    wd,
                    device.queue_family,
                    null,
                    cast[i32](drawn.width),
                    cast[i32](drawn.height),
                    min_image_count,
                    0
                )
                wd.FrameIndex = 0
                test.rebuild = false
                testing.require_eq(t, wd.Frames.count, cast[usize](wd.ImageCount), "a frame for each image")?
            }
            g.io.display_size = f32.[cast[f32](wd.Width), cast[f32](wd.Height)]
            windows_frame(g, &state)
            window_frame_render(t, device, &test, g)?
            window_frame_present(t, device, &test)?
        }
        testing.expect_ge(t, test.presented, cast[i32]((i + 1) * 3), "the frames were presented")
        testing.expect_eq(t, wd.Width, size[0], "the swap chain is the window's width")
        testing.expect_eq(t, wd.Height, size[1], "and its height")
    }
    return .Ok
}
