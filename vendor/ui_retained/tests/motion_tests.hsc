package ui_retained_tests

import testing from "std:testing"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import ui_retained as ui from "vendor:ui_retained"

/** A UI drawn into pixels, a frame at a time, each as long as a test says. */
Stage :: struct {
    g        : ptr[mut imgui.ImGuiContext]?,
    ui       : ui.Ui,
    actions  : ui.Actions,
    renderer : imgui_impl_cpu.Renderer,
    target   : imgui_impl_cpu.Target,
}

WHITE : u32 : 0xffffffff
BLUE : u32 : 0xffff0000

/** A Stage of 200 by 100, whose theme is only a red Box of the class "chip"; end it with strike. */
set_stage :: fn() -> ptr[mut Stage] {
    stage :: new(Stage)
    g :: imgui.create_context()
    stage.g = g
    imgui_impl_cpu.init(&stage.renderer, &g.io)
    g.io.ini_filename = ""
    g.io.display_size = f32.[200, 100]
    stage.ui = ui.make(&stage.actions)
    ui.free_theme(&stage.ui.theme)
    stage.ui.theme = ui.Theme.{}
    ui.add_rule(&stage.ui.theme, ui.Rule.{class = "chip", style = ui.Style.{background = ui.rgba(255, 0, 0)}})
    return stage
}

strike :: fn(stage : ptr[mut Stage]) {
    ui.free_ui(&stage.ui)
    ui.free_actions(&stage.actions)
    imgui_impl_cpu.free_target(&stage.target)
    match stage.g {
        case Some(g) => {
            imgui_impl_cpu.shutdown(&stage.renderer, &g.io, &g.platform_io)
            imgui.destroy_context(g)
        }
        case None => {}
    }
    free(stage)
}

/** Draw a frame this many seconds after the last, over white. */
play :: fn(stage : ptr[mut Stage], seconds : f32) {
    g :: stage.g or_return void
    g.io.delta_time = seconds
    imgui.new_frame(g)
    ui.frame(&stage.ui, g)
    imgui.render(g)
    imgui_impl_cpu.target_clear(&stage.target, 200, 100, WHITE)
    data :: imgui.get_draw_data(g) or_return void
    imgui_impl_cpu.update_textures(&stage.renderer, data)
    imgui_impl_cpu.render_draw_data(&stage.target, &stage.renderer, data)
}

at :: fn(stage : ptr[Stage], x : usize, y : usize) -> u32 {
    return pixel(&stage.target, x, y)
}

/** A chip's Spec, of a size. */
chip :: fn(size : f32) -> ui.Spec {
    return ui.Spec.{class = "chip", width = layout.fixed(size), height = layout.fixed(size)}
}

/** A channel of a colour: 0 for red. */
channel :: fn(colour : u32, i : u32) -> i32 {
    return cast[i32]((colour >> (i * 8)) & 255)
}

looks_change_over_time #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    stage :: set_stage()
    defer strike(stage)
    u :: &stage.ui
    ui.add_rule(
        &u.theme,
        ui.Rule.{class = "blue", style = ui.Style.{background = ui.rgba(0, 0, 255), time = 1, ease = .Linear}}
    )
    main :: ui.add_surface(u, "main") or_return .Error(.Failed)
    box :: ui.add(u, main, "box", chip(40)) or_return .Error(.Failed)
    play(stage, 0.1)
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 20, 20), RED, "it's as it is at first")
    testing.expect(t, !u.moving, "with nothing changing")
    layouts :: u.layouts
    _ = ui.set_class(u, box, "blue")
    play(stage, 0.25)
    testing.expect(t, u.moving, "it's changing")
    play(stage, 0.25)
    half :: at(stage, 20, 20)
    testing.expect(t, channel(half, 0) > 100 && channel(half, 0) < 155, "halfway, some of it's as it was")
    testing.expect(t, channel(half, 2) > 100 && channel(half, 2) < 155, "and some as it's to be")
    // Back again, from where it's got to: chip's change is at once
    play(stage, 0.6)
    testing.expect_eq(t, at(stage, 20, 20), BLUE, "it gets there")
    testing.expect(t, !u.moving, "and is done")
    _ = ui.set_class(u, box, "chip")
    play(stage, 0.01)
    testing.expect_eq(t, at(stage, 20, 20), RED, "a look with no time is at once")
    testing.expect_eq(t, u.layouts, layouts + 2, "laid out for each class, not each frame")
    u.still = true
    _ = ui.set_class(u, box, "blue")
    play(stage, 0.01)
    testing.expect_eq(t, at(stage, 20, 20), BLUE, "still, everything is")
    return .Ok
}

appears_and_leaves #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    stage :: set_stage()
    defer strike(stage)
    u :: &stage.ui
    ui.add_rule(&u.theme, ui.Rule.{class = "chip", style = ui.Style.{time = 1, ease = .Linear}})
    gone :: ui.Style.{opacity = 0}
    ui.add_rule(&u.theme, ui.Rule.{class = "chip", states = ui.States_Appearing, style = gone})
    ui.add_rule(&u.theme, ui.Rule.{class = "chip", states = ui.States_Leaving, style = gone})
    main :: ui.add_surface(u, "main") or_return .Error(.Failed)
    _ = ui.add(u, main, "other", ui.Spec.{width = layout.fixed(40), height = layout.fixed(40)})
        or_return .Error(.Failed)
    play(stage, 0.1)
    play(stage, 0.1)
    box :: ui.add(u, main, "box", chip(40)) or_return .Error(.Failed)
    play(stage, 0.5)
    half :: at(stage, 20, 60)
    testing.expect(t, channel(half, 1) > 100 && channel(half, 1) < 155, "added, it fades in")
    play(stage, 0.6)
    testing.expect_eq(t, at(stage, 20, 60), RED, "until it's all there")
    _ = ui.set_hidden(u, box, true)
    play(stage, 0.5)
    fading :: at(stage, 20, 60)
    testing.expect(t, channel(fading, 1) > 100 && channel(fading, 1) < 155, "hidden, it fades out")
    testing.expect(t, ui.holds(u, "main/box", .Shown), "shown meanwhile")
    testing.expect(t, !ui.holds(u, "main/box", .Enabled), "but not to be used")
    _ = ui.set_hidden(u, box, false)
    play(stage, 1.1)
    testing.expect_eq(t, at(stage, 20, 60), RED, "shown again, it's back")
    _ = ui.set_hidden(u, box, true)
    play(stage, 1.1)
    play(stage, 0.1)
    testing.expect(t, ui.holds(u, "main/box", .Hidden), "once it's left it's gone")
    // What's hidden with what it's in has nobody to see it
    _ = ui.set_hidden(u, box, false)
    play(stage, 0.1)
    _ = ui.set_hidden(u, box, true)
    _ = ui.set_hidden(u, main, true)
    play(stage, 0.1)
    _ = ui.set_hidden(u, main, false)
    play(stage, 0.1)
    testing.expect(t, ui.holds(u, "main/box", .Hidden), "nor does it leave later")
    return .Ok
}

poses_move_what_is_drawn #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    stage :: set_stage()
    defer strike(stage)
    u :: &stage.ui
    main :: ui.add_surface(u, "main") or_return .Error(.Failed)
    outer :: ui.add(u, main, "outer", ui.Spec.{padding_x = 20, padding_y = 20}) or_return .Error(.Failed)
    box :: ui.add(u, outer, "box", chip(20)) or_return .Error(.Failed)
    play(stage, 0.1)
    play(stage, 0.1)
    // The chip's 20 to 40 both ways, in a surface of 60 by 60
    testing.expect_eq(t, at(stage, 30, 30), RED, "where it's laid out")
    layouts :: u.layouts
    _ = ui.set_pose(u, box, ui.Pose.{move_x = 50})
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 30, 30), WHITE, "moved from there")
    testing.expect_eq(t, at(stage, 80, 30), RED, "past its surface's edge")
    node :: ui.get(u, box) or_return .Error(.Failed)
    testing.expect_eq(t, node.rect.min.x, 20, "it's still where it was, to be clicked")
    _ = ui.set_pose(u, box, ui.Pose.{zoom = 2})
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 12, 12), RED, "twice as large")
    testing.expect_eq(t, at(stage, 48, 48), RED, "about its middle")
    _ = ui.set_pose(u, box, ui.Pose.{turn = 45})
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 21, 21), WHITE, "turned, its corners are elsewhere")
    testing.expect_eq(t, at(stage, 30, 18), RED, "one of them on top")
    _ = ui.set_pose(u, box, ui.Pose.{})
    _ = ui.set_pose(u, outer, ui.Pose.{move_y = 30, opacity = 0})
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 30, 60), WHITE, "what's in a node goes with it")
    _ = ui.set_pose(u, outer, ui.Pose.{move_y = 30})
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 30, 60), RED, "down")
    ui.set_scale(u, 2)
    _ = ui.set_pose(u, outer, ui.Pose.{move_x = 30})
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 120, 60), RED, "a move is times the UI's scale")
    testing.expect_eq(t, u.layouts, layouts + 1, "only the scale's laid out")
    return .Ok
}

poses_move_what_scrolls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    stage :: set_stage()
    defer strike(stage)
    u :: &stage.ui
    main :: ui.add_surface(u, "main") or_return .Error(.Failed)
    outer :: ui.add(u, main, "outer") or_return .Error(.Failed)
    scroll :: ui.add(u, outer, "scroll", ui.Spec.{kind = .Scroll, width = layout.fixed(60), height = layout.fixed(40)})
        or_return .Error(.Failed)
    first :: ui.add(u, scroll, "first", chip(20)) or_return .Error(.Failed)
    _ = ui.add(u, scroll, "gap", ui.Spec.{width = layout.fixed(20), height = layout.fixed(10)})
        or_return .Error(.Failed)
    _ = ui.add(u, scroll, "second", chip(20)) or_return .Error(.Failed)
    play(stage, 0.1)
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 10, 35), RED, "the second's cut off by the scroll area")
    testing.expect_eq(t, at(stage, 10, 45), WHITE, "at its edge")
    _ = ui.set_pose(u, outer, ui.Pose.{move_x = 100})
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 10, 10), WHITE, "all of it's moved")
    testing.expect_eq(t, at(stage, 110, 10), RED, "with what it's in")
    testing.expect_eq(t, at(stage, 110, 45), WHITE, "still cut off at its edge")
    _ = ui.set_pose(u, outer, ui.Pose.{})
    _ = ui.set_pose(u, first, ui.Pose.{move_y = -10})
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 10, 5), RED, "one in it is moved")
    testing.expect_eq(t, at(stage, 10, 15), WHITE, "by itself")
    return .Ok
}

animates_once #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    stage :: set_stage()
    defer strike(stage)
    u :: &stage.ui
    main :: ui.add_surface(u, "main") or_return .Error(.Failed)
    box :: ui.add(u, main, "box", chip(20)) or_return .Error(.Failed)
    play(stage, 0.1)
    play(stage, 0.1)
    testing.expect(t, ui.animate(u, box, ui.Pose.{move_x = 100}, 1, .Linear), "begun")
    play(stage, 0.5)
    testing.expect_eq(t, at(stage, 60, 10), RED, "halfway back")
    testing.expect(t, u.moving && !ui.holds(u, "main/box", .Still), "on its way")
    play(stage, 0.6)
    testing.expect_eq(t, at(stage, 10, 10), RED, "it ends where it's laid out")
    testing.expect(t, ui.holds(u, "main/box", .Still), "still again")
    testing.expect_ok(t, ui.register_surface_actions(&stage.actions), "the package's actions")
    index :: ui.find_action(&stage.actions, "node.animate")
    call := ui.Call.{ui = u}
    params := ui.AnimateParams.{node = "main/box", move_x = 50, time = 1, ease = .Linear}
    testing.expect(t, ui.run_action(&stage.actions, index, &call, &params), "by an action")
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 55, 10), RED, "the same")
    params.node = "main/none"
    testing.expect(t, !ui.run_action(&stage.actions, index, &call, &params), "of a node there is")
    u.still = true
    _ = ui.animate(u, box, ui.Pose.{move_x = 100}, 1)
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 10, 10), RED, "still, there's none")
    for ease in ui.Ease.[.Out, .Linear, .In, .InOut, .Back, .Bounce] {
        testing.expect(t, near(ui.eased(ease, 0), 0, 0.001) && near(ui.eased(ease, 1), 1, 0.001), "from 0 to 1")
    }
    testing.expect(t, ui.eased(.Back, 0.6) > 1, "past the end and back")
    return .Ok
}

modals_leave #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    stage :: set_stage()
    defer strike(stage)
    u :: &stage.ui
    ui.add_rule(&u.theme, ui.Rule.{class = "backdrop", style = ui.Style.{background = ui.rgba(0, 0, 0)}})
    ui.add_rule(&u.theme, ui.Rule.{class = "chip", style = ui.Style.{time = 1, ease = .Linear}})
    ui.add_rule(&u.theme, ui.Rule.{class = "chip", states = ui.States_Leaving, style = ui.Style.{opacity = 0}})
    _ = ui.add_surface(u, "main", ui.Placement.{}, chip(20)) or_return .Error(.Failed)
    ask :: ui.add_surface(u, "ask", ui.Placement.{x = .Center, y = .Center, modal = true}, chip(20))
        or_return .Error(.Failed)
    play(stage, 0.1)
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 150, 50), 0xff000000, "a modal's backdrop")
    _ = ui.set_hidden(u, ask, true)
    play(stage, 0.5)
    testing.expect_eq(t, u.modals, 0, "once it's leaving it has nothing's input")
    behind :: at(stage, 150, 50)
    testing.expect(t, channel(behind, 0) > 100 && channel(behind, 0) < 155, "its backdrop fades with it")
    play(stage, 0.6)
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 150, 50), WHITE, "and is gone with it")
    testing.expect(t, ui.holds(u, "ask", .Hidden), "hidden")
    return .Ok
}
