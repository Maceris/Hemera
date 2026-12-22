package window

/*
 * The Objective-C runtime, as macOS' side of this package calls AppKit through it: classes and selectors by name, and
 * objc_msgSend called as a C function of each method's own type. AppKit is loaded with dyld as the first window opens,
 * so a program needs nothing of it to be built.
 */
#if OS == .Mac {
    import runtime from "base:runtime"

    /** libobjc, the runtime. */
    OBJC :: #library("objc")
    /** libSystem, for which thread this is. */
    SYSTEM :: #library("System")

    // SPEC: https://developer.apple.com/documentation/objectivec/objective-c-runtime
    objc_getClass #foreign(OBJC) : fn(name : cstring) -> rawptr : ---
    objc_getProtocol #foreign(OBJC) : fn(name : cstring) -> rawptr : ---
    sel_registerName #foreign(OBJC) : fn(name : cstring) -> rawptr : ---
    objc_allocateClassPair #foreign(OBJC) : fn(super : rawptr, name : cstring, extra : usize) -> rawptr : ---
    objc_registerClassPair #foreign(OBJC) : fn(class : rawptr) : ---
    class_addProtocol #foreign(OBJC) : fn(class : rawptr, protocol : rawptr) -> bool : ---
    objc_autoreleasePoolPush #foreign(OBJC) : fn() -> rawptr : ---
    objc_autoreleasePoolPop #foreign(OBJC) : fn(pool : rawptr) : ---
    class_addMethod #foreign(OBJC) : fn(
        class : rawptr,
        selector : rawptr,
        method : rawptr,
        types : cstring
    ) -> bool : ---
    objc_getAssociatedObject #foreign(OBJC) : fn(object : rawptr, key : rawptr) -> rawptr : ---
    objc_setAssociatedObject #foreign(OBJC) : fn(
        object : rawptr,
        key : rawptr,
        value #escaping : rawptr,
        policy : usize
    ) : ---
    /*
     * Never called as this: message gives it as a function of a method's type. A call goes through the shim the
     * compiler makes for this declaration (docs/calling_convention.md, Calls to Foreign Code), which hands on as many
     * stack arguments as it says there are, so it says 16 parameters: at least 8 on the stack, more than any method
     * here takes
     */
    objc_msgSend #foreign(OBJC) : fn(
        a : rawptr,
        b : rawptr,
        c : rawptr,
        d : rawptr,
        e : rawptr,
        f : rawptr,
        g : rawptr,
        h : rawptr,
        i : rawptr,
        j : rawptr,
        k : rawptr,
        l : rawptr,
        m : rawptr,
        n : rawptr,
        o : rawptr,
        p : rawptr
    ) : ---
    #if TARGET_ARCH == .x86_64 {
        /** The same, for a method giving a struct in memory, as x86-64 gives a Frame. */
        objc_msgSend_stret #foreign(OBJC) : fn(
            a : rawptr,
            b : rawptr,
            c : rawptr,
            d : rawptr,
            e : rawptr,
            f : rawptr,
            g : rawptr,
            h : rawptr,
            i : rawptr,
            j : rawptr,
            k : rawptr,
            l : rawptr,
            m : rawptr,
            n : rawptr,
            o : rawptr,
            p : rawptr
        ) : ---
    }
    pthread_main_np #foreign(SYSTEM) : fn() -> i32 : ---

    /** objc_setAssociatedObject's policy for a value that's only kept, not an object of ours to retain. */
    ASSOCIATION_ASSIGN : usize : 0
    /** And for an object that's retained while it's kept. */
    ASSOCIATION_RETAIN : usize : 1

    /** AppKit, where dyld finds it. */
    APPKIT_PATH :: "/System/Library/Frameworks/AppKit.framework/AppKit\u{0}"
    /** dlopen's RTLD_LAZY | RTLD_GLOBAL. */
    RTLD_LAZY_GLOBAL : i32 : 0x1 | 0x8

    // SPEC: https://developer.apple.com/documentation/foundation/nsrect
    /** A rectangle in points, by its bottom left as AppKit has them (NSRect, CGRect). */
    Frame :: struct {
        x      : f64,
        y      : f64,
        width  : f64,
        height : f64,
    }
    #assert size_of(Frame) == 32

    /** A place in points (NSPoint, CGPoint), and a size (NSSize). */
    Place :: struct {
        x : f64,
        y : f64,
    }

    /** A range of characters (NSRange). */
    TextRange :: struct {
        location : usize,
        length : usize,
    }
    /** A TextRange's location for no range (NSNotFound). */
    NOT_FOUND : usize : 0x7FFF_FFFF_FFFF_FFFF

    // objc_msgSend's types, by what a method takes after the object and its selector, and gives
    SendNothing     :: alias fn(object : rawptr, selector : rawptr) -> rawptr #calling_convention(.c) #no_context
    SendObject      :: alias fn(
        object : rawptr,
        selector : rawptr,
        a #escaping : rawptr
    ) -> rawptr #calling_convention(.c) #no_context
    SendObjects     :: alias fn(
        object : rawptr,
        selector : rawptr,
        a #escaping : rawptr,
        b #escaping : rawptr
    ) -> rawptr #calling_convention(.c) #no_context
    SendObjects3    :: alias fn(
        object : rawptr,
        selector : rawptr,
        a #escaping : rawptr,
        b #escaping : rawptr,
        c #escaping : rawptr
    ) -> rawptr #calling_convention(.c) #no_context
    SendObjects4    :: alias fn(
        object : rawptr,
        selector : rawptr,
        a #escaping : rawptr,
        b #escaping : rawptr,
        c #escaping : rawptr,
        d #escaping : rawptr
    ) -> rawptr #calling_convention(.c) #no_context
    SendInt         :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : int
    ) -> rawptr #calling_convention(.c) #no_context
    SendInts        :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : int,
        b : int
    ) -> rawptr #calling_convention(.c) #no_context
    SendBool        :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : bool
    ) -> rawptr #calling_convention(.c) #no_context
    SendDouble      :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : f64
    ) -> rawptr #calling_convention(.c) #no_context
    SendBytes       :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : rawptr,
        b : usize
    ) -> rawptr #calling_convention(.c) #no_context
    SendFrame       :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : Frame
    ) -> rawptr #calling_convention(.c) #no_context
    SendFrameBool   :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : Frame,
        b : bool
    ) -> rawptr #calling_convention(.c) #no_context
    SendFrameObject :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : Frame,
        b : rawptr
    ) -> rawptr #calling_convention(.c) #no_context
    SendObjectPlace :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : rawptr,
        b : Place
    ) -> rawptr #calling_convention(.c) #no_context
    SendPlaceInt    :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : Place,
        b : int
    ) -> int #calling_convention(.c) #no_context
    SendWindow      :: alias fn(
        object : rawptr,
        selector : rawptr,
        content : Frame,
        style : usize,
        backing : usize,
        later : bool
    ) -> rawptr #calling_convention(.c) #no_context
    SendTracking    :: alias fn(
        object : rawptr,
        selector : rawptr,
        rect : Frame,
        options : usize,
        owner : rawptr,
        information : rawptr
    ) -> rawptr #calling_convention(.c) #no_context
    SendNextEvent   :: alias fn(
        object : rawptr,
        selector : rawptr,
        mask : usize,
        until : rawptr,
        mode : rawptr,
        dequeue : bool
    ) -> rawptr #calling_convention(.c) #no_context
    GiveInt         :: alias fn(object : rawptr, selector : rawptr) -> int #calling_convention(.c) #no_context
    GiveUnit        :: alias fn(
        object : rawptr,
        selector : rawptr,
        index : usize
    ) -> u16 #calling_convention(.c) #no_context
    GiveBool        :: alias fn(object : rawptr, selector : rawptr) -> bool #calling_convention(.c) #no_context
    GiveBoolOf      :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : rawptr
    ) -> bool #calling_convention(.c) #no_context
    GiveBoolOfTwo   :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : rawptr,
        b : rawptr
    ) -> bool #calling_convention(.c) #no_context
    GiveDouble      :: alias fn(object : rawptr, selector : rawptr) -> f64 #calling_convention(.c) #no_context
    GivePlace       :: alias fn(object : rawptr, selector : rawptr) -> Place #calling_convention(.c) #no_context
    GiveFrame       :: alias fn(object : rawptr, selector : rawptr) -> Frame #calling_convention(.c) #no_context
    GiveFrameOf     :: alias fn(
        object : rawptr,
        selector : rawptr,
        a : Frame
    ) -> Frame #calling_convention(.c) #no_context

    /**
     * Give objc_msgSend as a function of a method's type, one that doesn't give a Frame.
     *
     * @return The function; F has the object and the selector first, then the method's parameters, as C passes them.
     */
    message :: fn[F]() -> F {
        return cast[F](cast[rawptr](objc_msgSend))
    }

    /** The same, for a method that gives a Frame. */
    frame_message :: fn[F]() -> F {
        #if TARGET_ARCH == .x86_64 {
            return cast[F](cast[rawptr](objc_msgSend_stret))
        }
        #else {
            return cast[F](cast[rawptr](objc_msgSend))
        }
    }

    /** Call a method that takes nothing, and gives an object, or nothing: then what's given means nothing. */
    send :: fn(object : rawptr, name : cstring) -> rawptr {
        return message[SendNothing]()(object, sel_registerName(name))
    }

    /** Call a method that takes an object, null for none. */
    send_object :: fn(object : rawptr, name : cstring, a #escaping : rawptr) -> rawptr {
        return message[SendObject]()(object, sel_registerName(name), a)
    }

    /** Call a method that takes an NSInteger, or an enumeration. */
    send_int :: fn(object : rawptr, name : cstring, a : int) -> rawptr {
        return message[SendInt]()(object, sel_registerName(name), a)
    }

    /** Call a method that takes a BOOL. */
    send_bool :: fn(object : rawptr, name : cstring, a : bool) {
        _ = message[SendBool]()(object, sel_registerName(name), a)
    }

    /** Call a method that gives an NSInteger, or an enumeration. */
    give_int :: fn(object : rawptr, name : cstring) -> int {
        return message[GiveInt]()(object, sel_registerName(name))
    }

    /** Call a method that gives a BOOL. */
    give_bool :: fn(object : rawptr, name : cstring) -> bool {
        return message[GiveBool]()(object, sel_registerName(name))
    }

    /** Call a method that gives a CGFloat. */
    give_double :: fn(object : rawptr, name : cstring) -> f64 {
        return message[GiveDouble]()(object, sel_registerName(name))
    }

    /** Call a method that gives an NSPoint. */
    give_place :: fn(object : rawptr, name : cstring) -> Place {
        return message[GivePlace]()(object, sel_registerName(name))
    }

    /** Call a method that gives an NSRect. */
    give_frame :: fn(object : rawptr, name : cstring) -> Frame {
        return frame_message[GiveFrame]()(object, sel_registerName(name))
    }

    /** Call a method that takes an NSRect and gives another. */
    give_frame_of :: fn(object : rawptr, name : cstring, a : Frame) -> Frame {
        return frame_message[GiveFrameOf]()(object, sel_registerName(name), a)
    }

    /** Whether an object, or a class, has a method. */
    responds :: fn(object : rawptr, name : cstring) -> bool {
        return message[GiveBoolOf]()(object, sel_registerName("respondsToSelector:"), sel_registerName(name))
    }

    /**
     * Make an NSString.
     *
     * @param text UTF-8; what isn't becomes U+FFFD.
     * @return The string, the autorelease pool's; null when there's no memory for it.
     */
    ns_string :: fn(text : string) -> rawptr {
        units, error :: runtime.new_array(u16, text.count + 1, context.allocator)
        if error != null {
            return null
        }
        defer runtime.free_array(units, context.allocator)
        length :: runtime.utf8_to_utf16(text, units)
        return message[SendBytes]()(
            objc_getClass("NSString"),
            sel_registerName("stringWithCharacters:length:"),
            units.data,
            min(length, units.count)
        )
    }

    /**
     * Convert an NSString to a new string.
     *
     * @param text The NSString.
     * @param allocator Where the string comes from.
     * @return UTF-8, "" with no memory for an empty one; None when text is null, or there's no memory.
     */
    text_of_ns_string :: fn(text : rawptr, allocator : runtime.Allocator) -> string? {
        if text == null {
            return null
        }
        length :: cast[usize](give_int(text, "length"))
        units, units_error :: runtime.new_array(u16, length + 1, context.allocator)
        if units_error != null {
            return null
        }
        defer runtime.free_array(units, context.allocator)
        for i in cast[usize](0)..<length {
            if i < units.count {
                units[i] = message[GiveUnit]()(text, sel_registerName("characterAtIndex:"), i)
            }
        }
        whole :: units[0..<min(length, units.count)]
        nowhere : mut u8[]
        size :: runtime.utf16_to_utf8(whole, nowhere)
        if size == 0 {
            return ""
        }
        bytes, error :: runtime.new_array(u8, size, allocator)
        if error != null {
            return null
        }
        _ = runtime.utf16_to_utf8(whole, bytes)
        return string_of_bytes(bytes)
    }

    /**
     * Load AppKit into the program, if it isn't.
     *
     * @return Whether it's there: its classes are found by name from then on, and its functions by appkit_function.
     */
    load_appkit :: fn() -> bool {
        return runtime.dlopen(cast[rawptr](APPKIT_PATH.data), RTLD_LAZY_GLOBAL) != null
    }

    /**
     * Find a C function of AppKit's, or of the frameworks it brings, like CoreGraphics.
     *
     * @param name Its name, with a terminator.
     * @return Its address; null when there's none of that name.
     */
    appkit_function :: fn(name : cstring) -> rawptr {
        // RTLD_DEFAULT, every library that's loaded
        return runtime.dlsym(cast[rawptr](cast[int](-2)), bit_cast[rawptr](name))
    }

    /**
     * Add a method to a class being made.
     *
     * @param class The class, not registered yet.
     * @param name Its selector.
     * @param method A .c function taking the object, the selector and the method's parameters.
     * @param types The parameters' and the result's types, as the runtime writes them.
     */
    add_method :: fn(class : rawptr, name : cstring, method : rawptr, types : cstring) {
        _ = class_addMethod(class, sel_registerName(name), method, types)
    }
}
