/**
 * The Hemera-native host layer over vendor:lua: what a Hemera program uses to run Lua without the C API's stack
 * juggling. A Vm owns a Lua state and everything the host keeps for it; Refs pin Lua values from Hemera and are
 * released when dropped; Values carry nil, booleans, numbers, copied strings and Refs across; scripts suspend in
 * memory for as long as they like, under an instruction budget, waiting on tokens and tags; a sandboxed _ENV grants
 * only what the host chooses; reflection converts Hemera values to Lua and back, and handles carry host objects.
 *
 * Built only on vendor:lua's public functions (lua_*, luaL_*, luaopen_*). Nothing here lets a Lua error escape as
 * anything but a value the caller sees: every step that can raise runs protected and comes back as a HostError.
 *
 * Allocating: the Vm's memory comes from the allocator it's opened with; nothing needs an operating system.
 *
 * # The API
 *
 * What a host uses, by part. Everything else the package makes public is a helper its parts share (steps run
 * protected, converters, records, the sandbox's own Lua functions): public only because the parts are separate files,
 * not meant for a host, and free to change.
 *
 * The Vm (vm.hsc):
 * - open_vm(VmOptions) -> Vm, close_vm(Vm); VmOptions, DEFAULT_LIBRARIES.
 * - set_memory_cap, memory_cap, memory_usage, collect_garbage.
 * - HostError (HostErrorKind, release_host_error).
 * - ScriptContext and script_context(): what host functions and release functions find the Vm and the app through.
 * - For host functions written against the C API: vm_of(L), protected(L, step, data), has_room(L, n),
 *   traceback_handler.
 *
 * Values (value.hsc) and loading (load.hsc):
 * - Ref (new_ref, push_ref, copy_ref, ref_type, release_ref).
 * - Value (read_value, push_value, read_values, push_values, copy_value, ref_of_value, string_value, value_type,
 *   release_value, release_values), StringCopy.
 * - call(vm, function, arguments): trusted code, to completion, unbudgeted.
 * - load_text(vm, source, name, env), load_binary (trusted chunks only).
 *
 * Scripts (script.hsc, budget.hsc): new_script, run -> Step (release_step), close_script, the script's status and
 * whether it's runnable; tokens (new_token, post, push_token, token_at, token_of) and tags (post_tag); a script started
 * at a label or a named function (load_text_at, function_named).
 *
 * Debugging (debug.hsc): set_line_hook, which can stop a script at a line (Step.Stopped); continue_script, is_stopped;
 * locals_of (free_locals).
 *
 * The sandbox (env.hsc): make_env(vm, EnvGrants) with Namespace, HostFunction, NamespaceAction, EnvView, EnvValue;
 * make_view.
 *
 * Reflection (convert.hsc, handles.hsc, actions.hsc): push_typed, read_as[T], read_typed, free_typed, prepare_type[T],
 * ConvertError; register_handle_type, push_handle, check_handle[T]; new_action, new_action_with_result, Action,
 * ActionError.
 */
package lua_host

import tiers from "std:tiers"

/** The package's tier, Allocating: it needs an allocator, and nothing from an operating system. */
PACKAGE_TIER :: tiers.Tier.Allocating
