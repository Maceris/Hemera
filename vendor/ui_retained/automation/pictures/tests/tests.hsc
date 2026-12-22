package ui_retained_pictures_tests

import runtime from "base:runtime"
import png from "std:encoding/png"
import os from "std:os"
import testing from "std:testing"
import tiers from "std:tiers"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_pictures as pictures from "vendor:ui_retained/automation/pictures"
import ui_retained_markup as markup from "vendor:ui_retained/markup"

/** The package's tier: Os, as what it tests is. */
PACKAGE_TIER :: tiers.Tier.Os

App :: struct {
    ui : ui.Ui,
    markup : ptr[mut markup.Markup]?,
}

free_app :: fn(app : ptr[mut App]) {
    match app.markup {
        case Some(made) => markup.free_markup(made)
        case None => {}
    }
    ui.free_ui(&app.ui)
}

gui :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: driver.get_vars[App](ctx)
    match app.markup {
        case Some(made) => markup.refresh(made)
        case None => {}
    }
    ui.frame(&app.ui, ctx.ui_context)
    return .Ok
}

/** One of each control, in each state that stays. */
WIDGETS ::
    \\surface widgets width=320 {
    \\    label Widgets class=heading
    \\    label "Text that's too long for its width goes on to another line, and another, for as long as there is any."
    \\    row {
    \\        button One id=one
    \\        button Two class=primary
    \\        button Off enabled=#false
    \\    }
    \\    row {
    \\        checkbox Yes checked=#true
    \\        checkbox No
    \\        checkbox Neither enabled=#false
    \\    }
    \\    text-input "Some text" id=text width=grow
    \\    scroll height=60 width=grow {
    \\        label First
    \\        label Second
    \\        label Third
    \\        label Fourth
    \\        label Fifth
    \\    }
    \\}

WIDGETS_PICTURE :: pictures.Picture.{name = "widgets", png = #file_data("references/widgets.png")}

/** Run steps over WIDGETS. */
drive :: fn(t : ptr[mut testing.T], test : driver.ImGuiTestFunc) -> testing.Outcome {
    return driver.run_test_with_vars(
        t,
        driver.ImGuiTest.{category = "ui_retained", name = "pictures", gui_func = gui, test_func = test},
        App.{},
        free_app
    )
}

/** The steps, once WIDGETS is loaded, the mouse out of its way. */
begin :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: driver.get_vars[App](ctx)
    kept :: cast[ptr[mut App]](ctx.vars)
    app.ui = ui.make()
    made :: markup.make(&kept.ui, kept, "widgets.kdl")
    app.markup = made
    testing.expect(&ctx.t, markup.load(made, WIDGETS), "the markup loads")
    markup.log_issues(made)
    driver.mouse_teleport_to_pos(ctx, f32.[900, 700])
    return app
}

widgets_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    pictures.expect(&steps, "widgets", WIDGETS_PICTURE)?
    // The same the next time, with textures made anew
    return pictures.expect(&steps, "widgets", WIDGETS_PICTURE)
}

widgets_look_as_they_should #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, widgets_steps)
}

/** Whether a picture's expected to fail does, the test itself going on. */
fails :: fn(
    steps : ptr[auto.Steps],
    selector : string,
    picture : pictures.Picture,
    tolerance : pictures.Tolerance
) -> bool {
    kept :: steps.ctx.t
    outcome :: pictures.expect(steps, selector, picture, tolerance)
    steps.ctx.t = kept
    return outcome is_error
}

/** Whether a file's a picture, which it's then deleted as. */
was_written :: fn(path : string) -> bool {
    match os.read_entire_file(path) {
        case Ok(bytes) => {
            _ = os.delete_file(path)
            match png.decode(string_bytes(bytes)) {
                case Ok(made) => {
                    image := made
                    png.free_image(&image)
                    return true
                }
                case Error => return false
            }
        }
        case Error => return false
    }
}

differs_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    auto.wait(&steps, "widgets", .Shown)?
    _ = ui.set_text(&app.ui, ui.find(&app.ui, "widgets//one").node, "One")
    // It writes what differs, also in a run that accepts others
    _ = os.unset_environment("UI_PICTURES_ACCEPT")
    _ = os.unset_environment("UI_PICTURES")
    // One control changed: a different name, so its files aren't another test's
    changed :: pictures.Picture.{name = "changed", png = WIDGETS_PICTURE.png}
    _ = ui.set_checked(&app.ui, ui.find(&app.ui, "widgets//text=No").node, true)
    driver.yield(ctx)
    testing.expect(t, fails(&steps, "widgets", changed, pictures.Tolerance.{}), "a check more is seen")
    testing.expect(t, was_written("changed.png"), "how it looks is written")
    testing.expect(t, was_written("changed.difference.png"), "and how it differs")
    testing.expect(t, !fails(&steps, "widgets", changed, pictures.Tolerance.{pixels = 400}), "a few may")
    testing.expect(t, fails(&steps, "widgets//one", changed, pictures.Tolerance.{}), "another size is seen")
    testing.expect(t, was_written("changed.png"), "it's written")
    testing.expect(t, !was_written("changed.difference.png"), "with nothing to compare")
    testing.expect(t, fails(&steps, "", pictures.Picture.{name = "none"}, pictures.Tolerance.{}), "with no reference")
    testing.expect(t, was_written("none.png"), "it's what to start from")
    whole := pictures.take_node(&steps, "")
    testing.expect_eq(t, cast[f32](whole.width), ctx.ui_context.io.display_size.x, "all of the display")
    png.free_image(&whole)
    hidden := pictures.take_node(&steps, "nothing")
    testing.expect_eq(t, hidden.width, 0, "nothing's no picture")
    return .Ok
}

what_differs_is_seen #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, differs_steps)
}

/** A picture two pixels across and one down. */
pair :: fn(bytes : u8[]) -> png.Image {
    image := png.Image.{width = 2, height = 1}
    for byte in bytes {
        runtime.array_add(&image.pixels, byte)
    }
    return image
}

comparing_counts_pixels #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    a := pair(u8.[10, 20, 30, 255, 0, 0, 0, 255])
    b := pair(u8.[13, 20, 30, 255, 0, 250, 0, 255])
    found :: pictures.compare(&a, &b, 3)
    testing.expect(t, found.same_size, "they're one size")
    testing.expect_eq(t, found.different, 1, "3 off is near enough")
    testing.expect_eq(t, found.worst, 250, "the most")
    testing.expect_eq(t, pictures.compare(&a, &b, 2).different, 2, "but not with less allowed")
    testing.expect_eq(t, pictures.compare(&b, &a, 250).different, 0, "nor either way round")
    most := pictures.difference(&a, &b, 3)
    expected := pair(u8.[193, 196, 198, 255, 255, 0, 0, 255])
    testing.expect_eq(t, pictures.compare(&most, &expected, 0).different, 0, "red where they differ")
    right := pictures.crop(&a, imgui.ImRect.{min = f32.[0.5, -3], max = f32.[1, 0.2]})
    testing.expect_eq(t, right.width, 1, "a part is whole pixels")
    testing.expect_eq(t, right.pixels.count, 4, "of what's there")
    png.free_image(&a)
    png.free_image(&b)
    png.free_image(&most)
    png.free_image(&expected)
    png.free_image(&right)
    return .Ok
}
