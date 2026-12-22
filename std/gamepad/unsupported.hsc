package gamepad

// Systems whose pads aren't read: there are none but those that are made up
#if OS != .Windows && OS != .Mac && OS != .Linux {
    /** Nothing's kept. */
    SystemGamepads :: struct {}

    /** Nothing to start. */
    system_open :: fn(system : ptr[mut SystemGamepads]) {
        _ = system
    }

    /** Nothing to stop. */
    system_close :: fn(system : ptr[mut SystemGamepads]) {
        _ = system
    }

    /** Nothing to read. */
    system_update :: fn(pads : ptr[mut Gamepads]) {
        _ = pads
    }
}
