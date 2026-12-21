package lua_host

/*
 * A placeholder for the scripts part (Script, run, budgets, awaits and mailboxes), which its owner replaces: the state
 * it keeps in each Vm, and the hooks open_vm and close_vm call.
 */

/**
 * What a Vm keeps for the scripts part (Script, run, budgets, awaits and mailboxes) (HostState.scripts). Empty until
 * its owner fills it.
 */
ScriptsState :: struct {
    unused : u8,
}

/** Sets up vm's HostState.scripts; open_vm calls it once the libraries are open. An error fails open_vm. */
open_scripts_state :: fn(vm : ptr[mut Vm]) -> Result[void, HostError] {
    vm.host.scripts = ScriptsState.{}
    return .Ok
}

/** Releases what vm's HostState.scripts holds; close_vm calls it before the Lua state closes. */
close_scripts_state :: fn(vm : ptr[mut Vm]) {
    vm.host.scripts = ScriptsState.{}
}
