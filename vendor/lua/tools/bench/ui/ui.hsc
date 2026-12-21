package lua_ui_bench

import compiler from "base:compiler"
import runtime from "base:runtime"
import io from "std:io"
import os from "std:os"
import strings from "std:strings"
import time from "std:time"
import lua_host from "vendor:lua/host"

/*
 * The retained-UI workload (vendor/lua/README.md, Benchmarks): 1000
 * scripts suspended in one Vm, each in a sandboxed env with two actions; each frame runs 50 of them, round robin, each
 * with a small budget. A run does a little arithmetic and calls both actions through the reflection converter (a table
 * in, a struct out, and a table in with no result), then yields, or stops when its budget is spent.
 *
 * Usage: lua_ui_bench [FRAMES]   (2000 by default)
 * Prints the measured frames' times (min, median, 99th percentile, max, mean, in microseconds), how many of their runs
 * yielded and how many ran out of budget, and a checksum of all the actions' work, warm-up frames included: the same
 * in every run with the same FRAMES, on every host. Exits 1 if anything fails.
 */

/** How many scripts are suspended. */
SCRIPTS :: 1000
/** How many scripts each frame runs. */
RUNS_PER_FRAME :: 50
/**
 * Each run's budget, in lua_host's steps (instructions, library steps and allocation): about half the runs spend it
 * before they yield, and go on from there in their next run.
 */
BUDGET :: 100
/** Frames run first and not measured, so every script has started and the heap has settled. */
WARMUP_FRAMES :: 100

/** Each script's body: its id comes as the chunk's argument. */
SCRIPT_SOURCE :: "local id = ... local acc = 0 while true do for k = 1, 20 do acc = acc + (id * k) % 7 end local r = ui.measure{x = acc % 1000, label = 'w'} ui.set{x = r.total} coroutine.yield() end"

/** ui.measure's parameters. */
MeasureParams :: struct {
    x : int,
    label : string,
}

/** ui.measure's result. */
MeasureResult :: struct {
    total : int,
    text : string,
}

/** ui.set's parameters. */
SetParams :: struct {
    x : int,
}

/** The app the actions see (VmOptions.app): what they've been given, summed. */
App :: struct {
    checksum : int,
}

/** ui.measure: x plus the label's length. */
measure :: fn(
    call : ptr[mut lua_host.ActionCall],
    params : ptr[MeasureParams],
    result : ptr[mut MeasureResult]
) -> lua_host.ActionError? {
    result^ = MeasureResult.{total = params.x + cast[int](params.label.count), text = params.label}
    return null
}

/** ui.set: adds x to the app's checksum. */
set :: fn(call : ptr[mut lua_host.ActionCall], params : ptr[SetParams]) -> lua_host.ActionError? {
    app := cast[ptr[mut App]](call.app)
    app.checksum = (app.checksum + params.x) % 1000000007
    return null
}

/** Writes error's message to standard error and ends the program with 1. */
fail :: fn(what : string, error : lua_host.HostError) #never_returns {
    io.eprintf("lua_ui_bench: %: %\n", what, error.message)
    lua_host.release_host_error(error)
    os.exit(1)
}

/** Microseconds in d. */
micros :: fn(d : time.Duration) -> f64 {
    return cast[f64](d.seconds) * 1000000.0 + cast[f64](d.nanos) / 1000.0
}

main :: fn() -> int {
    frames := 2000
    arguments := os.arguments()
    if arguments.count > 1 {
        n := strings.parse_unsigned(arguments[1]) or_else 0
        if n == 0 || n > 10000000 {
            io.eprintln("usage: lua_ui_bench [FRAMES]   (FRAMES from 1 to 10000000)")
            return 1
        }
        frames = cast[int](n)
    }
    app := runtime.new(App)
    defer runtime.free(app)
    vm := open_or_fail(lua_host.VmOptions.{app = cast[rawptr](app)})
    defer lua_host.close_vm(vm)
    start_scripts(&vm)

    times, no_room :: runtime.new_array(f64, cast[usize](frames))
    if no_room != null {
        io.eprintln("lua_ui_bench: no memory for the frames' times")
        return 1
    }
    defer runtime.free_array(times)
    yielded := 0
    out_of_budget := 0
    for frame in 0..<(WARMUP_FRAMES + frames) {
        measured := frame >= WARMUP_FRAMES
        start := time.monotonic()
        for slot in 0..<RUNS_PER_FRAME {
            id := lua_host.first_ready(&vm) or_else {
                io.eprintln("lua_ui_bench: no script is ready")
                return 1
            }
            if run_once(&vm, id) {
                if measured {
                    yielded += 1
                }
            }
            else if measured {
                out_of_budget += 1
            }
        }
        index := cast[usize](frame - WARMUP_FRAMES)
        if measured && index < times.count {
            times[index] = micros(time.since(start))
        }
    }
    sort_f64(times)
    total := 0.0
    for t in times {
        total += t
    }
    io.printf(
        "% frames of % runs, budget %: min %{.1} us, median %{.1} us, p99 %{.1} us, max %{.1} us, mean %{.1} us\n",
        frames,
        RUNS_PER_FRAME,
        BUDGET,
        quantile(times, 0, 100),
        quantile(times, 50, 100),
        quantile(times, 99, 100),
        quantile(times, 100, 100),
        total / cast[f64](times.count)
    )
    io.printf("runs: % yielded, % out of budget; checksum %\n", yielded, out_of_budget, app.checksum)
    return 0
}

/** A Vm opened with options; the program ends if it can't be made. */
open_or_fail :: fn(options : lua_host.VmOptions) -> lua_host.Vm {
    match lua_host.open_vm(options) {
        case Ok(vm) => return vm
        case Error(error) => fail("open_vm", error)
    }
}

/** The actions bound, an env granting them as ui.measure and ui.set, and SCRIPTS scripts of SCRIPT_SOURCE in it. */
start_scripts :: fn(vm : ptr[mut lua_host.Vm]) {
    measure_action : lua_host.Action
    match lua_host.new_action_with_result(vm, "ui.measure", measure) {
        case Ok(action) => measure_action = action
        case Error(_) => {
            io.eprintln("lua_ui_bench: ui.measure doesn't bind")
            os.exit(1)
        }
    }
    set_action : lua_host.Action
    match lua_host.new_action(vm, "ui.set", set) {
        case Ok(action) => set_action = action
        case Error(_) => {
            io.eprintln("lua_ui_bench: ui.set doesn't bind")
            os.exit(1)
        }
    }
    actions := lua_host.NamespaceAction.[
        .{name = "measure", action = measure_action},
        .{name = "set", action = set_action}
    ]
    namespaces := lua_host.Namespace.[.{name = "ui", actions = actions}]
    grants := lua_host.EnvGrants.{namespaces = namespaces}
    env := env_or_fail(vm, &grants)
    function := chunk_or_fail(vm, &env)
    for i in 0..<SCRIPTS {
        arguments := lua_host.Value.[.Int(cast[i64](i + 1))]
        made := lua_host.new_script(vm, &function, arguments[..])
        compiler.forget(arguments) // integers hold nothing
        match compiler.take(&made) {
            case Ok(id) => {}
            case Error(error) => fail("new_script", error)
        }
    }
    lua_host.release_ref(function)
    lua_host.release_ref(env)
}

/** make_env's env; the program ends if it can't be made. */
env_or_fail :: fn(vm : ptr[mut lua_host.Vm], grants : ptr[lua_host.EnvGrants]) -> lua_host.Ref {
    match lua_host.make_env(vm, grants) {
        case Ok(env) => return env
        case Error(error) => fail("make_env", error)
    }
}

/** SCRIPT_SOURCE loaded in env; the program ends if it doesn't load. */
chunk_or_fail :: fn(vm : ptr[mut lua_host.Vm], env : ptr[lua_host.Ref]) -> lua_host.Ref {
    match lua_host.load_text(vm, SCRIPT_SOURCE, "=ui", env) {
        case Ok(function) => return function
        case Error(error) => fail("load_text", error)
    }
}

/**
 * Runs the script id names with BUDGET: true if it yielded, false if its budget ran out. The program ends on anything
 * else.
 */
run_once :: fn(vm : ptr[mut lua_host.Vm], id : lua_host.ScriptId) -> bool {
    ran := lua_host.run(vm, id, BUDGET)
    match compiler.take(&ran) {
        case Ok(step) => {
            held := step
            yielded := false
            finished_early := false
            match held {
                case Yielded(values) => yielded = true
                case OutOfBudget => {}
                case _ => finished_early = true
            }
            lua_host.release_step(held)
            if finished_early {
                io.eprintln("lua_ui_bench: a run neither yielded nor ran out of budget")
                os.exit(1)
            }
            return yielded
        }
        case Error(error) => fail("run", error)
    }
}

/** The value numerator/denominator of the way through sorted (0 the least, 1 the greatest); 0 when it's empty. */
quantile :: fn(sorted : f64[], numerator : usize, denominator : usize) -> f64 {
    if sorted.count == 0 {
        return 0.0
    }
    index := (sorted.count - 1) * numerator / denominator
    if index < sorted.count {
        return sorted[index]
    }
    return 0.0
}

/** Sorts values ascending (an insertion sort: a few thousand frames). */
sort_f64 :: fn(values : mut f64[]) {
    for i in 1..<values.count {
        v := values[i]
        j := i
        loop {
            if j == 0 || values[j - 1] <= v {
                break
            }
            values[j] = values[j - 1]
            j -= 1
        }
        values[j] = v
    }
}
