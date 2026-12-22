package window

/*
 * Windows' side: a window of the program's own class, whose window procedure turns the messages Windows sends it into
 * Events. user32 calls it from inside PeekMessageW and DispatchMessageW, which system_pump calls, so it runs on the
 * window's thread with that call's context, and finds its Window through the window's GWLP_USERDATA.
 */
#if OS == .Windows {
    import runtime from "base:runtime"

    /** user32.dll, where windows and their messages are. */
    USER32 :: #library("user32")
    /** kernel32.dll, for the program's module handle and the last error. */
    KERNEL32 :: #library("kernel32")

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/winuser/nc-winuser-wndproc
    /** A window procedure, which Windows calls with each message for the window. */
    WindowProcedure :: alias fn(window : rawptr, message : u32, w : usize, l : int) -> int #calling_convention(.c)

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-wndclassexw
    /** A window class, as RegisterClassExW takes it (WNDCLASSEXW). */
    WindowClass :: struct {
        size         : u32,
        style        : u32,
        procedure    : WindowProcedure,
        class_extra  : i32,
        window_extra : i32,
        instance     : rawptr,
        icon         : rawptr,
        cursor       : rawptr,
        background   : rawptr,
        menu_name    : rawptr,
        class_name   : rawptr,
        small_icon   : rawptr,
    }
    #assert size_of(WindowClass) == 80

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-msg
    /** A message from the thread's queue (MSG). */
    Message :: struct {
        window  : rawptr,
        message : u32,
        w       : usize,
        l       : int,
        time    : u32,
        x       : i32,
        y       : i32,
        private : u32,
    }
    #assert size_of(Message) == 48

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/windef/ns-windef-rect
    /** A rectangle (RECT). */
    Rect :: struct {
        left   : i32,
        top    : i32,
        right  : i32,
        bottom : i32,
    }
    #assert size_of(Rect) == 16

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-createstructw
    /** What CreateWindowExW was given, which WM_NCCREATE's l points to (CREATESTRUCTW). */
    CreateStruct :: struct {
        create_parameter : rawptr,
        instance         : rawptr,
        menu             : rawptr,
        parent           : rawptr,
        height           : i32,
        width            : i32,
        y                : i32,
        x                : i32,
        style            : i32,
        name             : rawptr,
        class_name       : rawptr,
        extended_style   : u32,
    }
    #assert size_of(CreateStruct) == 80

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/wingdi/ns-wingdi-bitmapinfoheader
    /** How a device-independent bitmap's pixels are laid out (BITMAPINFOHEADER). */
    BitmapInfoHeader :: struct {
        size : u32,
        width : i32,
        /** Negative for rows top to bottom. */
        height           : i32,
        planes           : u16,
        bit_count        : u16,
        compression      : u32,
        size_image       : u32,
        x_pels_per_meter : i32,
        y_pels_per_meter : i32,
        colors_used      : u32,
        colors_important : u32,
    }
    #assert size_of(BitmapInfoHeader) == 40

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-trackmouseevent
    /** What TrackMouseEvent's asked to watch for (TRACKMOUSEEVENT). */
    TrackMouse :: struct #scoped {
        size       : u32,
        flags      : u32,
        window     : rawptr,
        hover_time : u32,
    }
    #assert size_of(TrackMouse) == 24
    // Point is laid out as POINT is, so ClientToScreen takes one
    #assert size_of(Point) == 8

    /** gdi32.dll, for drawing pixels into a window. */
    GDI32 :: #library("gdi32")

    /*
     * GDI's calls only read what they're given, and draw into the system's memory, not the program's: so they're
     * #writes_nothing.
     */
    GetDC #foreign(USER32) #writes_nothing : fn(window : rawptr) -> rawptr : ---
    ReleaseDC #foreign(USER32) #writes_nothing : fn(window : rawptr, dc : rawptr) -> i32 : ---
    SetDIBitsToDevice #foreign(GDI32) #writes_nothing : fn(
        dc : rawptr,
        x : i32,
        y : i32,
        width : u32,
        height : u32,
        source_x : i32,
        source_y : i32,
        start_scan : u32,
        lines : u32,
        bits : rawptr,
        info : ptr[BitmapInfoHeader],
        color_use : u32
    ) -> i32 : ---
    PatBlt #foreign(GDI32) #writes_nothing : fn(
        dc : rawptr,
        x : i32,
        y : i32,
        width : i32,
        height : i32,
        operation : u32
    ) -> i32 : ---

    GetModuleHandleW #foreign(KERNEL32) : fn(name : rawptr) -> rawptr : ---
    GetLastError #foreign(KERNEL32) : fn() -> u32 : ---

    RegisterClassExW #foreign(USER32) : fn(class : ptr[WindowClass]) -> u16 : ---
    CreateWindowExW #foreign(USER32) : fn(
        extended_style : u32,
        class_name : rawptr,
        name : rawptr,
        style : u32,
        x : i32,
        y : i32,
        width : i32,
        height : i32,
        parent : rawptr,
        menu : rawptr,
        instance : rawptr,
        parameter #escaping : rawptr
    ) -> rawptr : ---
    DestroyWindow #foreign(USER32) : fn(window : rawptr) -> i32 : ---
    DefWindowProcW #foreign(USER32) : fn(window : rawptr, message : u32, w : usize, l : int) -> int : ---
    ShowWindow #foreign(USER32) : fn(window : rawptr, command : i32) -> i32 : ---
    SetWindowPos #foreign(USER32) : fn(
        window : rawptr,
        after : rawptr,
        x : i32,
        y : i32,
        width : i32,
        height : i32,
        flags : u32
    ) -> i32 : ---
    GetClientRect #foreign(USER32) : fn(window : rawptr, rect : ptr[mut Rect]) -> i32 : ---
    AdjustWindowRectExForDpi #foreign(USER32) : fn(
        rect : ptr[mut Rect],
        style : u32,
        menu : i32,
        extended_style : u32,
        dpi : u32
    ) -> i32 : ---
    GetDpiForWindow #foreign(USER32)               : fn(window : rawptr) -> u32                           : ---
    SetProcessDpiAwarenessContext #foreign(USER32) : fn(awareness : int) -> i32                           : ---
    SetWindowLongPtrW #foreign(USER32)             : fn(window : rawptr, index : i32, value : int) -> int : ---
    GetWindowLongPtrW #foreign(USER32)             : fn(window : rawptr, index : i32) -> int              : ---
    LoadCursorW #foreign(USER32)                   : fn(instance : rawptr, name : usize) -> rawptr        : ---
    PeekMessageW #foreign(USER32) : fn(
        message : ptr[mut Message],
        window : rawptr,
        first : u32,
        last : u32,
        remove : u32
    ) -> i32 : ---
    WaitMessage #foreign(USER32)      : fn() -> i32                            : ---
    TranslateMessage #foreign(USER32) : fn(message : ptr[Message]) -> i32      : ---
    DispatchMessageW #foreign(USER32) : fn(message : ptr[Message]) -> int      : ---
    GetKeyState #foreign(USER32)      : fn(key : i32) -> i16                   : ---
    SetCapture #foreign(USER32)       : fn(window : rawptr) -> rawptr          : ---
    ReleaseCapture #foreign(USER32)   : fn() -> i32                            : ---
    GetCapture #foreign(USER32)       : fn() -> rawptr                         : ---
    TrackMouseEvent #foreign(USER32)  : fn(track : ptr[mut TrackMouse]) -> i32 : ---
    SetCursor #foreign(USER32)        : fn(cursor : rawptr) -> rawptr          : ---
    SetCursorPos #foreign(USER32)     : fn(x : i32, y : i32) -> i32            : ---
    ClientToScreen #foreign(USER32)      : fn(window : rawptr, point : ptr[mut Point]) -> i32 : ---
    MapVirtualKeyW #foreign(USER32)      : fn(code : u32, map_type : u32) -> u32              : ---
    IsIconic #foreign(USER32)            : fn(window : rawptr) -> i32                         : ---
    IsWindowVisible #foreign(USER32)     : fn(window : rawptr) -> i32                         : ---
    SetWindowTextW #foreign(USER32)      : fn(window : rawptr, text : rawptr) -> i32          : ---
    BringWindowToTop #foreign(USER32)    : fn(window : rawptr) -> i32                         : ---
    SetForegroundWindow #foreign(USER32) : fn(window : rawptr) -> i32                         : ---
    GetForegroundWindow #foreign(USER32) : fn() -> rawptr : ---
    SetFocus #foreign(USER32) : fn(window : rawptr) -> rawptr : ---
    SetLayeredWindowAttributes #foreign(USER32) : fn(window : rawptr, key : u32, alpha : u8, flags : u32) -> i32 : ---
    GetCursorPos #foreign(USER32) : fn(point : ptr[mut Point]) -> i32 : ---
    WindowFromPoint #foreign(USER32) : fn(point : Point) -> rawptr : ---
    GetWindowThreadProcessId #foreign(USER32) : fn(window : rawptr, process : rawptr) -> u32 : ---
    GetCurrentThreadId #foreign(KERNEL32) : fn() -> u32 : ---
    GetClassNameW #foreign(USER32) : fn(window : rawptr, name : ptr[mut u16], count : i32) -> i32 : ---
    GetTopWindow #foreign(USER32) : fn(window : rawptr) -> rawptr : ---
    GetWindow #foreign(USER32) : fn(window : rawptr, command : u32) -> rawptr : ---
    GetLayeredWindowAttributes #foreign(USER32) : fn(
        window : rawptr,
        key : ptr[mut u32],
        alpha : ptr[mut u8],
        flags : ptr[mut u32]
    ) -> i32 : ---
    EnumDisplayMonitors #foreign(USER32) : fn(
        dc : rawptr,
        clip : rawptr,
        callback : MonitorProcedure,
        data : int
    ) -> i32 : ---
    GetMonitorInfoW #foreign(USER32) : fn(monitor : rawptr, info : ptr[mut MonitorInfo]) -> i32 : ---

    OpenClipboard #foreign(USER32)    : fn(owner : rawptr) -> i32  : ---
    CloseClipboard #foreign(USER32)   : fn() -> i32                : ---
    EmptyClipboard #foreign(USER32)   : fn() -> i32                : ---
    GetClipboardData #foreign(USER32) : fn(format : u32) -> rawptr : ---
    SetClipboardData #foreign(USER32) : fn(format : u32, memory #escaping : rawptr) -> rawptr : ---
    GlobalAlloc #foreign(KERNEL32)    : fn(flags : u32, size : usize) -> rawptr               : ---
    GlobalFree #foreign(KERNEL32)     : fn(memory : rawptr) -> rawptr                         : ---
    GlobalLock #foreign(KERNEL32)     : fn(memory : rawptr) -> rawptr                         : ---
    GlobalUnlock #foreign(KERNEL32)   : fn(memory : rawptr) -> i32                            : ---
    GlobalSize #foreign(KERNEL32)     : fn(memory : rawptr) -> usize                          : ---
    Sleep #foreign(KERNEL32) : fn(milliseconds : u32) : ---

    /** shcore.dll, for a display's scale. */
    SHCORE :: #library("shcore")

    GetDpiForMonitor #foreign(SHCORE) : fn(
        monitor : rawptr,
        kind : u32,
        x : ptr[mut u32],
        y : ptr[mut u32]
    ) -> i32 : ---

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/winuser/nc-winuser-monitorenumproc
    /** What EnumDisplayMonitors calls for each display (MONITORENUMPROC). */
    MonitorProcedure :: alias fn(
        monitor #escaping : rawptr,
        dc : rawptr,
        rect : rawptr,
        data : int
    ) -> i32 #calling_convention(.c)

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-monitorinfo
    /** A display's rectangles, as GetMonitorInfoW gives them (MONITORINFO). */
    MonitorInfo :: struct {
        size    : u32,
        monitor : Rect,
        work    : Rect,
        flags   : u32,
    }
    #assert size_of(MonitorInfo) == 40

    /** The clipboard's format for text: UTF-16, with a terminator (CF_UNICODETEXT). */
    CF_UNICODETEXT : u32 : 13
    /** GlobalAlloc's flag for memory that's locked to be read, as the clipboard's is (GMEM_MOVEABLE). */
    GMEM_MOVEABLE : u32 : 0x0002
    /** How many times the clipboard's asked for, a millisecond apart, while another program has it open. */
    CLIPBOARD_TRIES :: 20

    /** The window class's name, "hemera.window", as UTF-16 with a terminator. */
    CLASS_NAME :: u16.[0x68, 0x65, 0x6D, 0x65, 0x72, 0x61, 0x2E, 0x77, 0x69, 0x6E, 0x64, 0x6F, 0x77, 0]
    /** RegisterClassExW's error for a class that's registered already, as it is from a window opened before. */
    ERROR_CLASS_ALREADY_EXISTS : u32 : 1410

    // Class and window styles
    CS_OWNDC : u32 : 0x0020
    WS_OVERLAPPEDWINDOW : u32 : 0x00CF0000
    /** WS_OVERLAPPEDWINDOW without the sizing border and the maximize button. */
    WS_FIXED          : u32 : 0x00CA0000
    CW_USEDEFAULT     : i32 : -2147483648
    SW_SHOW           : i32 : 5
    SWP_NOMOVE        : u32 : 0x0002
    SWP_NOZORDER      : u32 : 0x0004
    SWP_NOACTIVATE    : u32 : 0x0010
    SWP_NOSIZE        : u32 : 0x0001
    SWP_FRAMECHANGED  : u32 : 0x0020
    SWP_SHOWWINDOW    : u32 : 0x0040
    SWP_NOOWNERZORDER : u32 : 0x0200
    SW_HIDE           : i32 : 0
    SW_SHOWNA         : i32 : 8
    /** A window without a frame (WS_POPUP), for one that isn't decorated. */
    WS_POPUP      : u32 : 0x80000000
    WS_VISIBLE    : u32 : 0x10000000
    WS_MINIMIZE   : u32 : 0x20000000
    WS_DISABLED   : u32 : 0x08000000
    WS_MAXIMIZE   : u32 : 0x01000000
    WS_EX_TOPMOST : u32 : 0x00000008
    /** Not on the taskbar, nor in Alt+Tab's list. */
    WS_EX_TOOLWINDOW : u32 : 0x00000080
    /** On the taskbar even when it's owned. */
    WS_EX_APPWINDOW : u32 : 0x00040000
    /** See-through by SetLayeredWindowAttributes. */
    WS_EX_LAYERED : u32 : 0x00080000
    /** SetLayeredWindowAttributes's flag for its alpha. */
    LWA_ALPHA : u32 : 0x00000002
    /** GetWindow's command for the window below one in the order. */
    GW_HWNDNEXT : u32 : 2
    /**
     * How many top-level windows system_simulated_window_at looks at, at most: more than a desktop has (Windows gives a
     * session 10,000 of its objects by default), so a walk the order changing under can't go on forever.
     */
    MOST_WINDOWS_WALKED :: 65536
    /** SetWindowPos's place in the order: the top, the topmost windows' band, and out of it. */
    HWND_TOP       : int : 0
    HWND_TOPMOST   : int : -1
    HWND_NOTOPMOST : int : -2
    GWL_STYLE      : i32 : -16
    GWL_EXSTYLE    : i32 : -20
    /** The owner of a window that isn't a child, as GetWindowLongPtrW and SetWindowLongPtrW know it. */
    GWLP_HWNDPARENT : i32 : -8
    GWLP_USERDATA : i32 : -21
    /** MONITORINFO's flag for the primary display. */
    MONITORINFOF_PRIMARY : u32 : 1
    /** GetDpiForMonitor's kind for the scale the user chose (MDT_EFFECTIVE_DPI). */
    MDT_EFFECTIVE_DPI : u32 : 0
    /** How many UTF-16 units of a window's class name window_at reads: one more than CLASS_NAME has. */
    CLASS_NAME_ROOM :: 16
    PM_REMOVE : u32 : 1
    /** DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2: sizes in the display's own pixels, and WM_DPICHANGED. */
    PER_MONITOR_AWARE_V2 : int : -4
    /** The pixels per inch of a display at 100%. */
    BASE_DPI : f32 : 96
    /** A bitmap's pixels as they are, not compressed (BI_RGB). */
    BI_RGB : u32 : 0
    /** A bitmap's colours as red, green and blue, not palette indexes (DIB_RGB_COLORS). */
    DIB_RGB_COLORS : u32 : 0
    /** PatBlt's operation that makes the rectangle black (BLACKNESS). */
    BLACKNESS : u32 : 0x00000042

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/winmsg/about-messages-and-message-queues
    WM_MOVE          : u32 : 0x0003
    WM_SIZE          : u32 : 0x0005
    WM_SETTINGCHANGE : u32 : 0x001A
    WM_MOUSEACTIVATE : u32 : 0x0021
    WM_DISPLAYCHANGE : u32 : 0x007E
    WM_NCHITTEST     : u32 : 0x0084
    /** WM_SETTINGCHANGE's w when a display's work area changed (SPI_SETWORKAREA). */
    SPI_SETWORKAREA : usize : 0x002F
    /** WM_MOUSEACTIVATE's answer: don't activate the window, but give it the click (MA_NOACTIVATE). */
    MA_NOACTIVATE : int : 3
    /** WM_NCHITTEST's answer: the window isn't there, so what's under it is hit (HTTRANSPARENT). */
    HTTRANSPARENT  : int : -1
    WM_SETFOCUS    : u32 : 0x0007
    WM_KILLFOCUS   : u32 : 0x0008
    WM_CLOSE       : u32 : 0x0010
    WM_ERASEBKGND  : u32 : 0x0014
    WM_SETCURSOR   : u32 : 0x0020
    WM_NCCREATE    : u32 : 0x0081
    WM_KEYDOWN     : u32 : 0x0100
    WM_KEYUP       : u32 : 0x0101
    WM_CHAR        : u32 : 0x0102
    WM_SYSKEYDOWN  : u32 : 0x0104
    WM_SYSKEYUP    : u32 : 0x0105
    WM_MOUSEMOVE   : u32 : 0x0200
    WM_LBUTTONDOWN : u32 : 0x0201
    WM_LBUTTONUP   : u32 : 0x0202
    WM_RBUTTONDOWN : u32 : 0x0204
    WM_RBUTTONUP   : u32 : 0x0205
    WM_MBUTTONDOWN : u32 : 0x0207
    WM_MBUTTONUP   : u32 : 0x0208
    WM_MOUSEWHEEL  : u32 : 0x020A
    WM_XBUTTONDOWN : u32 : 0x020B
    WM_XBUTTONUP   : u32 : 0x020C
    WM_MOUSEHWHEEL : u32 : 0x020E
    WM_MOUSELEAVE  : u32 : 0x02A3
    WM_DPICHANGED  : u32 : 0x02E0
    /** WM_SETCURSOR's hit test, in l's low word, for the drawing area. */
    HTCLIENT : int : 1
    /** TrackMouseEvent's flag for a WM_MOUSELEAVE when the pointer leaves the drawing area. */
    TME_LEAVE : u32 : 0x00000002
    /**
     * A key message's l bit for a key the keyboard sends with an 0xE0 prefix: the right Control and Alt, the keypad's
     * Enter.
     */
    KF_EXTENDED_BIT : int : 0x01000000
    /** A key message's l bit for a key that was down already, so it's repeating. */
    KF_REPEAT_BIT : int : 0x40000000
    /** MapVirtualKeyW's map from a scan code to the virtual key telling left from right (MAPVK_VSC_TO_VK_EX). */
    MAPVK_VSC_TO_VK_EX : u32 : 3
    /** WM_SIZE's w when the window was minimized. */
    SIZE_MINIMIZED : usize : 1
    /** WM_XBUTTONDOWN's high word of w for the first side button; 2 is the second. */
    XBUTTON1 : usize : 1
    /** A wheel's notch, in WM_MOUSEWHEEL's units. */
    WHEEL_DELTA : f32 : 120

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/inputdev/virtual-key-codes
    VK_RETURN   : i32 : 0x0D
    VK_SHIFT    : i32 : 0x10
    VK_CONTROL  : i32 : 0x11
    VK_MENU     : i32 : 0x12
    VK_SNAPSHOT : i32 : 0x2C
    VK_LWIN     : i32 : 0x5B
    VK_RWIN     : i32 : 0x5C
    VK_LSHIFT   : i32 : 0xA0
    VK_RSHIFT   : i32 : 0xA1

    // SPEC: https://learn.microsoft.com/en-us/windows/win32/menurc/about-cursors
    /** The system's cursors, as LoadCursorW's name: each an ID in the low word of a pointer (MAKEINTRESOURCE). */
    IDC_ARROW       : usize : 32512
    IDC_IBEAM       : usize : 32513
    IDC_WAIT        : usize : 32514
    IDC_SIZENWSE    : usize : 32642
    IDC_SIZENESW    : usize : 32643
    IDC_SIZEWE      : usize : 32644
    IDC_SIZENS      : usize : 32645
    IDC_SIZEALL     : usize : 32646
    IDC_NO          : usize : 32648
    IDC_HAND        : usize : 32649
    IDC_APPSTARTING : usize : 32650

    /** Each virtual key's Key, by its code. */
    KEYS_BY_VIRTUAL_KEY :: virtual_keys()

    /** The Key of each punctuation key by its scan code, for the virtual keys a layout gives them, which vary. */
    KEYS_BY_SCAN_CODE :: scan_codes()

    /**
     * Make the table of each virtual key's Key. VK_SHIFT, VK_CONTROL and VK_MENU are the left ones, which
     * translate_key tells from the right; the punctuation keys' VK_OEM_ codes, but for the comma's and the period's,
     * are Unknown, left to KEYS_BY_SCAN_CODE.
     *
     * @return A Key for each of the 256 virtual-key codes, Unknown for those without one.
     */
    virtual_keys :: fn() -> Key[256] {
        keys : Key[256]
        letters :: Key.[
            .A, .B, .C, .D, .E, .F, .G, .H, .I, .J, .K, .L, .M, .N, .O, .P, .Q, .R, .S, .T, .U, .V, .W, .X,
            .Y, .Z
        ]
        for key, i in letters {
            keys[0x41 + i] = key
        }
        digits :: Key.[.Digit0, .Digit1, .Digit2, .Digit3, .Digit4, .Digit5, .Digit6, .Digit7, .Digit8, .Digit9]
        for key, i in digits {
            keys[0x30 + i] = key
        }
        functions :: Key.[.F1, .F2, .F3, .F4, .F5, .F6, .F7, .F8, .F9, .F10, .F11, .F12]
        for key, i in functions {
            keys[0x70 + i] = key
        }
        keys[0x08] = .Backspace
        keys[0x09] = .Tab
        keys[0x0D] = .Enter
        keys[0x1B] = .Escape
        keys[0x20] = .Space
        keys[0x21] = .PageUp
        keys[0x22] = .PageDown
        keys[0x23] = .End
        keys[0x24] = .Home
        keys[0x25] = .Left
        keys[0x26] = .Up
        keys[0x27] = .Right
        keys[0x28] = .Down
        keys[0x2D] = .Insert
        keys[0x2E] = .Delete
        more_functions :: Key.[.F13, .F14, .F15, .F16, .F17, .F18, .F19, .F20, .F21, .F22, .F23, .F24]
        for key, i in more_functions {
            keys[0x7C + i] = key
        }
        keypad :: Key.[
            .Keypad0, .Keypad1, .Keypad2, .Keypad3, .Keypad4, .Keypad5, .Keypad6, .Keypad7, .Keypad8, .Keypad9,
            .KeypadMultiply, .KeypadAdd, .Unknown, .KeypadSubtract, .KeypadDecimal, .KeypadDivide
        ]
        for key, i in keypad {
            keys[0x60 + i] = key
        }
        keys[0x10] = .LeftShift
        keys[0x11] = .LeftControl
        keys[0x12] = .LeftAlt
        keys[0x13] = .Pause
        keys[0x14] = .CapsLock
        keys[0x2C] = .PrintScreen
        keys[0x5B] = .LeftSuper
        keys[0x5C] = .RightSuper
        keys[0x5D] = .Menu
        keys[0x90] = .NumLock
        keys[0x91] = .ScrollLock
        keys[0xA0] = .LeftShift
        keys[0xA1] = .RightShift
        keys[0xA2] = .LeftControl
        keys[0xA3] = .RightControl
        keys[0xA4] = .LeftAlt
        keys[0xA5] = .RightAlt
        // VK_OEM_COMMA and VK_OEM_PERIOD, which every layout gives the keys typing them
        keys[0xBC] = .Comma
        keys[0xBE] = .Period
        return keys
    }

    /**
     * Make the table of each punctuation key's Key by its scan code, set 1's, as a US keyboard has them: the same
     * place on any layout's.
     *
     * @return A Key for each of the 256 scan codes, Unknown for all but the punctuation keys'.
     */
    scan_codes :: fn() -> Key[256] {
        keys : Key[256]
        keys[0x0C] = .Minus
        keys[0x0D] = .Equal
        keys[0x1A] = .LeftBracket
        keys[0x1B] = .RightBracket
        keys[0x27] = .Semicolon
        keys[0x28] = .Apostrophe
        keys[0x29] = .GraveAccent
        keys[0x2B] = .Backslash
        keys[0x33] = .Comma
        keys[0x34] = .Period
        keys[0x35] = .Slash
        keys[0x56] = .IntlBackslash
        return keys
    }

    /**
     * Give a key message's Key: by its virtual key, the left or right one of a modifier told by its scan code or
     * extended bit; the punctuation keys without a virtual key of their own by their scan code. A pure function of
     * its parameters, so it's tested without a keyboard.
     *
     * @param virtual_key The virtual-key code, w's low byte; VK_SHIFT already made VK_LSHIFT or VK_RSHIFT by its scan
     *     code, as key_of does, or else it's the left one.
     * @param scan_code The key's scan code, l's bits 16 to 23.
     * @param extended Whether l's bit 24 is set, as it is for the right Control and Alt, and the keypad's Enter.
     * @return Its Key, Unknown for one without a name.
     */
    translate_key :: fn(virtual_key : u8, scan_code : u8, extended : bool) -> Key {
        code :: cast[i32](virtual_key)
        if code == VK_RETURN && extended {
            return .KeypadEnter
        }
        if code == VK_CONTROL && extended {
            return .RightControl
        }
        if code == VK_MENU && extended {
            return .RightAlt
        }
        by_virtual_key :: KEYS_BY_VIRTUAL_KEY[virtual_key]
        if by_virtual_key != .Unknown {
            return by_virtual_key
        }
        // The extended keys sharing a punctuation key's scan code (0xE0 0x35 is the keypad's /) have virtual keys
        if extended {
            return .Unknown
        }
        return KEYS_BY_SCAN_CODE[scan_code]
    }

    /**
     * Open the native window for a Window: register the class if it isn't, make the window at the size asked for at
     * its display's scale, and show it.
     *
     * @param window The Window, whose native handle, size and scale are set; the window procedure keeps it.
     * @param options How it's opened.
     * @return Why it couldn't open; None once it's open.
     */
    system_open :: fn(window #escaping : ptr[mut Window], options : Options) -> WindowError? {
        // Sizes in the display's own pixels; it fails, harmlessly, once it's set for the process
        _ = SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)
        instance :: GetModuleHandleW(null)
        class := WindowClass.{
            size = cast[u32](size_of(WindowClass)),
            style = CS_OWNDC,
            procedure = window_procedure,
            instance = instance,
            cursor = LoadCursorW(null, IDC_ARROW),
            class_name = &CLASS_NAME[0],
        }
        if RegisterClassExW(&class) == 0 {
            code :: GetLastError()
            if code != ERROR_CLASS_ALREADY_EXISTS {
                return .System(code)
            }
        }
        title :: utf16_of(options.title)
        if title.count == 0 {
            return .OutOfMemory
        }
        defer runtime.free_array(title, context.allocator)
        window.resizable = options.resizable
        window.style = unowned(options.style)
        // Its own moves while it opens aren't news
        window.moving = true
        styles :: win32_styles(options.resizable, options.style)
        place := Point.{x = CW_USEDEFAULT, y = CW_USEDEFAULT}
        match options.position {
            case Some(asked) => place = asked
            case None => {}
        }
        handle :: CreateWindowExW(
            styles.extended,
            &CLASS_NAME[0],
            &title[0],
            styles.style,
            place.x,
            place.y,
            cast[i32](options.width),
            cast[i32](options.height),
            owner_handle(options.style.owner),
            null,
            instance,
            window
        )
        if handle == null {
            window.moving = false
            return .System(GetLastError())
        }
        window.native = .Win32(Win32Handle.{instance = instance, window = handle})
        dpi :: GetDpiForWindow(handle)
        window.scale = cast[f32](dpi) / BASE_DPI
        // The frame around a drawing area of the size asked for, at the display's scale, and where it was asked to be
        origin :: match options.position {
            case Some(asked) => asked
            case None => Point.{}
        }
        frame := Rect.{
            left = origin.x,
            top = origin.y,
            right = origin.x + cast[i32](cast[f32](options.width) * window.scale),
            bottom = origin.y + cast[i32](cast[f32](options.height) * window.scale),
        }
        _ = AdjustWindowRectExForDpi(&frame, styles.style, 0, styles.extended, dpi)
        unmoved :: if options.position is_some { cast[u32](0) } else { SWP_NOMOVE }
        _ = SetWindowPos(
            handle,
            null,
            frame.left,
            frame.top,
            frame.right - frame.left,
            frame.bottom - frame.top,
            unmoved | SWP_NOZORDER | SWP_NOACTIVATE
        )
        window.size = client_size(handle)
        window.position = client_origin(handle)
        // What creating it and sizing it sent isn't news: the size is known
        runtime.array_reset(&window.events)
        window.returned = 0
        window.moving = false
        if options.visible {
            system_show(window, options.focus_on_show)
        }
        return null
    }

    /** A window's Win32 styles, as CreateWindowExW and GWL_STYLE and GWL_EXSTYLE take them. */
    Win32Styles :: struct {
        /** WS_ flags. */
        style : u32,
        /** WS_EX_ flags. */
        extended : u32,
    }

    /**
     * Give the Win32 styles for a Style: a title bar and border, or none (WS_POPUP); on the taskbar (WS_EX_APPWINDOW,
     * so even an owned window is), or not (WS_EX_TOOLWINDOW); topmost or not. focus_on_click and pass_through are the
     * window procedure's, and the owner CreateWindowExW's parent.
     *
     * @param resizable Whether a decorated window has a sizing border and a maximize button.
     * @param style The style.
     * @return The styles, without WS_VISIBLE and the other state flags Windows keeps.
     */
    win32_styles :: fn(resizable : bool, style : Style) -> Win32Styles {
        decorated :: if resizable { WS_OVERLAPPEDWINDOW } else { WS_FIXED }
        made := Win32Styles.{
            style = if style.decorated { decorated } else { WS_POPUP },
            extended = if style.taskbar { WS_EX_APPWINDOW } else { WS_EX_TOOLWINDOW },
        }
        if style.topmost {
            made.extended |= WS_EX_TOPMOST
        }
        return made
    }

    /**
     * Give a Window's native window.
     *
     * @param window The Window.
     * @return Its HWND; null when it has none.
     */
    handle_of :: fn(window : ptr[Window]) -> rawptr {
        match window.native {
            case Win32(handles) => return handles.window
            case _ => return null
        }
    }

    /**
     * Give an owner's native window, as CreateWindowExW's parent and GWLP_HWNDPARENT take it.
     *
     * @param owner The owner, or None.
     * @return Its HWND; null for None.
     */
    owner_handle :: fn(owner : ptr[Window]?) -> rawptr {
        match owner {
            case Some(found) => return handle_of(found)
            case None => return null
        }
    }

    /**
     * Convert text to UTF-16 with a terminator, from the context's allocator, which the caller frees it to.
     *
     * @param text UTF-8, only read; what isn't becomes U+FFFD.
     * @return The units, the terminator last; empty, with no memory, when there wasn't the memory.
     */
    utf16_of :: fn(text : string) -> u16[] {
        units, error :: runtime.new_array(u16, text.count + 1, context.allocator)
        if error != null || units.count == 0 {
            none : u16[]
            return none
        }
        converted :: runtime.utf8_to_utf16(text, units)
        if converted < units.count {
            units[converted] = 0
        }
        return units
    }

    /**
     * Convert UTF-16 to a new string.
     *
     * @param units The units, without a terminator; what isn't UTF-16 becomes U+FFFD.
     * @param allocator Where the string comes from.
     * @return UTF-8, "" with no memory for no units; None when there wasn't the memory.
     */
    text_of_utf16 :: fn(units : u16[], allocator : runtime.Allocator) -> string? {
        nowhere : mut u8[]
        length :: runtime.utf16_to_utf8(units, nowhere)
        if length == 0 {
            return ""
        }
        bytes, error :: runtime.new_array(u8, length, allocator)
        if error != null {
            return null
        }
        _ = runtime.utf16_to_utf8(units, bytes)
        return string_of_bytes(bytes)
    }

    /**
     * Give where a window's drawing area's top left is on the desktop.
     *
     * @param handle The window.
     * @return Its place in the desktop's pixels; (0, 0) when Windows won't say.
     */
    client_origin :: fn(handle : rawptr) -> Point {
        origin := Point.{}
        if ClientToScreen(handle, &origin) == 0 {
            return Point.{}
        }
        return origin
    }

    /**
     * Give a frame's rectangle around a drawing area, for a window's styles at its display's scale.
     *
     * @param handle The window, whose styles and scale are read.
     * @param origin The drawing area's top left, in the desktop's pixels.
     * @param size The drawing area's size in pixels.
     * @return The frame's rectangle, in the desktop's pixels.
     */
    frame_around :: fn(handle : rawptr, origin : Point, size : Size) -> Rect {
        frame := Rect.{
            left = origin.x,
            top = origin.y,
            right = origin.x + cast[i32](size.width),
            bottom = origin.y + cast[i32](size.height),
        }
        style :: cast[u32](GetWindowLongPtrW(handle, GWL_STYLE))
        extended :: cast[u32](GetWindowLongPtrW(handle, GWL_EXSTYLE))
        _ = AdjustWindowRectExForDpi(&frame, style, 0, extended, GetDpiForWindow(handle))
        return frame
    }

    /**
     * Destroy a Window's native window, after which its procedure no longer finds the Window.
     *
     * @param window The Window.
     */
    system_close :: fn(window : ptr[mut Window]) {
        match window.native {
            case Win32(handles) => {
                _ = SetWindowLongPtrW(handles.window, GWLP_USERDATA, 0)
                _ = DestroyWindow(handles.window)
            }
            case _ => {}
        }
        window.native = .None
    }

    /**
     * Handle every message waiting in the thread's queue, which adds their events to their windows'; then give the
     * KeyUps Windows didn't send for the window's Shift and Windows keys found up.
     *
     * @param window The window being read; the thread's other windows' messages are handled too.
     */
    system_pump :: fn(window : ptr[mut Window]) {
        queued : Message
        loop {
            _ = TranslateMessage(&queued)
            _ = DispatchMessageW(&queued)
        }
        while PeekMessageW(&queued, null, 0, 0, PM_REMOVE) != 0
        release_unreported(window)
    }

    /** Wait until a message comes to the thread's queue. */
    system_wait :: fn() {
        _ = WaitMessage()
    }

    /**
     * Draw pixels into a window's drawing area through its own device context, which CS_OWNDC gives it: the rows as a
     * top-down 32-bit bitmap as wide as the stride, of which width columns are drawn, and what's right of and below
     * them made black.
     *
     * @param window The Window; with no native window, nothing's drawn.
     * @param pixels At least stride × height bytes, as present checked.
     * @param width Columns drawn, 1 to 2³¹ - 1.
     * @param height Rows drawn, 1 to 2³¹ - 1.
     * @param stride Bytes from a row to the next, a multiple of 4, at least width × 4.
     * @return Whether every row was drawn.
     */
    system_present :: fn(window : ptr[mut Window], pixels : u8[], width : u32, height : u32, stride : usize) -> bool {
        handle : rawptr = null
        match window.native {
            case Win32(handles) => handle = handles.window
            case _ => return false
        }
        dc :: GetDC(handle)
        if dc == null {
            return false
        }
        defer _ = ReleaseDC(handle, dc)
        info := BitmapInfoHeader.{
            size = cast[u32](size_of(BitmapInfoHeader)),
            width = cast[i32](stride / 4),
            height = -cast[i32](height),
            planes = 1,
            bit_count = 32,
            compression = BI_RGB,
        }
        drawn :: SetDIBitsToDevice(
            dc,
            0,
            0,
            width,
            height,
            0,
            0,
            0,
            height,
            cast[rawptr](pixels.data),
            &info,
            DIB_RGB_COLORS
        )
        area :: client_size(handle)
        if area.width > width {
            _ = PatBlt(dc, cast[i32](width), 0, cast[i32](area.width - width), cast[i32](area.height), BLACKNESS)
        }
        if area.height > height {
            _ = PatBlt(
                dc,
                0,
                cast[i32](height),
                cast[i32](min(width, area.width)),
                cast[i32](area.height - height),
                BLACKNESS
            )
        }
        return drawn == cast[i32](height)
    }

    /**
     * Give a window's drawing area's size.
     *
     * @param handle The window.
     * @return Its size in pixels.
     */
    client_size :: fn(handle : rawptr) -> Size {
        area : Rect
        _ = GetClientRect(handle, &area)
        return Size.{width = cast[u32](area.right - area.left), height = cast[u32](area.bottom - area.top)}
    }

    /**
     * The window procedure: turn a message into the Window's events, or leave it to DefWindowProcW.
     *
     * @param handle The window it's for.
     * @param message Which message.
     * @param w Its first parameter, WPARAM.
     * @param l Its second, LPARAM.
     * @return What the message expects back.
     */
    window_procedure #calling_convention(.c) :: fn(handle : rawptr, message : u32, w : usize, l : int) -> int {
        if message == WM_NCCREATE {
            // CreateWindowExW's parameter, the Window, kept where later messages find it
            created :: cast[ptr[CreateStruct]](cast[rawptr](l))
            _ = SetWindowLongPtrW(handle, GWLP_USERDATA, cast[int](created.create_parameter))
            return DefWindowProcW(handle, message, w, l)
        }
        found :: GetWindowLongPtrW(handle, GWLP_USERDATA)
        if found == 0 {
            return DefWindowProcW(handle, message, w, l)
        }
        window :: cast[ptr[mut Window]](cast[rawptr](found))
        handled :: handle_message(window, handle, message, w, l)
        match handled {
            case Some(result) => return result
            case None => return DefWindowProcW(handle, message, w, l)
        }
    }

    /**
     * Turn a message into a Window's events.
     *
     * @param window The Window.
     * @param handle Its native window.
     * @param message Which message.
     * @param w Its first parameter.
     * @param l Its second.
     * @return What the message expects back, once it's handled; None to leave it to DefWindowProcW too.
     */
    handle_message :: fn(window : ptr[mut Window], handle : rawptr, message : u32, w : usize, l : int) -> int? {
        if message == WM_CLOSE {
            add_event(window, .CloseRequested)
            return 0
        }
        if message == WM_ERASEBKGND {
            // The program draws all of it, so erasing first would only flicker
            return 1
        }
        if message == WM_SIZE {
            resized(window, w, l)
            return 0
        }
        if message == WM_MOVE {
            moved(window, handle)
            return 0
        }
        if message == WM_SETFOCUS {
            window.focused = true
            add_event(window, .FocusGained)
            return 0
        }
        if message == WM_KILLFOCUS {
            // Keys held are let go of without a KeyUp, as FocusLost says, so none's given for them later
            window.modifiers_held = 0
            window.focused = false
            add_event(window, .FocusLost)
            return 0
        }
        if message == WM_MOUSEACTIVATE && !window.style.focus_on_click {
            return MA_NOACTIVATE
        }
        if message == WM_NCHITTEST && window.style.pass_through {
            return HTTRANSPARENT
        }
        if message == WM_DISPLAYCHANGE || (message == WM_SETTINGCHANGE && w == SPI_SETWORKAREA) {
            add_event(window, .DisplaysChanged)
            return null
        }
        if message == WM_KEYDOWN || message == WM_SYSKEYDOWN {
            key :: key_of(w, l)
            window.modifiers_held |= unreported_bit(key)
            add_event(
                window,
                .KeyDown(KeyPress.{key = key, repeat = (l & KF_REPEAT_BIT) != 0, modifiers = modifiers_held()})
            )
            // Alt's keys go on to DefWindowProcW too, which closes the window on Alt+F4
            return if message == WM_KEYDOWN { 0 } else { null }
        }
        if message == WM_KEYUP || message == WM_SYSKEYUP {
            key :: key_of(w, l)
            window.modifiers_held &= ~unreported_bit(key)
            if key == .PrintScreen {
                // Windows sends Print Screen's going up alone
                add_event(window, .KeyDown(KeyPress.{key = key, modifiers = modifiers_held()}))
            }
            add_event(window, .KeyUp(key))
            return if message == WM_KEYUP { 0 } else { null }
        }
        if message == WM_CHAR {
            typed(window, cast[u16](w & 0xFFFF))
            return 0
        }
        if message == WM_MOUSEMOVE {
            if !window.pointer_inside {
                // Asked for each time it comes in: Windows forgets once it's sent the WM_MOUSELEAVE
                track := TrackMouse.{size = cast[u32](size_of(TrackMouse)), flags = TME_LEAVE, window = handle}
                _ = TrackMouseEvent(&track)
                window.pointer_inside = true
            }
            add_event(window, .PointerMoved(point_of(l)))
            return 0
        }
        if message == WM_MOUSELEAVE {
            window.pointer_inside = false
            add_event(window, .PointerLeft)
            return 0
        }
        if message == WM_SETCURSOR && (l & 0xFFFF) == HTCLIENT {
            // Over the drawing area the shape is the program's, rather than the class's arrow DefWindowProcW sets
            show_pointer_shape(window.pointer_shape)
            return 1
        }
        if message == WM_MOUSEWHEEL {
            add_event(window, .Wheel(notches_of(w)))
            return 0
        }
        if message == WM_MOUSEHWHEEL {
            add_event(window, .HorizontalWheel(notches_of(w)))
            return 0
        }
        if message == WM_DPICHANGED {
            rescaled(window, handle, w, l)
            return 0
        }
        return button_message(window, handle, message, w)
    }

    /**
     * Turn a button's message into a Window's events, capturing the pointer while any button's held, so its moves and
     * the button's coming up still come when it's dragged outside.
     *
     * @param window The Window.
     * @param handle Its native window.
     * @param message Which message.
     * @param w Its first parameter, which says which side button.
     * @return 0 for a button's message; None for any other.
     */
    button_message :: fn(window : ptr[mut Window], handle : rawptr, message : u32, w : usize) -> int? {
        side :: if ((w >> 16) & 0xFFFF) == XBUTTON1 { Button.Back } else { Button.Forward }
        down : Button? = null
        up : Button? = null
        if message == WM_LBUTTONDOWN {
            down = .Left
        }
        else if message == WM_RBUTTONDOWN {
            down = .Right
        }
        else if message == WM_MBUTTONDOWN {
            down = .Middle
        }
        else if message == WM_XBUTTONDOWN {
            down = side
        }
        else if message == WM_LBUTTONUP {
            up = .Left
        }
        else if message == WM_RBUTTONUP {
            up = .Right
        }
        else if message == WM_MBUTTONUP {
            up = .Middle
        }
        else if message == WM_XBUTTONUP {
            up = side
        }
        match down {
            case Some(button) => {
                if window.buttons_held == 0 {
                    _ = SetCapture(handle)
                }
                window.buttons_held |= button_bit(button)
                add_event(window, .ButtonDown(button))
                // WM_XBUTTONDOWN wants TRUE back, the others 0
                return if message == WM_XBUTTONDOWN { 1 } else { 0 }
            }
            case None => {}
        }
        match up {
            case Some(button) => {
                window.buttons_held &= ~button_bit(button)
                if window.buttons_held == 0 {
                    _ = ReleaseCapture()
                }
                add_event(window, .ButtonUp(button))
                return if message == WM_XBUTTONUP { 1 } else { 0 }
            }
            case None => return null
        }
    }

    /**
     * Handle WM_SIZE: Minimized, Restored, or Resized when the size changed.
     *
     * @param window The Window.
     * @param w How it was sized, SIZE_MINIMIZED for minimized.
     * @param l The new size, its width in the low word and its height in the high.
     */
    resized :: fn(window : ptr[mut Window], w : usize, l : int) {
        if w == SIZE_MINIMIZED {
            if !window.minimized {
                window.minimized = true
                add_event(window, .Minimized)
            }
            return void
        }
        if window.minimized {
            window.minimized = false
            add_event(window, .Restored)
        }
        size :: Size.{width = cast[u32](l & 0xFFFF), height = cast[u32]((l >> 16) & 0xFFFF)}
        if size.width != 0
            && size.height != 0
            && (size.width != window.size.width || size.height != window.size.height) {
            window.size = size
            add_event(window, .Resized(size))
        }
    }

    /**
     * Handle WM_DPICHANGED: move to the rectangle Windows suggests for the new scale, and say the scale changed.
     *
     * @param window The Window.
     * @param handle Its native window.
     * @param w The new pixels per inch, in its high word (and low, the same).
     * @param l The suggested rectangle, a pointer to a RECT.
     */
    rescaled :: fn(window : ptr[mut Window], handle : rawptr, w : usize, l : int) {
        window.scale = cast[f32]((w >> 16) & 0xFFFF) / BASE_DPI
        add_event(window, .ScaleChanged(window.scale))
        suggested :: cast[ptr[Rect]](cast[rawptr](l))
        _ = SetWindowPos(
            handle,
            null,
            suggested.left,
            suggested.top,
            suggested.right - suggested.left,
            suggested.bottom - suggested.top,
            SWP_NOZORDER | SWP_NOACTIVATE
        )
        // A display's own scale may be what changed
        add_event(window, .DisplaysChanged)
    }

    /**
     * Handle WM_MOVE: keep where the drawing area is, and say it Moved when it did and the program didn't move it
     * itself. A minimized window's place is Windows' parking spot for it, not where it is, so it's passed over.
     *
     * @param window The Window.
     * @param handle Its native window.
     */
    moved :: fn(window : ptr[mut Window], handle : rawptr) {
        if IsIconic(handle) != 0 {
            return void
        }
        place :: client_origin(handle)
        if place.x == window.position.x && place.y == window.position.y {
            return void
        }
        window.position = place
        if !window.moving {
            add_event(window, .Moved(place))
        }
    }

    /**
     * Give where a Window's drawing area is on the desktop: where it is now, or where it was before it was minimized.
     *
     * @param window The Window.
     * @return Its top left, in the desktop's pixels.
     */
    system_screen_position :: fn(window : ptr[Window]) -> Point {
        handle :: handle_of(window)
        if handle == null || IsIconic(handle) != 0 {
            return window.position
        }
        return client_origin(handle)
    }

    /**
     * Move a Window's frame so its drawing area's top left is at a place, without a Moved for it.
     *
     * @param window The Window.
     * @param point Where, in the desktop's pixels.
     */
    system_set_screen_position :: fn(window : ptr[mut Window], point : Point) {
        handle :: handle_of(window)
        if handle == null {
            return void
        }
        frame :: frame_around(handle, point, Size.{})
        was_moving :: window.moving
        window.moving = true
        _ = SetWindowPos(handle, null, frame.left, frame.top, 0, 0, SWP_NOZORDER | SWP_NOSIZE | SWP_NOACTIVATE)
        window.moving = was_moving
    }

    /**
     * Resize a Window's frame around a drawing area of a size, keeping the frame's top left, and so the drawing area's.
     *
     * @param window The Window.
     * @param size The drawing area's size, at least 1 by 1.
     */
    system_set_size :: fn(window : ptr[mut Window], size : Size) {
        handle :: handle_of(window)
        if handle == null {
            return void
        }
        frame :: frame_around(handle, Point.{}, size)
        was_moving :: window.moving
        window.moving = true
        _ = SetWindowPos(
            handle,
            null,
            0,
            0,
            frame.right - frame.left,
            frame.bottom - frame.top,
            SWP_NOZORDER | SWP_NOMOVE | SWP_NOACTIVATE
        )
        window.moving = was_moving
    }

    /**
     * Set a Window's title.
     *
     * @param window The Window.
     * @param title UTF-8; when there's no memory to convert it, the title stays as it was.
     */
    system_set_title :: fn(window : ptr[mut Window], title : string) {
        handle :: handle_of(window)
        if handle == null {
            return void
        }
        units :: utf16_of(title)
        if units.count == 0 {
            return void
        }
        _ = SetWindowTextW(handle, &units[0])
        runtime.free_array(units, context.allocator)
    }

    /**
     * Change a Window's Win32 styles and owner to a Style's, keeping Windows' own state flags (shown, minimized,
     * maximized, disabled) and its alpha's WS_EX_LAYERED, and its drawing area where it is: the frame's sized again
     * around it for the new styles, with SWP_FRAMECHANGED so Windows draws the new frame. Topmost is set
     * through the window's place in the order, as Windows wants; going on or off the taskbar hides a shown window
     * for a moment, as the taskbar only looks again then, and gives it the keys back if it had them.
     *
     * @param window The Window, whose style is still the old one.
     * @param style The new style.
     */
    system_set_style :: fn(window : ptr[mut Window], style : Style) {
        handle :: handle_of(window)
        if handle == null {
            return void
        }
        was_moving :: window.moving
        window.moving = true
        defer window.moving = was_moving
        owner :: owner_handle(style.owner)
        if owner != cast[rawptr](GetWindowLongPtrW(handle, GWLP_HWNDPARENT)) {
            _ = SetWindowLongPtrW(handle, GWLP_HWNDPARENT, cast[int](owner))
        }
        origin :: system_screen_position(window)
        size :: client_size(handle)
        old_style :: cast[u32](GetWindowLongPtrW(handle, GWL_STYLE))
        old_extended :: cast[u32](GetWindowLongPtrW(handle, GWL_EXSTYLE))
        styles :: win32_styles(window.resizable, style)
        kept :: old_style & (WS_VISIBLE | WS_MINIMIZE | WS_MAXIMIZE | WS_DISABLED)
        new_style :: styles.style | kept
        new_extended :: (styles.extended & ~WS_EX_TOPMOST) | (old_extended & (WS_EX_LAYERED | WS_EX_TOPMOST))
        reshow :: (kept & WS_VISIBLE) != 0 && style.taskbar != window.style.taskbar
        had_focus :: window.focused
        if reshow {
            _ = ShowWindow(handle, SW_HIDE)
        }
        _ = SetWindowLongPtrW(handle, GWL_STYLE, cast[int](new_style))
        _ = SetWindowLongPtrW(handle, GWL_EXSTYLE, cast[int](new_extended))
        // From what Windows says, since it may have refused to make it topmost before
        topmost_changed :: style.topmost != ((old_extended & WS_EX_TOPMOST) != 0)
        after :: if style.topmost { HWND_TOPMOST } else { HWND_NOTOPMOST }
        order :: if topmost_changed { cast[u32](0) } else { SWP_NOZORDER }
        if (kept & WS_MINIMIZE) != 0 {
            _ = SetWindowPos(
                handle,
                cast[rawptr](after),
                0,
                0,
                0,
                0,
                order | SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED
            )
        }
        else {
            frame :: frame_around(handle, origin, size)
            _ = SetWindowPos(
                handle,
                cast[rawptr](after),
                frame.left,
                frame.top,
                frame.right - frame.left,
                frame.bottom - frame.top,
                order | SWP_NOACTIVATE | SWP_FRAMECHANGED
            )
        }
        if reshow {
            _ = ShowWindow(handle, SW_SHOWNA)
            if had_focus {
                _ = system_focus(window)
            }
        }
    }

    /**
     * Show a Window above the others but the topmost, giving it the keys or not; one already shown stays as it is.
     * Without the keys it's shown by SetWindowPos with SWP_NOOWNERZORDER rather than by ShowWindow, which, even with
     * SW_SHOWNA, can bring its owner to the front too. With them, Windows brings the owner up just below it, as it
     * does whenever an owned window is activated.
     *
     * @param window The Window.
     * @param focus Whether it's activated, and so given the keys.
     */
    system_show :: fn(window : ptr[mut Window], focus : bool) {
        handle :: handle_of(window)
        if handle == null || IsWindowVisible(handle) != 0 {
            return void
        }
        if focus {
            _ = ShowWindow(handle, SW_SHOW)
            return void
        }
        _ = SetWindowPos(
            handle,
            cast[rawptr](HWND_TOP),
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER | SWP_SHOWWINDOW | SWP_NOACTIVATE
        )
    }

    /**
     * Hide a Window.
     *
     * @param window The Window.
     */
    system_hide :: fn(window : ptr[mut Window]) {
        handle :: handle_of(window)
        if handle != null {
            _ = ShowWindow(handle, SW_HIDE)
        }
    }

    /**
     * Bring a Window to the front and give it the keys, by BringWindowToTop, SetForegroundWindow and SetFocus:
     * Windows lets a program take the foreground only when it's allowed to (the foreground's own, or the one the user
     * last gave input to), and SetFocus is asked only once it has.
     *
     * @param window The Window.
     * @return Whether it's the foreground window, with the keys.
     */
    system_focus :: fn(window : ptr[mut Window]) -> bool {
        handle :: handle_of(window)
        if handle == null || IsWindowVisible(handle) == 0 {
            return false
        }
        _ = BringWindowToTop(handle)
        if SetForegroundWindow(handle) == 0 {
            return false
        }
        _ = SetFocus(handle)
        return system_is_foreground(window) && window.focused
    }

    /**
     * Tell whether a Window is the foreground window, the one Windows gives the keys to.
     *
     * @param window The Window.
     * @return Whether GetForegroundWindow gives it; false when it has no native window.
     */
    system_is_foreground :: fn(window : ptr[Window]) -> bool {
        handle :: handle_of(window)
        return handle != null && GetForegroundWindow() == handle
    }

    /**
     * Make a Window see-through: a layered window (WS_EX_LAYERED) with its alpha for less than 1, and not layered for
     * 1, so Windows composes an opaque window as it does any other.
     *
     * @param window The Window.
     * @param alpha How opaque, 0 to 1.
     */
    system_set_alpha :: fn(window : ptr[mut Window], alpha : f32) {
        handle :: handle_of(window)
        if handle == null {
            return void
        }
        extended :: cast[u32](GetWindowLongPtrW(handle, GWL_EXSTYLE))
        if alpha < 1 {
            _ = SetWindowLongPtrW(handle, GWL_EXSTYLE, cast[int](extended | WS_EX_LAYERED))
            _ = SetLayeredWindowAttributes(handle, 0, cast[u8](alpha * 255 + 0.5), LWA_ALPHA)
        }
        else {
            _ = SetWindowLongPtrW(handle, GWL_EXSTYLE, cast[int](extended & ~WS_EX_LAYERED))
        }
    }

    /**
     * Open the clipboard, trying again for a moment while another program has it.
     *
     * @return Whether it's open, for CloseClipboard.
     */
    open_clipboard :: fn() -> bool {
        for each in 0..<CLIPBOARD_TRIES {
            if OpenClipboard(null) != 0 {
                return true
            }
            Sleep(1)
        }
        return false
    }

    /**
     * Give the clipboard's CF_UNICODETEXT, which Windows makes from the older text formats too.
     *
     * @param allocator Where the text comes from.
     * @return The text up to its terminator, as UTF-8; None when there's none, or no memory for it.
     */
    system_clipboard_text :: fn(allocator : runtime.Allocator) -> string? {
        if !open_clipboard() {
            return null
        }
        defer _ = CloseClipboard()
        memory :: GetClipboardData(CF_UNICODETEXT)
        if memory == null {
            return null
        }
        data :: GlobalLock(memory)
        if data == null {
            return null
        }
        defer _ = GlobalUnlock(memory)
        // Its size too, as another program may have left out the terminator
        units :: view_of(cast[ptr[u16]](data), GlobalSize(memory) / 2)
        length := units.count
        for unit, i in units {
            if unit == 0 {
                length = i
                break
            }
        }
        return text_of_utf16(units[0..<min(length, units.count)], allocator)
    }

    /**
     * Put text on the clipboard as CF_UNICODETEXT, in memory that becomes the system's.
     *
     * @param text The text, UTF-8.
     * @return Whether it's there.
     */
    system_set_clipboard_text :: fn(text : string) -> bool {
        // A UTF-8 byte is at most one UTF-16 unit, and a terminator
        room :: text.count + 1
        memory :: GlobalAlloc(GMEM_MOVEABLE, room * 2)
        if memory == null {
            return false
        }
        data :: GlobalLock(memory)
        if data == null {
            _ = GlobalFree(memory)
            return false
        }
        units :: view_of(cast[ptr[mut u16]](data), room)
        converted :: runtime.utf8_to_utf16(text, units)
        if converted < units.count {
            units[converted] = 0
        }
        _ = GlobalUnlock(memory)
        if !open_clipboard() {
            _ = GlobalFree(memory)
            return false
        }
        defer _ = CloseClipboard()
        if EmptyClipboard() == 0 || SetClipboardData(CF_UNICODETEXT, memory) == null {
            _ = GlobalFree(memory)
            return false
        }
        return true
    }

    /** What list_monitor adds the displays to. */
    MonitorList :: struct {
        /** The displays so far, from the allocator monitors was given. */
        list : Monitor[..],
        /** Whether adding one failed, for want of memory. */
        failed : bool,
    }

    /**
     * Add a display to a MonitorList, as EnumDisplayMonitors calls it for each; one without a scale is left out: some
     * accessibility tools make virtual displays with a DPI of 0.
     *
     * @param monitor The display (HMONITOR).
     * @param dc Unused: null, as no device context was given.
     * @param rect Unused: the display's rectangle, which GetMonitorInfoW gives too.
     * @param data The MonitorList's address.
     * @return 1 to go on, 0 to stop once adding failed.
     */
    list_monitor #calling_convention(.c) :: fn(
        monitor #escaping : rawptr,
        dc : rawptr,
        rect : rawptr,
        data : int
    ) -> i32 {
        _ = dc
        _ = rect
        found :: cast[ptr[mut MonitorList]](cast[rawptr](data))
        info := MonitorInfo.{size = cast[u32](size_of(MonitorInfo))}
        if GetMonitorInfoW(monitor, &info) == 0 {
            return 1
        }
        dpi_x : u32 = 0
        dpi_y : u32 = 0
        if GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dpi_x, &dpi_y) < 0 || dpi_x == 0 {
            return 1
        }
        made :: Monitor.{
            position = Point.{x = info.monitor.left, y = info.monitor.top},
            size = Size.{
                width = cast[u32](info.monitor.right - info.monitor.left),
                height = cast[u32](info.monitor.bottom - info.monitor.top),
            },
            work_position = Point.{x = info.work.left, y = info.work.top},
            work_size = Size.{
                width = cast[u32](info.work.right - info.work.left),
                height = cast[u32](info.work.bottom - info.work.top),
            },
            scale = cast[f32](dpi_x) / BASE_DPI,
            primary = (info.flags & MONITORINFOF_PRIMARY) != 0,
            native = monitor,
        }
        if runtime.array_try_add(&found.list, made) != null {
            found.failed = true
            return 0
        }
        return 1
    }

    /**
     * List the displays through EnumDisplayMonitors, the primary one moved first.
     *
     * @param allocator Where the list comes from.
     * @return The displays; empty, with no memory, when allocating failed.
     */
    system_monitors :: fn(allocator : runtime.Allocator) -> Monitor[..] {
        found : MonitorList
        runtime.resizable(&found.list).allocator = allocator
        _ = EnumDisplayMonitors(null, null, list_monitor, cast[int](cast[usize](cast[rawptr](&found))))
        if found.failed {
            runtime.array_free(&found.list)
            none : Monitor[..]
            return none
        }
        for display, i in found.list {
            if display.primary && i > 0 {
                runtime.array_remove_range(&found.list, i, i + 1)
                runtime.array_insert(&found.list, 0, display)
                break
            }
        }
        return found.list
    }

    /**
     * Give where the pointer is on the desktop.
     *
     * @return Its place, by GetCursorPos; None when that fails.
     */
    system_screen_pointer_position :: fn() -> Point? {
        place := Point.{}
        if GetCursorPos(&place) == 0 {
            return null
        }
        return place
    }

    /**
     * Find the program's window under a place: WindowFromPoint's, which asks this thread's windows' WM_NCHITTEST, so
     * a pass_through one's HTTRANSPARENT sends it on to what's under it; then whether it's this thread's and of this
     * package's class, to find its Window.
     *
     * @param point The place, in the desktop's pixels.
     * @return Its Window; None when the window there isn't one.
     */
    system_window_at :: fn(point : Point) -> ptr[mut Window]? {
        return own_window(WindowFromPoint(point), GetCurrentThreadId())
    }

    /**
     * Find the program's window under a place as a SimulatedPointer has it: walk the top-level windows from the top of
     * the order down (GetTopWindow, GetWindow's GW_HWNDNEXT), hidden ones among them, and give the first that's this
     * thread's Window, not pass_through, minimized or invisible, with its drawing area at screen_position and size
     * holding the place.
     *
     * @param point The place, in the desktop's pixels.
     * @return Its Window; None when none of this thread's holds it, or none does within MOST_WINDOWS_WALKED windows.
     */
    system_simulated_window_at :: fn(point : Point) -> ptr[mut Window]? {
        thread :: GetCurrentThreadId()
        handle := GetTopWindow(null)
        walked := 0
        loop {
            match own_window(handle, thread) {
                case Some(found) => {
                    if takes_simulated_pointer(found, handle, point) {
                        return found
                    }
                }
                case None => {}
            }
            handle = GetWindow(handle, GW_HWNDNEXT)
            walked += 1
        }
        while handle != null && walked < MOST_WINDOWS_WALKED
        return null
    }

    /**
     * Tell whether a Window takes a SimulatedPointer at a place: its drawing area holds it, and it isn't pass_through,
     * minimized, or layered with an alpha of 0.
     *
     * @param window The Window.
     * @param handle Its native window.
     * @param point The place, in the desktop's pixels.
     * @return Whether it does.
     */
    takes_simulated_pointer :: fn(window : ptr[Window], handle : rawptr, point : Point) -> bool {
        if window.style.pass_through || IsIconic(handle) != 0 {
            return false
        }
        extended :: cast[u32](GetWindowLongPtrW(handle, GWL_EXSTYLE))
        if (extended & WS_EX_LAYERED) != 0 {
            key : u32 = 0
            alpha : u8 = 255
            flags : u32 = 0
            if GetLayeredWindowAttributes(handle, &key, &alpha, &flags) != 0 && (flags & LWA_ALPHA) != 0 && alpha == 0 {
                return false
            }
        }
        origin :: system_screen_position(window)
        // In i64, so a window at the desktop's far edge doesn't overflow
        x :: cast[i64](point.x) - cast[i64](origin.x)
        y :: cast[i64](point.y) - cast[i64](origin.y)
        return x >= 0 && y >= 0 && x < cast[i64](window.size.width) && y < cast[i64](window.size.height)
    }

    /**
     * Find the Window of a native window, if it's one of this package's opened by a thread.
     *
     * @param handle The native window; null for none.
     * @param thread The thread's ID, as GetCurrentThreadId gives it.
     * @return Its Window; None when handle is null, another thread's, of another class, or not yet (or no longer) one
     *     with a Window.
     */
    own_window :: fn(handle : rawptr, thread : u32) -> ptr[mut Window]? {
        if handle == null || GetWindowThreadProcessId(handle, null) != thread {
            return null
        }
        name : u16[CLASS_NAME_ROOM]
        length :: GetClassNameW(handle, &name[0], CLASS_NAME_ROOM)
        if length != cast[i32](CLASS_NAME.count - 1) {
            return null
        }
        for unit, i in CLASS_NAME {
            if i < cast[usize](length) && name[i] != unit {
                return null
            }
        }
        found :: GetWindowLongPtrW(handle, GWLP_USERDATA)
        if found == 0 {
            return null
        }
        return cast[ptr[mut Window]](cast[rawptr](found))
    }

    /**
     * Give a key message's Key, VK_SHIFT told left from right by MapVirtualKeyW from its scan code.
     *
     * @param w The message's first parameter: the virtual-key code, in the low byte.
     * @param l Its second: the scan code in bits 16 to 23, and the extended bit, 24.
     * @return Its Key, Unknown for one without a name.
     */
    key_of :: fn(w : usize, l : int) -> Key {
        virtual_key := cast[u8](w & 0xFF)
        scan_code :: cast[u8]((l >> 16) & 0xFF)
        if cast[i32](virtual_key) == VK_SHIFT {
            sided :: MapVirtualKeyW(cast[u32](scan_code), MAPVK_VSC_TO_VK_EX)
            if sided == cast[u32](VK_LSHIFT) || sided == cast[u32](VK_RSHIFT) {
                virtual_key = cast[u8](sided)
            }
        }
        return translate_key(virtual_key, scan_code, (l & KF_EXTENDED_BIT) != 0)
    }

    /**
     * Give a key's bit in Window.modifiers_held: the keys Windows can let go of without a WM_KEYUP, the first Shift
     * let go of while both are held, and a Windows key whose going up a shortcut like Win+V takes.
     *
     * @param key The key.
     * @return Its bit, 1 to 8 for the left and right Shift and Super; 0 for any other key.
     */
    unreported_bit :: fn(key : Key) -> u8 {
        return match key {
            case .LeftShift => 1
            case .RightShift => 2
            case .LeftSuper => 4
            case .RightSuper => 8
            case _ => 0
        }
    }

    /**
     * Give KeyUps for the keys held, as KeyDowns said, that are up as of the last message handled, without a WM_KEYUP
     * having said so.
     *
     * @param window The Window.
     */
    release_unreported :: fn(window : ptr[mut Window]) {
        if window.modifiers_held == 0 {
            return void
        }
        sides :: Key.[.LeftShift, .RightShift, .LeftSuper, .RightSuper]
        virtual_keys :: i32.[VK_LSHIFT, VK_RSHIFT, VK_LWIN, VK_RWIN]
        for key, i in sides {
            bit :: unreported_bit(key)
            if (window.modifiers_held & bit) != 0 && GetKeyState(virtual_keys[i]) >= 0 {
                window.modifiers_held &= ~bit
                add_event(window, .KeyUp(key))
            }
        }
    }

    /**
     * Give a wheel message's turn in notches.
     *
     * @param w The message's first parameter: the turn in its high word, signed, in 120ths of a notch (WHEEL_DELTA).
     * @return The notches, positive away from the user, or to the right.
     */
    notches_of :: fn(w : usize) -> f32 {
        turned :: cast[i16](cast[u16]((w >> 16) & 0xFFFF))
        return cast[f32](turned) / WHEEL_DELTA
    }

    /**
     * Make the pointer a shape, wherever it is: the system's own cursor for it, loaded once and shared, or none.
     *
     * @param shape The shape.
     */
    show_pointer_shape :: fn(shape : PointerShape) {
        id :: match shape {
            case .Arrow => IDC_ARROW
            case .Text => IDC_IBEAM
            case .ResizeAll => IDC_SIZEALL
            case .ResizeNS => IDC_SIZENS
            case .ResizeEW => IDC_SIZEWE
            case .ResizeNESW => IDC_SIZENESW
            case .ResizeNWSE => IDC_SIZENWSE
            case .Hand => IDC_HAND
            case .Wait => IDC_WAIT
            case .Progress => IDC_APPSTARTING
            case .NotAllowed => IDC_NO
            case .Hidden => 0
        }
        _ = SetCursor(if id == 0 { null } else { LoadCursorW(null, id) })
    }

    /**
     * Show a Window's pointer shape now if the pointer's over its drawing area, or captured by it; WM_SETCURSOR
     * shows it whenever it comes back.
     *
     * @param window The Window, with the shape set.
     */
    system_set_pointer_shape :: fn(window : ptr[mut Window]) {
        if window.pointer_inside || window.buttons_held != 0 {
            show_pointer_shape(window.pointer_shape)
        }
    }

    /**
     * Move the pointer to a place in a Window's drawing area.
     *
     * @param window The Window; with no native window, it isn't moved.
     * @param point Where, from the drawing area's top left.
     * @return Whether ClientToScreen and SetCursorPos both did.
     */
    system_set_pointer_position :: fn(window : ptr[mut Window], point : Point) -> bool {
        handle : rawptr = null
        match window.native {
            case Win32(handles) => handle = handles.window
            case _ => return false
        }
        screen := point
        if ClientToScreen(handle, &screen) == 0 {
            return false
        }
        return SetCursorPos(screen.x, screen.y) != 0
    }

    /**
     * Pass the pointer's capture from a Window that has it to another, by SetCapture, which takes it from the first
     * (GetCapture says whether it has it); the buttons it holds become the other's, so their WM_xBUTTONUPs there
     * release the capture, and a button going down in the first captures again.
     *
     * @param from The Window that may have the capture.
     * @param to The Window to have it.
     * @return Whether it was passed: false when from hasn't it, when either has no native window, or they're one.
     */
    system_pass_pointer_capture :: fn(from : ptr[mut Window], to : ptr[mut Window]) -> bool {
        from_handle :: handle_of(from)
        to_handle :: handle_of(to)
        if from == to || from_handle == null || to_handle == null || GetCapture() != from_handle {
            return false
        }
        _ = SetCapture(to_handle)
        to.buttons_held |= from.buttons_held
        from.buttons_held = 0
        return true
    }

    /**
     * Give the modifiers held, as of the message being handled.
     *
     * @return Which are down.
     */
    modifiers_held :: fn() -> Modifiers {
        return Modifiers.{
            shift = GetKeyState(VK_SHIFT) < 0,
            control = GetKeyState(VK_CONTROL) < 0,
            alt = GetKeyState(VK_MENU) < 0,
            super = GetKeyState(VK_LWIN) < 0 || GetKeyState(VK_RWIN) < 0,
        }
    }

    /**
     * Give the pointer's place from a mouse message's l: signed, since it's outside the window, left or above it,
     * while it's captured.
     *
     * @param l The message's second parameter, x in the low word and y in the high.
     * @return The place.
     */
    point_of :: fn(l : int) -> Point {
        return Point.{
            x = cast[i32](cast[i16](cast[u16](l & 0xFFFF))),
            y = cast[i32](cast[i16](cast[u16]((l >> 16) & 0xFFFF))),
        }
    }
}
