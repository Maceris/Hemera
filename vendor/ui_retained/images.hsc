package ui_retained

import maps from "std:maps"
import strings from "std:strings"
import imgui from "vendor:imgui"

/*
 * Images: textures of the program's that nodes and themes name. An Image node's text is an image's name, a Button's
 * icon is one, and a style's image is drawn over its background.
 */

/** A texture, or a part of one, as nodes and themes show it. */
Image :: struct {
    /**
     * The texture: tex_id is one the program's renderer backend knows, or tex_data one made with
     * imgui.texture_data_create and imgui.register_user_texture, which a backend that has
     * ImGuiBackendFlags_RendererHasTextures uploads by itself. It must be there for as long as the image is shown.
     */
    texture : imgui.ImTextureRef,
    /** Its size where nothing says otherwise, in pixels at a UI's scale of 1; most often its own pixels. */
    size : imgui.ImVec2,
    /** Its top left in the texture, from 0 to 1 across and down. */
    uv_min : imgui.ImVec2 = f32.[0, 0],
    /** Its bottom right in the texture. */
    uv_max : imgui.ImVec2 = f32.[1, 1],
    /**
     * How much of its left, top, right and bottom is edge, in size's pixels, for an image that's stretched, as a
     * panel's frame is: corners keep their size, and edges are stretched along themselves alone. All 0 to stretch it as
     * one.
     */
    edges : f32[4],
}

/** How an Image node's image is put in its rectangle. */
ImageFit :: enum #backed_by(u8) {
    /** All of it, as large as fits in its own shape, in the middle. */
    Contain,
    /** All of the rectangle covered, in the image's own shape, what's over cut off evenly. */
    Cover,
    /** Stretched to the rectangle, its edges as Image.edges says. */
    Stretch,
}

/** An image as large as this is shown, in the colour of a missing token, for a name the UI has none of. */
MISSING_SIZE : f32 : 16

/**
 * Give a UI an image by a name, new or in place of what had the name, from the next frame on.
 *
 * @param ui The UI.
 * @param name The name, copied. Not empty: that's no image's.
 * @param image The image.
 */
set_image :: fn(ui : ptr[mut Ui], name : string, image #escaping : Image) {
    match maps.map_get_pointer(&ui.images, name) {
        case Some(there) => there^ = image
        case None => maps.map_put(&ui.images, copy_text(name), image)
    }
    ui.dirty = true
}

/** Forget an image by its name; what shows it shows a missing one. False if there was none. */
remove_image :: fn(ui : ptr[mut Ui], name : string) -> bool {
    for key, i in ui.images.keys {
        if i < ui.images.used.count && ui.images.used[i] && strings.equal(key, name) {
            _ = maps.map_remove(&ui.images, name)
            free_text(key)
            ui.dirty = true
            return true
        }
    }
    return false
}

/** A UI's image of a name; null if it has none. */
image_named :: fn(ui : ptr[Ui], name : string) -> Image? {
    return maps.map_get(&ui.images, name)
}

/** Free a UI's images' names, and forget them; the textures are the program's. */
free_images :: fn(ui : ptr[mut Ui]) {
    for key, i in ui.images.keys {
        if i < ui.images.used.count && ui.images.used[i] {
            free_text(key)
        }
    }
    maps.map_free(&ui.images)
}

/**
 * How large an image of a name is, in the display's pixels: of none for an empty one, MISSING_SIZE for a missing one.
 */
image_size :: fn(ui : ptr[Ui], name : string) -> imgui.ImVec2 {
    if name.count == 0 {
        return f32.[0, 0]
    }
    size :: match image_named(ui, name) {
        case Some(image) => image.size
        case None => f32.[MISSING_SIZE, MISSING_SIZE]
    }
    return f32.[scaled(ui, max(size.x, 0)), scaled(ui, max(size.y, 0))]
}

/**
 * Have a Button show an image before its text, in the image's own size unless the button's too small for it. Any other
 * node keeps it but doesn't show it.
 *
 * @param ui The UI.
 * @param handle The node.
 * @param name The image's name, copied; empty for none.
 * @return False if the node's gone.
 */
set_icon :: fn(ui : ptr[mut Ui], handle : Handle, name : string) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    made :: node_at(ui, index)
    if !strings.equal(made.icon, name) {
        copied :: copy_text(name)
        free_text(made.icon)
        made.icon = copied
        ui.dirty = true
    }
    return true
}

/** The largest size of an image's shape that's in a room, but no larger than it is. */
fit_within :: fn(size : imgui.ImVec2, room : imgui.ImVec2) -> imgui.ImVec2 {
    if size.x <= 0 || size.y <= 0 {
        return f32.[0, 0]
    }
    return size * max(min(min(room.x / size.x, room.y / size.y), 1), 0)
}

/**
 * Draw an image of a name in a rectangle of the current window; nothing for an empty name, and MISSING_COLOUR for a
 * missing one.
 *
 * @param low The rectangle's top left, in the display's pixels.
 * @param high Its bottom right.
 * @param fit How it's put there.
 * @param tint What its colours are times, as imgui.im_col32 makes it: white for as they are.
 * @param corner Its corners' radius, in the display's pixels; not for one with edges.
 */
draw_image :: fn(
    ui : ptr[Ui],
    g : ptr[mut imgui.ImGuiContext],
    name : string,
    low : imgui.ImVec2,
    high : imgui.ImVec2,
    fit : ImageFit,
    tint : u32,
    corner : f32
) {
    size :: high - low
    if name.count == 0 || size.x <= 0 || size.y <= 0 {
        return void
    }
    list :: imgui.get_window_draw_list(g)
    image :: image_named(ui, name) or_else compute[Image] {
            imgui.draw_list_add_rect_filled(list, low, high, MISSING_COLOUR, corner)
            return void
        }
    from := low
    to := high
    uv_min := image.uv_min
    uv_max := image.uv_max
    if fit != .Stretch && image.size.x > 0 && image.size.y > 0 {
        across :: size.x / image.size.x
        down :: size.y / image.size.y
        by :: if fit == .Contain { min(across, down) } else { max(across, down) }
        // Its size at its own shape, against the rectangle's
        whole :: image.size * by
        if fit == .Contain {
            from = low + (size - whole) * 0.5
            to = from + whole
        }
        else {
            cut :: (whole - size) / whole * 0.5 * (uv_max - uv_min)
            uv_min = uv_min + cut
            uv_max = uv_max - cut
        }
    }
    edges :: image.edges
    if fit == .Stretch && (edges[0] > 0 || edges[1] > 0 || edges[2] > 0 || edges[3] > 0) {
        draw_edged(ui, list, image, low, high, tint)
        return void
    }
    imgui.draw_list_add_image_rounded(list, image.texture, from, to, uv_min, uv_max, tint, corner)
}

/** Draw an image's nine parts, its corners at their size, or smaller if there's no room for them. */
draw_edged :: fn(
    ui : ptr[Ui],
    list : ptr[mut imgui.ImDrawList],
    image #escaping : Image,
    low : imgui.ImVec2,
    high : imgui.ImVec2,
    tint : u32
) {
    size :: high - low
    edges :: image.edges
    // Shrunk alike, so a corner's still its own shape
    by := ui.scale
    if edges[0] + edges[2] > 0 {
        by = min(by, size.x / (edges[0] + edges[2]))
    }
    if edges[1] + edges[3] > 0 {
        by = min(by, size.y / (edges[1] + edges[3]))
    }
    xs :: f32.[low.x, low.x + edges[0] * by, high.x - edges[2] * by, high.x]
    ys :: f32.[low.y, low.y + edges[1] * by, high.y - edges[3] * by, high.y]
    part :: (image.uv_max - image.uv_min) / f32.[max(image.size.x, 1), max(image.size.y, 1)]
    us :: f32.[image.uv_min.x, image.uv_min.x + edges[0] * part.x, image.uv_max.x - edges[2] * part.x, image.uv_max.x]
    vs :: f32.[image.uv_min.y, image.uv_min.y + edges[1] * part.y, image.uv_max.y - edges[3] * part.y, image.uv_max.y]
    for y in cast[usize](0)..<3 {
        for x in cast[usize](0)..<3 {
            if xs[x + 1] > xs[x] && ys[y + 1] > ys[y] {
                imgui.draw_list_add_image(
                    list,
                    image.texture,
                    f32.[xs[x], ys[y]],
                    f32.[xs[x + 1], ys[y + 1]],
                    f32.[us[x], vs[y]],
                    f32.[us[x + 1], vs[y + 1]],
                    tint
                )
            }
        }
    }
}
