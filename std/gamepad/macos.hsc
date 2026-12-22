package gamepad

/*
 * macOS' side: the GameController framework, through the Objective-C runtime, and loaded as it's opened, so a program
 * needs nothing of it to be built.
 */
#if OS == .Mac {
    import runtime from "base:runtime"

    /** libobjc, the Objective-C runtime. */
    OBJC :: #library("objc")

    objc_getClass #foreign(OBJC)            : fn(name : cstring) -> rawptr : ---
    sel_registerName #foreign(OBJC)         : fn(name : cstring) -> rawptr : ---
    objc_autoreleasePoolPush #foreign(OBJC) : fn() -> rawptr               : ---
    objc_autoreleasePoolPop #foreign(OBJC)  : fn(pool : rawptr)            : ---
    // Never called as this, but as a function of each method's type: none here takes anything on the stack
    objc_msgSend #foreign(OBJC) : fn(object : rawptr, selector : rawptr, a : rawptr) -> rawptr : ---

    GiveObject   :: alias fn(object : rawptr, selector : rawptr) -> rawptr #calling_convention(.c) #no_context
    GiveObjectAt :: alias fn(
        object : rawptr,
        selector : rawptr,
        index : usize
    ) -> rawptr #calling_convention(.c) #no_context
    GiveCount    :: alias fn(object : rawptr, selector : rawptr) -> usize #calling_convention(.c) #no_context
    GiveBool     :: alias fn(object : rawptr, selector : rawptr) -> bool #calling_convention(.c) #no_context
    GiveFloat    :: alias fn(object : rawptr, selector : rawptr) -> f32 #calling_convention(.c) #no_context

    /** dlopen's RTLD_LAZY | RTLD_GLOBAL. */
    RTLD_LAZY_GLOBAL : i32 : 0x1 | 0x8
    /** The framework, where dyld finds it. */
    FRAMEWORK_PATH :: "/System/Library/Frameworks/GameController.framework/GameController\u{0}"

    /** What's kept of the pads. */
    SystemGamepads :: struct {
        /** GCController, the class; null without the framework. */
        class : rawptr,
        /** Each slot's GCController, retained; null for none. */
        controllers : rawptr[MAX_GAMEPADS],
    }

    /** objc_msgSend as a function of a method's type. */
    message :: fn[F]() -> F {
        return cast[F](cast[rawptr](objc_msgSend))
    }

    /** Call a method that takes nothing and gives an object. One of null's gives null. */
    send :: fn(object : rawptr, name : cstring) -> rawptr {
        return message[GiveObject]()(object, sel_registerName(name))
    }

    /** Load the framework. */
    system_open :: fn(system : ptr[mut SystemGamepads]) {
        if runtime.dlopen(cast[rawptr](FRAMEWORK_PATH.data), RTLD_LAZY_GLOBAL) != null {
            system.class = objc_getClass("GCController")
        }
    }

    /** Let go of the pads. The framework stays: Objective-C's can't be unloaded. */
    system_close :: fn(system : ptr[mut SystemGamepads]) {
        for &controller in system.controllers {
            if controller^ != null {
                _ = send(controller^, "release")
                controller^ = null
            }
        }
    }

    /** See which pads there are, and read each. */
    system_update :: fn(pads : ptr[mut Gamepads]) {
        system :: &pads.system
        if system.class == null {
            return void
        }
        pool :: objc_autoreleasePoolPush()
        defer objc_autoreleasePoolPop(pool)
        found :: send(system.class, "controllers")
        count :: message[GiveCount]()(found, sel_registerName("count"))
        // Those that are gone leave their places first
        for &controller in system.controllers {
            if controller^ == null {
                continue
            }
            there := false
            for i in cast[usize](0)..<count {
                there |= controller_at(found, i) == controller^
            }
            if !there {
                _ = send(controller^, "release")
                controller^ = null
            }
        }
        for i in cast[usize](0)..<count {
            take_place(system, controller_at(found, i))
        }
        for controller, i in system.controllers {
            keep_state(pads, i, state_of_controller(controller))
        }
    }

    /** One of an NSArray's, by its index, which is within it. */
    controller_at :: fn(found : rawptr, index : usize) -> rawptr {
        return message[GiveObjectAt]()(found, sel_registerName("objectAtIndex:"), index)
    }

    /** Give a pad the first free place, if it hasn't one and has two sticks, as a television's remote hasn't. */
    take_place :: fn(system : ptr[mut SystemGamepads], controller #escaping : rawptr) {
        for each in system.controllers {
            if each == controller {
                return void
            }
        }
        if send(controller, "extendedGamepad") == null {
            return void
        }
        for &each in system.controllers {
            if each^ == null {
                each^ = send(controller, "retain")
                return void
            }
        }
    }

    /** Whether a button of a pad's is held. One it hasn't, null, isn't. */
    is_pressed :: fn(gamepad : rawptr, name : cstring) -> bool {
        button :: send(gamepad, name)
        return button != null && message[GiveBool]()(button, sel_registerName("isPressed"))
    }

    /** The value of a button or axis: 0 for null. */
    value_of :: fn(element : rawptr) -> f32 {
        return if element == null { 0 } else { message[GiveFloat]()(element, sel_registerName("value")) }
    }

    /**
     * How a GCController is.
     *
     * @param controller The controller, or null.
     * @return Its state; null for no controller, or one that has no extended gamepad's profile.
     */
    state_of_controller :: fn(controller : rawptr) -> State? {
        if controller == null {
            return null
        }
        gamepad :: send(controller, "extendedGamepad")
        if gamepad == null {
            return null
        }
        dpad :: send(gamepad, "dpad")
        left :: send(gamepad, "leftThumbstick")
        right :: send(gamepad, "rightThumbstick")
        buttons := bit_if(is_pressed(gamepad, "buttonA"), .FaceDown)
            | bit_if(is_pressed(gamepad, "buttonB"), .FaceRight)
            | bit_if(is_pressed(gamepad, "buttonX"), .FaceLeft)
            | bit_if(is_pressed(gamepad, "buttonY"), .FaceUp)
            | bit_if(is_pressed(dpad, "up"), .DpadUp)
            | bit_if(is_pressed(dpad, "down"), .DpadDown)
            | bit_if(is_pressed(dpad, "left"), .DpadLeft)
            | bit_if(is_pressed(dpad, "right"), .DpadRight)
        // The rest have been there since macOS 10.15, but not on every pad
        buttons |= bit_if(is_pressed(gamepad, "leftShoulder"), .LeftShoulder)
            | bit_if(is_pressed(gamepad, "rightShoulder"), .RightShoulder)
            | bit_if(is_pressed(gamepad, "leftThumbstickButton"), .LeftStick)
            | bit_if(is_pressed(gamepad, "rightThumbstickButton"), .RightStick)
            | bit_if(is_pressed(gamepad, "buttonMenu"), .Start)
            | bit_if(is_pressed(gamepad, "buttonOptions"), .Back)
        return State.{
            buttons = buttons,
            left_x = value_of(send(left, "xAxis")),
            left_y = value_of(send(left, "yAxis")),
            right_x = value_of(send(right, "xAxis")),
            right_y = value_of(send(right, "yAxis")),
            left_trigger = value_of(send(gamepad, "leftTrigger")),
            right_trigger = value_of(send(gamepad, "rightTrigger")),
        }
    }
}
