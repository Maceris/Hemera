package imgui_test_suite

import testing from "std:testing"
import imgui_demo from "vendor:imgui/demo"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import imgui from ".."

/*
 * The suite's application: the windows upstream's suite app has open around its tests, and run_test, which runs a test
 * over them when its flags say to.
 */

/**
 * The port's own: show upstream's suite app's own windows every frame, before the GUI function, as its app does
 * around every test (TestSuite_ShowUI, show_app_ui): the demo window, "Hello, world!" and "Another Window". Upstream
 * runs all its tests in one context with them there; here each test has a context of its own, and only the tests that
 * use them, the ones that drive the demo, have them, so the others' windows stay where they expect them.
 */
ImGuiTestFlags_ShowAppUi : ImGuiTestFlags : 1 << 16

/**
 * Whether the demo window (imgui_demo.cpp) is ported, ShowDemoWindow and the sections the suite's tests that drive it
 * go through: a test with no GUI function of its own runs over it upstream (ImGuiTestFlags_ShowAppUi here). A test
 * reaching a part of the demo that isn't ported yet (its tables, the style editor, the example apps) says so in its
 * needs.
 */
DEMO_PORTED :: imgui_demo.DEMO_SHOW_DEMO_WINDOW_PORTED

/** What upstream's suite app keeps for its own windows (TestSuite_ShowUI's statics, and its ClearColor). */
TestSuiteApp :: struct {
    show_demo_window    : bool   = true,
    show_another_window : bool,
    f                   : f32,
    counter             : i32,
    clear_color         : f32[3] = f32.[0.45, 0.55, 0.60],
    /** The demo window's statics. */
    demo : imgui_demo.DemoState,
}

/**
 * TestSuite_ShowUI(), the suite app's own windows (imgui_test_suite.cpp, MIT), as ImGuiTestFlags_ShowAppUi shows them
 * each frame; the test engine's own windows, which it shows first, aren't the port's.
 */
show_app_ui :: fn(g : ptr[mut imgui.ImGuiContext], app : ptr[mut TestSuiteApp]) {
    // 1. Show the big demo window
    if app.show_demo_window {
        imgui_demo.show_demo_window(g, &app.demo, &app.show_demo_window)
    }

    // 2. Show a simple window that we create ourselves. We use a Begin/End pair to created a named window.
    {
        _ = imgui.begin(g, "Hello, world!")
        imgui.text(g, "This is some useful text.")
        _ = imgui.checkbox(g, "Demo Window", &app.show_demo_window)
        _ = imgui.checkbox(g, "Another Window", &app.show_another_window)
        _ = imgui.slider_float(g, "float", &app.f, 0.0, 1.0)
        _ = imgui.color_edit3(g, "clear color", &app.clear_color)
        if imgui.button(g, "Button") {
            app.counter += 1
        }
        imgui.same_line(g)
        imgui.text(g, "counter = %", app.counter)
        framerate :: g.io.framerate
        imgui.text(g, "Application average %{.3} ms/frame (%{.1} FPS)", 1000.0 / framerate, framerate)
        imgui.end(g)
    }

    // 3. Show another simple window.
    if app.show_another_window {
        _ = imgui.begin(g, "Another Window", &app.show_another_window)
        imgui.text(g, "Hello from another window!")
        if imgui.button(g, "Close Me") {
            app.show_another_window = false
        }
        imgui.end(g)
    }
}

/** show_app_ui, as a test's ImGuiTestApp calls it. */
app_show :: fn(g : ptr[mut imgui.ImGuiContext], state : rawptr) {
    show_app_ui(g, cast[ptr[mut TestSuiteApp]](state))
}

/** Free a TestSuiteApp from the heap, and the demo's state in it. */
app_free :: fn(state : rawptr) {
    app :: cast[ptr[mut TestSuiteApp]](state)
    imgui_demo.free_demo_state(&app.demo)
    free(app)
}

/** A test, with the suite's application under it if its flags have ImGuiTestFlags_ShowAppUi. */
with_app :: fn(test #escaping : ImGuiTest) -> ImGuiTest {
    made := test
    if (test.flags & ImGuiTestFlags_ShowAppUi) != 0 {
        // new gives the defaults
        made.app = ImGuiTestApp.{state = new(TestSuiteApp), show = app_show, free_state = app_free}
    }
    return made
}

/** The driver's run_test, over the suite's application for a test with ImGuiTestFlags_ShowAppUi. */
run_test :: fn(t : ptr[mut testing.T], test #escaping : ImGuiTest) -> testing.Outcome {
    return driver.run_test(t, with_app(test))
}

/** The driver's run_test_with_vars, over the suite's application for a test with ImGuiTestFlags_ShowAppUi. */
run_test_with_vars :: fn[V](
    t : ptr[mut testing.T],
    test #escaping : ImGuiTest,
    vars #escaping : V,
    free_vars : (fn(vars : ptr[mut V]))? = null
) -> testing.Outcome {
    return driver.run_test_with_vars(t, with_app(test), vars, free_vars)
}
