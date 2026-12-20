/*
 * The Vulkan backend's build package: its GPU tests, and the example once it's there, each linked against the
 * Vulkan loader. Windows programs link the loader's import library, vulkan-1.lib, from the Vulkan SDK's Lib folder,
 * which this finds from the VULKAN_SDK environment variable the SDK's installer sets. Other programs link the
 * system's libvulkan where the linker finds it, as with --sysroot for a Linux program built elsewhere.
 *
 *     hemera vendor/imgui/backends/vulkan/build --targets=tests     builds build/bin/imgui_impl_vulkan_tests, which runs them
 *     hemera vendor/imgui/backends/vulkan/build --targets=example   builds build/bin/imgui_vulkan
 *
 * Settings and options on the command line, like --test-filter or --release, carry over to every target.
 */

package build

import compiler from "base:compiler"
import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"

build :: fn() {
    library_path : string = ""
    match vulkan_library_path() {
        case Some(path) => library_path = path
        case None => return void
    }

    tests := compiler.command_line_options()
    tests.name = "tests"
    tests.root = ".."
    tests.output_path = "bin/imgui_impl_vulkan_tests"
    tests.test = true
    add_library_path(&tests, library_path)
    _ = compiler.add_target(tests)

    // The example, from phase 1 on; a build before it's written has the tests alone
    example_root :: "../../../examples/vulkan"
    if compiler.declares(example_root, "main") {
        example := compiler.command_line_options()
        example.name = "example"
        example.root = example_root
        example.output_path = "bin/imgui_vulkan"
        add_library_path(&example, library_path)
        _ = compiler.add_target(example)
    }
}

/**
 * The folder the Vulkan loader's library is linked from.
 *
 * @return For a Windows program, the SDK's Lib folder under VULKAN_SDK, or None after reporting an error without
 *     VULKAN_SDK, as nothing else has vulkan-1.lib; for any other, "", the linker's own folders.
 */
vulkan_library_path :: fn() -> string? {
    options :: compiler.command_line_options()
    if options.target_options.os != .Windows {
        return ""
    }
    match os.get_environment("VULKAN_SDK") {
        case Ok(sdk) => return strings.concat(string.[sdk, "/Lib"]) or_else sdk
        case Error(_) => {}
    }
    compiler.report_error(
        #source_location,
        "VULKAN_SDK isn't set: install the Vulkan SDK (https://vulkan.lunarg.com), whose Lib folder has vulkan-1.lib"
    )
    return null
}

/** Give a target the loader's folder, unless it's "", the linker's own. */
add_library_path :: fn(options : ptr[mut compiler.BuildOptions], path #escaping : string) {
    if path != "" {
        runtime.array_add(&options.target_options.library_paths, path)
    }
}

#run build()
