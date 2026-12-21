package lua_host

/*
 * A placeholder for the env part (sandboxed _ENVs), which its owner replaces: the state it keeps in each Vm, and the
 * hooks open_vm and close_vm call.
 */

/** What a Vm keeps for the env part (sandboxed _ENVs) (HostState.env). Empty until its owner fills it. */
EnvState :: struct {
    unused : u8,
}

/** Sets up vm's HostState.env; open_vm calls it once the libraries are open. An error fails open_vm. */
open_env_state :: fn(vm : ptr[mut Vm]) -> Result[void, HostError] {
    vm.host.env = EnvState.{}
    return .Ok
}

/** Releases what vm's HostState.env holds; close_vm calls it before the Lua state closes. */
close_env_state :: fn(vm : ptr[mut Vm]) {
    vm.host.env = EnvState.{}
}
