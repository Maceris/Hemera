package ui_retained_pictures

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import png from "std:encoding/png"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained from "vendor:ui_retained"
import ui_retained_automation from "vendor:ui_retained/automation"

/** How something should look. */
Picture :: struct {
    /** What its files are named by: a file's name, without its ending. */
    name : string,
    /** A PNG of it; empty for none yet, which nothing is like. */
    png : u8[],
}

/** How many frames a node has to come to look as it should: a scroll area's bar, say, shows a frame after it does. */
SETTLING_FRAMES :: 10

/** What's near enough. */
Tolerance :: struct {
    /** How far any of a pixel's red, green and blue may be from the reference's, of 255. */
    amount : u8 = 3,
    /** How many pixels may be further. */
    pixels : usize = 0,
}

/**
 * Take a picture of what ImGui last rendered.
 *
 * @param g The context, between imgui.render and the next imgui.new_frame, of a program with no renderer of its own:
 *     its textures are made and let go again.
 * @param background What's behind the windows, as imgui.im_col32 gives it.
 * @return Everything on the display, for png.free_image; null when nothing's been rendered, or the display has no size.
 */
take :: fn(g : ptr[mut imgui.ImGuiContext], background : u32 = 0xff1a_1614) -> png.Image? {
    draw_data :: imgui.get_draw_data(g) or_return null
    width :: draw_data.display_size.x * draw_data.framebuffer_scale.x
    height :: draw_data.display_size.y * draw_data.framebuffer_scale.y
    if !(width >= 1 && height >= 1 && width <= 16384 && height <= 16384) {
        return null
    }
    renderer : imgui_impl_cpu.Renderer
    flags :: g.io.backend_flags
    name :: g.io.backend_renderer_name
    imgui_impl_cpu.init(&renderer, &g.io)
    target : imgui_impl_cpu.Target
    defer imgui_impl_cpu.free_target(&target)
    imgui_impl_cpu.target_clear(&target, cast[usize](width), cast[usize](height), background)
    imgui_impl_cpu.render_draw_data(&target, &renderer, draw_data)
    imgui_impl_cpu.shutdown(&renderer, &g.io, &g.platform_io)
    g.io.backend_flags = flags
    g.io.backend_renderer_name = name
    image := png.Image.{width = target.width, height = target.height}
    runtime.array_reserve(&image.pixels, target.pixels.count)
    for at in cast[usize](0)..<target.width * target.height {
        // Blue, green, red
        for part in cast[usize](0)..<3 {
            from :: at * 4 + 2 - part
            runtime.array_add(&image.pixels, if from < target.pixels.count { target.pixels[from] } else { 0 })
        }
        runtime.array_add(&image.pixels, 255)
    }
    return image
}

/** A copy of part of a picture, cut to what's in it; of no size if none of it is. */
crop :: fn(image : ptr[png.Image], rect : imgui.ImRect) -> png.Image {
    left :: edge(intrinsics.floor(rect.min.x), image.width)
    top :: edge(intrinsics.floor(rect.min.y), image.height)
    right :: edge(intrinsics.ceil(rect.max.x), image.width)
    bottom :: edge(intrinsics.ceil(rect.max.y), image.height)
    if right <= left || bottom <= top {
        return png.Image.{}
    }
    part := png.Image.{width = right - left, height = bottom - top}
    for y in top..<bottom {
        for at in (y * image.width + left) * 4..<(y * image.width + right) * 4 {
            if at < image.pixels.count {
                runtime.array_add(&part.pixels, image.pixels[at])
            }
        }
    }
    return part
}

/** A place on a side as a whole number, from 0 to its end. */
edge :: fn(value : f32, end : usize) -> usize {
    if !(value > 0) {
        return 0
    }
    return if value >= cast[f32](end) { end } else { cast[usize](value) }
}

/** How two pictures differ. */
Comparison :: struct {
    /** Whether they're of one size; if not, the rest is 0. */
    same_size : bool,
    /** How many pixels are further off than was allowed. */
    different : usize,
    /** The most any of a pixel's parts is off by. */
    worst : i32,
}

/** How far a pixel is from another's: the most of its red, green, blue and alpha. */
pixel_distance :: fn(a : u8[], b : u8[], at : usize) -> i32 {
    most : i32 = 0
    for i in at * 4..<at * 4 + 4 {
        if i < a.count && i < b.count {
            off :: cast[i32](a[i]) - cast[i32](b[i])
            size :: if off < 0 { -off } else { off }
            most = if size > most { size } else { most }
        }
    }
    return most
}

/**
 * Compare two pictures.
 *
 * @param actual One.
 * @param reference The other.
 * @param amount How far off a pixel may be and not be counted.
 * @return How they differ.
 */
compare :: fn(actual : ptr[png.Image], reference : ptr[png.Image], amount : u8) -> Comparison {
    if actual.width != reference.width || actual.height != reference.height {
        return Comparison.{}
    }
    found := Comparison.{same_size = true}
    for at in cast[usize](0)..<actual.width * actual.height {
        off :: pixel_distance(actual.pixels, reference.pixels, at)
        found.worst = if off > found.worst { off } else { found.worst }
        if off > cast[i32](amount) {
            found.different += 1
        }
    }
    return found
}

/** A picture of where two of one size differ by more than amount: red there, and elsewhere the first, pale. */
difference :: fn(actual : ptr[png.Image], reference : ptr[png.Image], amount : u8) -> png.Image {
    made := png.Image.{width = actual.width, height = actual.height}
    for at in cast[usize](0)..<actual.width * actual.height {
        wrong :: pixel_distance(actual.pixels, reference.pixels, at) > cast[i32](amount)
        for part in cast[usize](0)..<4 {
            from :: at * 4 + part
            was :: if from < actual.pixels.count { actual.pixels[from] } else { 0 }
            byte : u8 = 255
            if wrong && (part == 1 || part == 2) {
                byte = 0
            }
            else if !wrong && part < 3 {
                byte = 191 + was / 4
            }
            runtime.array_add(&made.pixels, byte)
        }
    }
    return made
}

/** Write a picture as <folder>/<name><ending>; whether it was. */
save :: fn(image : ptr[png.Image], folder : string, name : string, ending : string) -> bool {
    file : u8[..]
    defer runtime.array_free(&file)
    if !png.encode(&file, image.pixels, image.width, image.height) {
        return false
    }
    path := strings.make_builder()
    defer strings.free_builder(&path)
    if folder.count > 0 {
        strings.builder_append(&path, folder)
        strings.builder_append(&path, "/")
    }
    strings.builder_append(&path, name)
    strings.builder_append(&path, ending)
    return os.write_entire_file(strings.builder_string(&path), string_of_bytes(file)) == null
}

/** The environment's folder for something, for ui_retained.free_text; empty for none. */
folder_for :: fn(variable : string) -> string {
    match os.get_environment(variable) {
        case Ok(value) => {
            kept :: ui_retained.copy_text(value)
            if value.count > 0 {
                strings.free_string(value)
            }
            return kept
        }
        case Error => return ""
    }
}

/** A picture of a node as it is, the frame that's open ended for it and another begun; of no size if it isn't shown. */
take_node :: fn(steps : ptr[ui_retained_automation.Steps], selector : string) -> png.Image {
    ctx :: steps.ctx
    g :: ctx.ui_context
    whole := png.Image.{}
    // What the open frame submitted, which the step before saw
    if ctx.frame_open {
        imgui.render(g)
        driver.viewports_mock_after_render(g)
        ctx.frame_open = false
        whole = take(g) or_else png.Image.{}
    }
    rect := imgui.ImRect.{max = g.io.display_size}
    if selector.count > 0 {
        node :: ui_retained.get(steps.ui, ui_retained.find(steps.ui, selector).node)
        match node {
            case Some(made) => rect = made.rect
            case None => rect = imgui.ImRect.{}
        }
    }
    driver.yield(ctx)
    part :: crop(&whole, rect)
    png.free_image(&whole)
    return part
}

/**
 * Expect a node, and whatever's over it, to look like a picture, waiting for the node to be shown, and then up to
 * SETTLING_FRAMES more for it to look so.
 *
 * @param steps The steps.
 * @param selector The node (ui_retained.find); empty for the whole display.
 * @param picture How it should look.
 * @param tolerance What's near enough.
 * @param location Where the step is; the caller's own.
 * @return Ok if it does; Failed, recorded, if it doesn't, with how it looks written (see package_info).
 */
expect :: fn(
    steps : ptr[ui_retained_automation.Steps],
    selector : string,
    picture : Picture,
    tolerance : Tolerance = Tolerance.{},
    location := #caller_location
) -> testing.Outcome {
    t :: &steps.ctx.t
    if selector.count > 0 {
        ui_retained_automation.wait(steps, selector, .Shown, location)?
    }
    actual := take_node(steps, selector)
    defer png.free_image(&actual)
    reference := png.Image.{}
    defer png.free_image(&reference)
    if picture.png.count == 0 {
        testing.note(t, "% has no reference yet", picture.name)
    }
    else {
        match png.decode(picture.png) {
            case Ok(image) => reference = image
            case Error(error) => testing.note(t, "%'s reference can't be read: %", picture.name, error)
        }
    }
    found := Comparison.{}
    for each in 0..<SETTLING_FRAMES {
        found = compare(&actual, &reference, tolerance.amount)
        if found.same_size && actual.width > 0 && found.different <= tolerance.pixels {
            return .Ok
        }
        png.free_image(&actual)
        actual = take_node(steps, selector)
    }
    found = compare(&actual, &reference, tolerance.amount)
    accepted :: folder_for("UI_PICTURES_ACCEPT")
    defer ui_retained.free_text(accepted)
    if accepted.count > 0 && save(&actual, accepted, picture.name, ".png") {
        testing.note(t, "% is accepted as it is, in %", picture.name, accepted)
        return .Ok
    }
    folder :: folder_for("UI_PICTURES")
    defer ui_retained.free_text(folder)
    wrote := save(&actual, folder, picture.name, ".png")
    if found.same_size {
        most := difference(&actual, &reference, tolerance.amount)
        wrote = save(&most, folder, picture.name, ".difference.png") && wrote
        png.free_image(&most)
        testing.note(t, "% of its pixels differ, by up to % of 255", found.different, found.worst)
    }
    else if reference.width > 0 {
        testing.note(t, "it's % by %, not % by %", actual.width, actual.height, reference.width, reference.height)
    }
    where :: if folder.count > 0 { folder } else { "the folder the test ran in" }
    if wrote {
        testing.note(t, "how it looks is %.png, in %", picture.name, where)
    }
    else {
        testing.note(t, "how it looks can't be written in %", where)
    }
    testing.fail(t, "it doesn't look as it should", location)
    return .Error(.Failed)
}
