package lua_host

/*
 * A placeholder for the convert part (reflection converters, handles and actions), which its owner replaces: the state
 * it keeps in each Vm, and the hooks open_vm and close_vm call.
 */

/**
 * What a Vm keeps for the convert part (reflection converters, handles and actions) (HostState.convert). Empty until
 * its owner fills it.
 */
ConvertState :: struct {
    unused : u8,
}

/** Sets up vm's HostState.convert; open_vm calls it once the libraries are open. An error fails open_vm. */
open_convert_state :: fn(vm : ptr[mut Vm]) -> Result[void, HostError] {
    vm.host.convert = ConvertState.{}
    return .Ok
}

/** Releases what vm's HostState.convert holds; close_vm calls it before the Lua state closes. */
close_convert_state :: fn(vm : ptr[mut Vm]) {
    vm.host.convert = ConvertState.{}
}
