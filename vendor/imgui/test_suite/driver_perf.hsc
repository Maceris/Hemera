package imgui_test_suite

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import time from "std:time"

/*
 * The driver's performance captures: the ImGuiTestContext methods imgui_tests_perf.hsc calls that the rest of the
 * driver doesn't have, PerfStressAmount, PerfCalcRef and PerfCapture. They're the port's own, written from the suite's
 * calls alone. A capture times frames and logs what it measured; it compares it with nothing, since there are no
 * reference captures to compare against, so a perf test fails only if its checks or its GUI do.
 *
 * The perf tests run with every run of the suite, so by default they're cheap: a stress amount of 1, and
 * PERF_CAPTURE_FRAMES frames to a capture. A developer measuring raises them with two environment variables, read when
 * a test asks for them:
 *
 * - IMGUI_PERF_STRESS_AMOUNT: the stress amount, the factor on how much each test draws (an integer, 1 or more).
 * - IMGUI_PERF_FRAMES: how many frames a capture, or a reference, times (an integer, 1 or more).
 *
 * With either one set, the captures are logged at INFO, so the run shows them; without, at DEBUG, so a passing run
 * stays quiet. For example, in a Git Bash in vendor/imgui:
 *
 *     IMGUI_PERF_STRESS_AMOUNT=5 IMGUI_PERF_FRAMES=200 hemera --test test_suite --test-filter=perf_
 *
 * A value that isn't a whole number from 1 to PERF_SETTING_MAX is ignored, and the default used.
 */

// [SECTION] Settings

/** The stress amount without IMGUI_PERF_STRESS_AMOUNT: each test's smallest load, upstream's default. */
PERF_STRESS_AMOUNT : i32 : 1

/** How many frames a capture times without IMGUI_PERF_FRAMES: enough to run each test's GUI a few times. */
PERF_CAPTURE_FRAMES : i32 : 3

/** The largest value either variable is taken at, so a typo can't make a run that never ends. */
PERF_SETTING_MAX : i32 : 10000

/** The variable giving the stress amount. */
PERF_STRESS_AMOUNT_VARIABLE :: "IMGUI_PERF_STRESS_AMOUNT"

/** The variable giving the frames to a capture. */
PERF_FRAMES_VARIABLE :: "IMGUI_PERF_FRAMES"

/**
 * An environment variable's value as a whole number of the perf settings.
 *
 * @param name The variable's name.
 * @return The value, from 1 to PERF_SETTING_MAX; null if the variable isn't set, or isn't a number in that range.
 */
perf_setting :: fn(name : string) -> i32? {
    match os.get_environment(name) {
        case Ok(value) => {
            defer strings.free_string(value)
            match strings.parse_signed(value) {
                case Some(number) => {
                    if number >= 1 && number <= cast[i64](PERF_SETTING_MAX) {
                        return cast[i32](number)
                    }
                    return null
                }
                case None => return null
            }
        }
        case Error(_) => return null
    }
}

/**
 * PerfStressAmount: the factor on how much a perf test draws.
 *
 * @param ctx The test's context (unused: the amount is the run's, as perf_stress_amount_setting gives it).
 * @return As perf_stress_amount_setting's.
 */
perf_stress_amount :: fn(ctx : ptr[ImGuiTestContext]) -> i32 {
    return perf_stress_amount_setting()
}

/**
 * The run's stress amount, for what sets a test up before it has a context (upstream's SetVarsDataType functions).
 *
 * @return IMGUI_PERF_STRESS_AMOUNT's value if it's set to a valid one, PERF_STRESS_AMOUNT otherwise; 1 or more.
 */
perf_stress_amount_setting :: fn() -> i32 {
    return perf_setting(PERF_STRESS_AMOUNT_VARIABLE) or_else PERF_STRESS_AMOUNT
}

/** How many frames a capture times: IMGUI_PERF_FRAMES's value if valid, PERF_CAPTURE_FRAMES otherwise; 1 or more. */
perf_capture_frames :: fn() -> i32 {
    return perf_setting(PERF_FRAMES_VARIABLE) or_else PERF_CAPTURE_FRAMES
}

/** Whether a developer is measuring, by setting either variable: the captures are logged at INFO then. */
perf_measuring :: fn() -> bool {
    return perf_setting(PERF_STRESS_AMOUNT_VARIABLE) != null || perf_setting(PERF_FRAMES_VARIABLE) != null
}

// [SECTION] Captures

/** What timing a run of frames measured, in milliseconds a frame. */
PerfTimes :: struct {
    /** How many frames were timed, 1 or more. */
    frames : i32,
    /** The mean over them. */
    mean_ms : f64,
    /** The fastest frame's. */
    min_ms : f64,
    /** The slowest frame's. */
    max_ms : f64,
}

/**
 * Time frames as yield runs them: each ends the open frame (render) and runs the next one's GUI, the test's and the
 * suite app's. The test function goes on after the last, as after yield.
 *
 * @param ctx The test's context.
 * @param frames How many frames, 1 or more.
 * @return Their times.
 */
perf_time_frames :: fn(ctx : ptr[mut ImGuiTestContext], frames : i32) -> PerfTimes {
    times := PerfTimes.{frames = frames, min_ms = 1.0e300}
    total_ms := 0.0
    for frame in 0..<frames {
        watch := time.start_stopwatch()
        yield(ctx)
        frame_ms :: cast[f64](time.stopwatch_nanoseconds(&watch)) / 1.0e6
        total_ms += frame_ms
        times.min_ms = min(times.min_ms, frame_ms)
        times.max_ms = max(times.max_ms, frame_ms)
    }
    times.mean_ms = total_ms / cast[f64](frames)
    return times
}

/**
 * Log what a run of frames measured, with the test's name, at INFO while a developer is measuring and at DEBUG
 * otherwise (the file's comment).
 *
 * @param ctx The test's context.
 * @param what What was timed: "capture" or "reference".
 * @param times What it measured.
 */
perf_log :: fn(ctx : ptr[ImGuiTestContext], what : string, times : PerfTimes) {
    format_string :: "perf: %: % over % frames, stress amount %: %{.3} ms a frame (min %{.3}, max %{.3})"
    stress_amount :: perf_stress_amount(ctx)
    if perf_measuring() {
        runtime.log_info(
            format_string,
            ctx.test.name,
            what,
            times.frames,
            stress_amount,
            times.mean_ms,
            times.min_ms,
            times.max_ms
        )
    }
    else {
        runtime.log_debug(
            format_string,
            ctx.test.name,
            what,
            times.frames,
            stress_amount,
            times.mean_ms,
            times.min_ms,
            times.max_ms
        )
    }
}

/**
 * PerfCalcRef(): time the frames as they are before the test changes what they draw, as the reference its capture is
 * read against. The reference is logged as the capture is, not kept: the capture's own line is compared with it by
 * whoever reads the log.
 *
 * @param ctx The test's context.
 */
perf_calc_ref :: fn(ctx : ptr[mut ImGuiTestContext]) {
    perf_log(ctx, "reference", perf_time_frames(ctx, perf_capture_frames()))
}

/**
 * PerfCapture(): time perf_capture_frames() frames of the test's GUI as it is now, and log the result.
 *
 * @param ctx The test's context.
 */
perf_capture :: fn(ctx : ptr[mut ImGuiTestContext]) {
    perf_log(ctx, "capture", perf_time_frames(ctx, perf_capture_frames()))
}
