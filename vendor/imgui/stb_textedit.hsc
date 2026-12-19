package imgui

/*
 * Ported from Dear ImGui's imstb_textedit.h: stb_textedit.h 1.15 by Sean Barrett, as Dear ImGui modified it, under
 * the license at the end of this file (MIT, Copyright (c) 2017 Sean Barrett, or public domain).
 *
 * It's concrete for Dear ImGui's configuration of it, in imgui_widgets.cpp and imgui_internal.h: the string is an
 * ImGuiInputTextState, a character is a u8, and positions are byte indices into UTF-8 text. The hooks it calls
 * (stb_textedit_stringlen, stb_textedit_getchar, stb_textedit_layoutrow and the rest) and the STB_TEXTEDIT_K_ keys
 * are defined where upstream defines them, with InputText. What Dear ImGui's configuration leaves out (the default
 * word and line movers, STB_TEXTEDIT_KEYTOTEXT, the insert key and the secondary keys) isn't ported.
 */

/*
 * [DEAR IMGUI]
 * This is a slightly modified version of stb_textedit.h 1.15.
 * Those changes would need to be pushed into nothings/stb:
 * - Fix in stb_textedit_discard_redo (see https://github.com/nothings/stb/issues/321)
 * - Added line movement hooks and cursor-side tracking for word-wrapping.
 * - Added name to struct or it may be forward declared in our code.
 * - Added UTF-8 support (see https://github.com/nothings/stb/issues/188 + https://github.com/ocornut/imgui/pull/7925)
 * - Changed STB_TEXTEDIT_INSERTCHARS() to return inserted count (instead of 0/1 bool), allowing partial insertion.
 * Grep for [DEAR IMGUI] to find some changes.
 * - Also renamed macros used or defined outside of IMSTB_TEXTEDIT_IMPLEMENTATION block from STB_TEXTEDIT_* to
 *   IMSTB_TEXTEDIT_*
 */

/*
 * stb_textedit.h - v1.15  - public domain - Sean Barrett
 * Development of this library was sponsored by RAD Game Tools
 *
 * This C header file implements the guts of a multi-line text-editing
 * widget; you implement display, word-wrapping, and low-level string
 * insertion/deletion, and stb_textedit will map user inputs into
 * insertions & deletions, plus updates to the cursor position,
 * selection state, and undo state.
 *
 * It is intended for use in games and other systems that need to build
 * their own custom widgets and which do not have heavy text-editing
 * requirements (this library is not recommended for use for editing large
 * texts, as its performance does not scale and it has limited undo).
 *
 * Non-trivial behaviors are modelled after Windows text controls.
 *
 *
 * LICENSE
 *
 * See end of file for license information.
 *
 *
 * DEPENDENCIES
 *
 * Uses the C runtime function 'memmove', which you can override
 * by defining IMSTB_TEXTEDIT_memmove before the implementation.
 * Uses no other functions. Performs no runtime allocations.
 *
 *
 * VERSION HISTORY
 *
 *   x.xx (2026-11-12) changed STB_TEXTEDIT_INSERTCHARS() to return inserted count (instead of 0/1 bool),
 *                     allowing partial insertion.
 *   x.xx (2026-11-12) add stb_textedit_text(), STB_TEXTEDIT_GETPREVCHARINDEX(), STB_TEXTEDIT_GETNEXTCHARINDEX()
 *                     to facilitate UTF-8 support while preserving byte indices.
 *   1.15 (2026-11-08) various fixes
 *   1.14 (2021-07-11) page up/down, various fixes
 *   1.13 (2019-02-07) fix bug in undo size management
 *   1.12 (2018-01-29) user can change STB_TEXTEDIT_KEYTYPE, fix redo to avoid crash
 *   1.11 (2017-03-03) fix HOME on last line, dragging off single-line textfield
 *   1.10 (2016-10-25) suppress warnings about casting away const with -Wcast-qual
 *   1.9  (2016-08-27) customizable move-by-word
 *   1.8  (2016-04-02) better keyboard handling when mouse button is down
 *   1.7  (2015-09-13) change y range handling in case baseline is non-0
 *   1.6  (2015-04-15) allow STB_TEXTEDIT_memmove
 *   1.5  (2014-09-10) add support for secondary keys for OS X
 *   1.4  (2014-08-17) fix signed/unsigned warnings
 *   1.3  (2014-06-19) fix mouse clicking to round to nearest char boundary
 *   1.2  (2014-05-27) fix some RAD types that had crept into the new code
 *   1.1  (2013-12-15) move-by-word (requires STB_TEXTEDIT_IS_SPACE )
 *   1.0  (2012-07-26) improve documentation, initial public release
 *   0.3  (2012-02-24) bugfixes, single-line mode; insert mode
 *   0.2  (2011-11-28) fixes to undo/redo
 *   0.1  (2010-07-08) initial version
 *
 * ADDITIONAL CONTRIBUTORS
 *
 *   Ulf Winklemann: move-by-word in 1.1
 *   Fabian Giesen: secondary key inputs in 1.5
 *   Martins Mozeiko: STB_TEXTEDIT_memmove in 1.6
 *   Louis Schnellbach: page up/down in 1.14
 *
 *   Bugfixes:
 *      Scott Graham
 *      Daniel Keller
 *      Omar Cornut
 *      Dan Thompson
 *
 * USAGE
 *
 * This file behaves differently depending on what symbols you define
 * before including it.
 *
 *
 * Header-file mode:
 *
 *   If you do not define STB_TEXTEDIT_IMPLEMENTATION before including this,
 *   it will operate in "header file" mode. In this mode, it declares a
 *   single public symbol, STB_TexteditState, which encapsulates the current
 *   state of a text widget (except for the string, which you will store
 *   separately).
 *
 *   To compile in this mode, you must define STB_TEXTEDIT_CHARTYPE to a
 *   primitive type that defines a single character (e.g. char, wchar_t, etc).
 *
 *   To save space or increase undo-ability, you can optionally define the
 *   following things that are used by the undo system:
 *
 *      STB_TEXTEDIT_POSITIONTYPE         small int type encoding a valid cursor position
 *      STB_TEXTEDIT_UNDOSTATECOUNT       the number of undo states to allow
 *      STB_TEXTEDIT_UNDOCHARCOUNT        the number of characters to store in the undo buffer
 *
 *   If you don't define these, they are set to permissive types and
 *   moderate sizes. The undo system does no memory allocations, so
 *   it grows STB_TexteditState by the worst-case storage which is (in bytes):
 *
 *        [4 + 3 * sizeof(STB_TEXTEDIT_POSITIONTYPE)] * STB_TEXTEDIT_UNDOSTATECOUNT
 *      +          sizeof(STB_TEXTEDIT_CHARTYPE)      * STB_TEXTEDIT_UNDOCHARCOUNT
 *
 *
 * Implementation mode:
 *
 *   If you define STB_TEXTEDIT_IMPLEMENTATION before including this, it
 *   will compile the implementation of the text edit widget, depending
 *   on a large number of symbols which must be defined before the include.
 *
 *   The implementation is defined only as static functions. You will then
 *   need to provide your own APIs in the same file which will access the
 *   static functions.
 *
 *   The basic concept is that you provide a "string" object which
 *   behaves like an array of characters. stb_textedit uses indices to
 *   refer to positions in the string, implicitly representing positions
 *   in the displayed textedit. This is true for both plain text and
 *   rich text; even with rich text stb_truetype interacts with your
 *   code as if there was an array of all the displayed characters.
 *
 * Symbols that must be the same in header-file and implementation mode:
 *
 *     STB_TEXTEDIT_CHARTYPE             the character type
 *     STB_TEXTEDIT_POSITIONTYPE         small type that is a valid cursor position
 *     STB_TEXTEDIT_UNDOSTATECOUNT       the number of undo states to allow
 *     STB_TEXTEDIT_UNDOCHARCOUNT        the number of characters to store in the undo buffer
 *
 * Symbols you must define for implementation mode:
 *
 *    STB_TEXTEDIT_STRING               the type of object representing a string being edited,
 *                                      typically this is a wrapper object with other data you need
 *
 *    STB_TEXTEDIT_STRINGLEN(obj)       the length of the string (ideally O(1))
 *    STB_TEXTEDIT_LAYOUTROW(&r,obj,n)  returns the results of laying out a line of characters
 *                                        starting from character #n (see discussion below)
 *    STB_TEXTEDIT_GETWIDTH(obj,n,i)    returns the pixel delta from the xpos of the i'th character
 *                                        to the xpos of the i+1'th char for a line of characters
 *                                        starting at character #n (i.e. accounts for kerning
 *                                        with previous char)
 *    STB_TEXTEDIT_KEYTOTEXT(k)         maps a keyboard input to an insertable character
 *                                        (return type is int, -1 means not valid to insert)
 *                                        (not supported if you want to use UTF-8, see below)
 *    STB_TEXTEDIT_GETCHAR(obj,i)       returns the i'th character of obj, 0-based
 *    STB_TEXTEDIT_NEWLINE              the character returned by _GETCHAR() we recognize
 *                                        as manually wordwrapping for end-of-line positioning
 *
 *    STB_TEXTEDIT_DELETECHARS(obj,i,n)      delete n characters starting at i
 *    STB_TEXTEDIT_INSERTCHARS(obj,i,c*,n)   try to insert n characters at i (pointed to by STB_TEXTEDIT_CHARTYPE*)
 *                                           returns number of characters actually inserted. [DEAR IMGUI]
 *
 *    STB_TEXTEDIT_K_SHIFT       a power of two that is or'd in to a keyboard input to represent the shift key
 *
 *    STB_TEXTEDIT_K_LEFT        keyboard input to move cursor left
 *    STB_TEXTEDIT_K_RIGHT       keyboard input to move cursor right
 *    STB_TEXTEDIT_K_UP          keyboard input to move cursor up
 *    STB_TEXTEDIT_K_DOWN        keyboard input to move cursor down
 *    STB_TEXTEDIT_K_PGUP        keyboard input to move cursor up a page
 *    STB_TEXTEDIT_K_PGDOWN      keyboard input to move cursor down a page
 *    STB_TEXTEDIT_K_LINESTART   keyboard input to move cursor to start of line  // e.g. HOME
 *    STB_TEXTEDIT_K_LINEEND     keyboard input to move cursor to end of line    // e.g. END
 *    STB_TEXTEDIT_K_TEXTSTART   keyboard input to move cursor to start of text  // e.g. ctrl-HOME
 *    STB_TEXTEDIT_K_TEXTEND     keyboard input to move cursor to end of text    // e.g. ctrl-END
 *    STB_TEXTEDIT_K_DELETE      keyboard input to delete selection or character under cursor
 *    STB_TEXTEDIT_K_BACKSPACE   keyboard input to delete selection or character left of cursor
 *    STB_TEXTEDIT_K_UNDO        keyboard input to perform undo
 *    STB_TEXTEDIT_K_REDO        keyboard input to perform redo
 *
 * Optional:
 *    STB_TEXTEDIT_K_INSERT              keyboard input to toggle insert mode
 *    STB_TEXTEDIT_IS_SPACE(ch)          true if character is whitespace (e.g. 'isspace'),
 *                                          required for default WORDLEFT/WORDRIGHT handlers
 *    STB_TEXTEDIT_MOVEWORDLEFT(obj,i)   custom handler for WORDLEFT, returns index to move cursor to
 *    STB_TEXTEDIT_MOVEWORDRIGHT(obj,i)  custom handler for WORDRIGHT, returns index to move cursor to
 *    STB_TEXTEDIT_K_WORDLEFT            keyboard input to move cursor left one word // e.g. ctrl-LEFT
 *    STB_TEXTEDIT_K_WORDRIGHT           keyboard input to move cursor right one word // e.g. ctrl-RIGHT
 *    STB_TEXTEDIT_K_LINESTART2          secondary keyboard input to move cursor to start of line
 *    STB_TEXTEDIT_K_LINEEND2            secondary keyboard input to move cursor to end of line
 *    STB_TEXTEDIT_K_TEXTSTART2          secondary keyboard input to move cursor to start of text
 *    STB_TEXTEDIT_K_TEXTEND2            secondary keyboard input to move cursor to end of text
 *
 * To support UTF-8 while using indices to _bytes_ (instead of indices to _codepoints_):
 *
 *    STB_TEXTEDIT_GETPREVCHARINDEX      returns index of previous character
 *    STB_TEXTEDIT_GETNEXTCHARINDEX      returns index of next character
 *    Call stb_textedit_text() directly to submit text contents.
 *    Do NOT define STB_TEXTEDIT_KEYTOTEXT.
 *
 * Keyboard input must be encoded as a single integer value; e.g. a character code
 * and some bitflags that represent shift states. to simplify the interface, SHIFT must
 * be a bitflag, so we can test the shifted state of cursor movements to allow selection,
 * i.e. (STB_TEXTEDIT_K_RIGHT|STB_TEXTEDIT_K_SHIFT) should be shifted right-arrow.
 *
 * You can encode other things, such as CONTROL or ALT, in additional bits, and
 * then test for their presence in e.g. STB_TEXTEDIT_K_WORDLEFT. For example,
 * my Windows implementations add an additional CONTROL bit, and an additional KEYDOWN
 * bit. Then all of the STB_TEXTEDIT_K_ values bitwise-or in the KEYDOWN bit,
 * and I pass both WM_KEYDOWN and WM_CHAR events to the "key" function in the
 * API below. The control keys will only match WM_KEYDOWN events because of the
 * keydown bit I add, and STB_TEXTEDIT_KEYTOTEXT only tests for the KEYDOWN
 * bit so it only decodes WM_CHAR events.
 *
 * STB_TEXTEDIT_LAYOUTROW returns information about the shape of one displayed
 * row of characters assuming they start on the i'th character--the width and
 * the height and the number of characters consumed. This allows this library
 * to traverse the entire layout incrementally. You need to compute word-wrapping
 * here.
 *
 * Each textfield keeps its own insert mode state, which is not how normal
 * applications work. To keep an app-wide insert mode, update/copy the
 * "insert_mode" field of STB_TexteditState before/after calling API functions.
 *
 * API
 *
 *    void stb_textedit_initialize_state(STB_TexteditState *state, int is_single_line)
 *
 *    void stb_textedit_click(STB_TEXTEDIT_STRING *str, STB_TexteditState *state, float x, float y)
 *    void stb_textedit_drag(STB_TEXTEDIT_STRING *str, STB_TexteditState *state, float x, float y)
 *    int  stb_textedit_cut(STB_TEXTEDIT_STRING *str, STB_TexteditState *state)
 *    int  stb_textedit_paste(STB_TEXTEDIT_STRING *str, STB_TexteditState *state, STB_TEXTEDIT_CHARTYPE *text, int len)
 *    void stb_textedit_char(STB_TEXTEDIT_STRING *str, STB_TexteditState *state, STB_TEXTEDIT_CHARTYPE ch)
 *    void stb_textedit_text(STB_TEXTEDIT_STRING *str, STB_TexteditState *state, STB_TEXTEDIT_CHARTYPE *text,
 *                           int text_len)
 *    void stb_textedit_key(STB_TEXTEDIT_STRING *str, STB_TexteditState *state, STB_TEXEDIT_KEYTYPE key)
 *
 *    Each of these functions potentially updates the string and updates the
 *    state.
 *
 *      initialize_state:
 *          set the textedit state to a known good default state when initially
 *          constructing the textedit.
 *
 *      click:
 *          call this with the mouse x,y on a mouse down; it will update the cursor
 *          and reset the selection start/end to the cursor point. the x,y must
 *          be relative to the text widget, with (0,0) being the top left.
 *
 *      drag:
 *          call this with the mouse x,y on a mouse drag/up; it will update the
 *          cursor and the selection end point
 *
 *      cut:
 *          call this to delete the current selection; returns true if there was
 *          one. you should FIRST copy the current selection to the system paste buffer.
 *          (To copy, just copy the current selection out of the string yourself.)
 *
 *      paste:
 *          call this to paste text at the current cursor point or over the current
 *          selection if there is one.
 *
 *      char:
 *          (optional) call this for character input sent to the textfield. if the
 *          framework you are using supplies you with a character or text event, it
 *          makes sense to use this function.
 *          make sure to set STB_TEXTEDIT_KEYTOTEXT to 0 for any key that generates
 *          a corresponding character or text event.
 *
 *      text:
 *          (optional) call this to directly send text input the textfield, which is
 *          helpful for UTF-8 support, because stb_textedit_key() + STB_TEXTEDIT_KEYTOTEXT()
 *          cannot infer text length.
 *
 *      key:
 *          call this for keyboard inputs sent to the textfield. you can use it
 *          for "key down" events or for "translated" key events. if you need to
 *          do both (as in Win32), or distinguish Unicode characters from control
 *          inputs, set a high bit to distinguish the two; then you can define the
 *          various definitions like STB_TEXTEDIT_K_LEFT have the is-key-event bit
 *          set, and make STB_TEXTEDIT_KEYTOCHAR check that the is-key-event bit is
 *          clear. STB_TEXTEDIT_KEYTYPE defaults to int, but you can #define it to
 *          any other type you want before including.
 *          if the STB_TEXTEDIT_KEYTOTEXT function is defined, selected keys are
 *          transformed into text and stb_textedit_text() is automatically called.
 *
 *
 *   When rendering, you can read the cursor position and selection state from
 *   the STB_TexteditState.
 *
 *
 * Notes:
 *
 * This is designed to be usable in IMGUI, so it allows for the possibility of
 * running in an IMGUI that has NOT cached the multi-line layout. For this
 * reason, it provides an interface that is compatible with computing the
 * layout incrementally--we try to make sure we make as few passes through
 * as possible. (For example, to locate the mouse pointer in the text, we
 * could define functions that return the X and Y positions of characters
 * and binary search Y and then X, but if we're doing dynamic layout this
 * will run the layout algorithm many times, so instead we manually search
 * forward in one pass. Similar logic applies to e.g. up-arrow and
 * down-arrow movement.)
 *
 * If it's run in a widget that *has* cached the layout, then this is less
 * efficient, but it's not horrible on modern computers. But you wouldn't
 * want to edit million-line files with it.
 */

// Header-file mode

/*
 * STB_TexteditState
 *
 * Definition of STB_TexteditState which you should store
 * per-textfield; it includes cursor position, selection state,
 * and undo state.
 */

/** One step of undo or redo: at where, delete delete_length characters, then insert insert_length from char_storage. */
StbUndoRecord :: struct {
    // private data
    where : i32,
    insert_length : i32,
    delete_length : i32,
    /** Where the characters to insert are in StbUndoState.undo_char, or -1 for none. */
    char_storage : i32,
}

/**
 * The undo and redo records, and the characters they insert. Undo records fill undo_rec from the start, up to
 * undo_point, and redo records from the end, down to redo_point; their characters fill undo_char the same way, up to
 * undo_char_point and down to redo_char_point.
 */
StbUndoState :: struct {
    // private data
    undo_rec        : StbUndoRecord[IMSTB_TEXTEDIT_UNDOSTATECOUNT],
    undo_char       : u8[IMSTB_TEXTEDIT_UNDOCHARCOUNT],
    undo_point      : i16,
    redo_point      : i16,
    undo_char_point : i32,
    redo_char_point : i32,
}

/** The state of one text field: cursor, selection and undo. The string is stored separately. */
STB_TexteditState :: struct {
    /*
     * public data
     */

    /** position of the text cursor within the string */
    cursor : i32,

    /** selection start point */
    select_start : i32,
    /**
     * selection start and end point in characters; if equal, no selection.
     * note that start may be less than or greater than end (e.g. when
     * dragging the mouse, start is where the initial click was, and you
     * can drag in either direction)
     */
    select_end : i32,

    /**
     * each textfield keeps its own insert mode state. to keep an app-wide
     * insert mode, copy this value in/out of the app state
     */
    insert_mode : u8,

    /**
     * page size in number of row.
     * this value MUST be set to >0 for pageup or pagedown in multilines documents.
     */
    row_count_per_page : i32,

    /*
     * private data
     */
    /** not implemented yet */
    cursor_at_end_of_line : u8,
    initialized           : u8,
    has_preferred_x       : u8,
    single_line           : u8,
    padding1              : u8,
    padding2              : u8,
    padding3              : u8,
    /** this determines where the cursor up/down tries to seek to along x */
    preferred_x : f32,
    undostate : StbUndoState,
}

/*
 * StbTexteditRow
 *
 * Result of layout query, used by stb_textedit to determine where
 * the text in each row is.
 */

/** result of layout query */
StbTexteditRow :: struct {
    /** starting x location, end x location (allows for align=right, etc) */
    x0 : f32,
    x1 : f32,
    /** position of baseline relative to previous row's baseline */
    baseline_y_delta : f32,
    /** height of row above and below baseline */
    ymin : f32,
    ymax : f32,
    num_chars : i32,
}

// Implementation mode

/**
 * IMSTB_TEXTEDIT_memmove: copies count elements of items, from the index source to the index dest, the two ranges
 * possibly overlapping, as C's memmove does. A count of 0 or less copies nothing. Upstream's takes pointers and a size
 * in bytes; the port's takes element indexes, so the ranges are checked to be inside the buffer.
 */
imstb_textedit_memmove :: fn[T](items : mut T[], dest : i32, source : i32, count : i32) {
    if count <= 0 {
        return void
    }
    // Bounds: the callers move records and characters within the undo buffers, the undo state's invariant
    assert(dest >= 0 && source >= 0, "an undo buffer's elements are moved within it")
    to_start :: cast[usize](dest)
    from_start :: cast[usize](source)
    length :: cast[usize](count)
    // Bounds: as above
    assert(to_start <= items.count && from_start <= items.count, "an undo buffer's elements are moved within it")
    to_tail :: items[to_start..]
    from_tail :: items[from_start..]
    // Bounds: as above
    assert(length <= to_tail.count && length <= from_tail.count, "an undo buffer's elements are moved within it")
    to :: to_tail[..<length]
    from :: from_tail[..<length]
    if to_start < from_start {
        for i in 0..<to.count {
            to[i] = from[i]
        }
    }
    else {
        for i in 0..<to.count #reverse {
            to[i] = from[i]
        }
    }
}

/*
 * IMSTB_TEXTEDIT_GETPREVCHARINDEX and IMSTB_TEXTEDIT_GETNEXTCHARINDEX are Dear ImGui's, for UTF-8:
 * imstb_textedit_getprevcharindex and imstb_textedit_getnextcharindex. Functions must be implemented for UTF-8
 * support with indices to bytes.
 */

/*
 * Mouse input handling
 */

/** traverse the layout to locate the nearest character to a display position */
stb_text_locate_coord :: fn(
    str : ptr[mut ImGuiInputTextState],
    x : f32,
    y : f32,
    out_side_on_line : ptr[mut i32]
) -> i32 {
    r : StbTexteditRow
    n :: stb_textedit_stringlen(str)
    base_y : f32 = 0
    prev_x : f32 = 0
    i : i32 = 0

    r.x0 = 0
    r.x1 = 0
    r.ymin = 0
    r.ymax = 0
    r.num_chars = 0
    out_side_on_line^ = 0

    // search rows to find one that straddles 'y'
    loop {
        stb_textedit_layoutrow(&r, str, i)
        if r.num_chars <= 0 {
            return n
        }

        if i == 0 && y < base_y + r.ymin {
            return 0
        }

        if y < base_y + r.ymax {
            break
        }

        i += r.num_chars
        base_y += r.baseline_y_delta
    }
    while i < n

    // below all text, return 'after' last character
    if i >= n {
        out_side_on_line^ = 1
        return n
    }

    // check if it's before the beginning of the line
    if x < r.x0 {
        return i
    }

    // check if it's before the end of the line
    if x < r.x1 {
        // search characters in row for one that straddles 'x'
        prev_x = r.x0
        with {
            k : i32 = 0
        }
        loop {
            w :: stb_textedit_getwidth(str, i, k)
            if x < prev_x + w {
                out_side_on_line^ = if k == 0 { 0 } else { 1 }
                if x < prev_x + w / 2 {
                    return k + i
                }
                else {
                    return imstb_textedit_getnextcharindex(str, i + k)
                }
            }
            prev_x += w
            k = imstb_textedit_getnextcharindex(str, i + k) - i
        }
        while k < r.num_chars
        // shouldn't happen, but if it does, fall through to end-of-line case
    }

    // if the last character is a newline, return that. otherwise return 'after' the last character
    out_side_on_line^ = 1
    if stb_textedit_getchar(str, i + r.num_chars - 1) == STB_TEXTEDIT_NEWLINE {
        return i + r.num_chars - 1
    }
    else {
        return i + r.num_chars
    }
}

/** API click: on mouse down, move the cursor to the clicked location, and reset the selection */
stb_textedit_click :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState], x : f32, y : f32) {
    /*
     * In single-line mode, just always make y = 0. This lets the drag keep working if the mouse
     * goes off the top or bottom of the text
     */
    side_on_line : i32
    at_y := y
    if state.single_line != 0 {
        r : StbTexteditRow
        stb_textedit_layoutrow(&r, str, 0)
        at_y = r.ymin
    }

    state.cursor = stb_text_locate_coord(str, x, at_y, &side_on_line)
    state.select_start = state.cursor
    state.select_end = state.cursor
    state.has_preferred_x = 0
    str.last_move_direction_lr = cast[i8](if side_on_line != 0 { ImGuiDir.Right } else { ImGuiDir.Left })
}

/** API drag: on mouse drag, move the cursor and selection endpoint to the clicked location */
stb_textedit_drag :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState], x : f32, y : f32) {
    p : i32 = 0
    side_on_line : i32
    at_y := y

    /*
     * In single-line mode, just always make y = 0. This lets the drag keep working if the mouse
     * goes off the top or bottom of the text
     */
    if state.single_line != 0 {
        r : StbTexteditRow
        stb_textedit_layoutrow(&r, str, 0)
        at_y = r.ymin
    }

    if state.select_start == state.select_end {
        state.select_start = state.cursor
    }

    p = stb_text_locate_coord(str, x, at_y, &side_on_line)
    state.select_end = p
    state.cursor = p
    str.last_move_direction_lr = cast[i8](if side_on_line != 0 { ImGuiDir.Right } else { ImGuiDir.Left })
}

/*
 * Keyboard input handling
 */

/** Where a character is laid out, and the rows around it. */
StbFindState :: struct {
    /** position of n'th character */
    x : f32,
    y : f32,
    /** height of line */
    height : f32,
    /** first char of row, and length */
    first_char : i32,
    length : i32,
    /** first char of previous row */
    prev_first : i32,
}

/**
 * find the x/y location of a character, and remember info about the previous row in
 * case we get a move-up event (for page up, we'll have to rescan)
 */
stb_textedit_find_charpos :: fn(
    find : ptr[mut StbFindState],
    str : ptr[mut ImGuiInputTextState],
    n : i32,
    single_line : i32
) {
    r : StbTexteditRow
    prev_start : i32 = 0
    z :: stb_textedit_stringlen(str)
    i : i32 = 0
    first : i32 = 0

    // search rows to find the one that straddles character n
    find.y = 0

    loop {
        stb_textedit_layoutrow(&r, str, i)

        /*
         * Use the regular layout scan for EOF, including an empty final row.
         * [DEAR IMGUI] At a soft-wrap boundary, the cursor side determines the row.
         * A row without a newline is not necessarily the last row when word-wrapping.
         */
        if n <= i + r.num_chars {
            if n < i + r.num_chars || r.num_chars == 0 || single_line != 0 {
                break
            }
            if stb_textedit_getchar(str, i + r.num_chars - 1) != STB_TEXTEDIT_NEWLINE
                && (n == z || str.last_move_direction_lr == cast[i8](ImGuiDir.Right)) {
                break
            }
        }

        prev_start = i
        i += r.num_chars
        find.y += r.baseline_y_delta
    }

    first = i
    find.first_char = first
    find.length = r.num_chars
    find.height = r.ymax - r.ymin
    find.prev_first = prev_start

    // now scan to find xpos
    find.x = r.x0
    i = 0
    loop {
        find.x += stb_textedit_getwidth(str, first, i)
        i = imstb_textedit_getnextcharindex(str, first + i) - first
    }
    while first + i < n
}

/** STB_TEXT_HAS_SELECTION */
stb_text_has_selection :: fn(s : ptr[STB_TexteditState]) -> bool {
    return s.select_start != s.select_end
}

/** make the selection/cursor state valid if client altered the string */
stb_textedit_clamp :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState]) {
    n :: stb_textedit_stringlen(str)
    if stb_text_has_selection(state) {
        if state.select_start > n {
            state.select_start = n
        }
        if state.select_end > n {
            state.select_end = n
        }
        // if clamping forced them to be equal, move the cursor to match
        if state.select_start == state.select_end {
            state.cursor = state.select_start
        }
    }
    if state.cursor > n {
        state.cursor = n
    }
}

/** delete characters while updating undo */
stb_textedit_delete :: fn(
    str : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    where : i32,
    len : i32
) {
    stb_text_makeundo_delete(str, state, where, len)
    stb_textedit_deletechars(str, where, len)
    state.has_preferred_x = 0
}

/** delete the section */
stb_textedit_delete_selection :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState]) {
    stb_textedit_clamp(str, state)
    if stb_text_has_selection(state) {
        if state.select_start < state.select_end {
            stb_textedit_delete(str, state, state.select_start, state.select_end - state.select_start)
            state.cursor = state.select_start
            state.select_end = state.select_start
        }
        else {
            stb_textedit_delete(str, state, state.select_end, state.select_start - state.select_end)
            state.cursor = state.select_end
            state.select_start = state.select_end
        }
        state.has_preferred_x = 0
    }
}

/** canoncialize the selection so start <= end */
stb_textedit_sortselection :: fn(state : ptr[mut STB_TexteditState]) {
    if state.select_end < state.select_start {
        temp :: state.select_end
        state.select_end = state.select_start
        state.select_start = temp
    }
}

/** move cursor to first character of selection */
stb_textedit_move_to_first :: fn(state : ptr[mut STB_TexteditState]) {
    if stb_text_has_selection(state) {
        stb_textedit_sortselection(state)
        state.cursor = state.select_start
        state.select_end = state.select_start
        state.has_preferred_x = 0
    }
}

/** move cursor to last character of selection */
stb_textedit_move_to_last :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState]) {
    if stb_text_has_selection(state) {
        stb_textedit_sortselection(state)
        stb_textedit_clamp(str, state)
        state.cursor = state.select_end
        state.select_start = state.select_end
        state.has_preferred_x = 0
    }
}

/*
 * [DEAR IMGUI] Extracted this function so we can more easily add support for word-wrapping.
 * stb_textedit_move_line_start and stb_textedit_move_line_end, the defaults for STB_TEXTEDIT_MOVELINESTART and
 * STB_TEXTEDIT_MOVELINEEND, aren't ported: Dear ImGui defines its own, stb_textedit_movelinestart and
 * stb_textedit_movelineend. Nor are is_word_boundary, stb_textedit_move_to_word_previous and
 * stb_textedit_move_to_word_next, which need STB_TEXTEDIT_IS_SPACE, which Dear ImGui doesn't define: it defines
 * STB_TEXTEDIT_MOVEWORDLEFT and STB_TEXTEDIT_MOVEWORDRIGHT, stb_textedit_movewordleft and stb_textedit_movewordright.
 */

/** update selection and cursor to match each other */
stb_textedit_prep_selection_at_cursor :: fn(state : ptr[mut STB_TexteditState]) {
    if !stb_text_has_selection(state) {
        state.select_start = state.cursor
        state.select_end = state.cursor
    }
    else {
        state.cursor = state.select_end
    }
}

/** API cut: delete selection */
stb_textedit_cut :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState]) -> i32 {
    if stb_text_has_selection(state) {
        stb_textedit_delete_selection(str, state) // implicitly clamps
        state.has_preferred_x = 0
        return 1
    }
    return 0
}

/** API paste: replace existing selection with passed-in text */
stb_textedit_paste_internal :: fn(
    str : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    text : u8[]
) -> i32 {
    // if there's a selection, the paste should delete it
    stb_textedit_clamp(str, state)
    stb_textedit_delete_selection(str, state)
    // try to insert the characters
    len :: stb_textedit_insertchars(str, state.cursor, text)
    if len != 0 {
        stb_text_makeundo_insert(state, state.cursor, len)
        state.cursor += len
        state.has_preferred_x = 0
        return 1
    }
    /*
     * note: paste failure will leave deleted selection, may be restored with an undo (see
     * https://github.com/nothings/stb/issues/734 for details)
     */
    return 0
}

/** API key: process text input */
stb_textedit_text :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState], text : u8[]) {
    // Bounds: upstream reads text[0] whatever text_len is; here it's read only when there's one
    if text.count > 0 && text[0] == STB_TEXTEDIT_NEWLINE && state.single_line != 0 {
        // can't add newline in single-line mode
        return void
    }

    if state.insert_mode != 0 && !stb_text_has_selection(state) && state.cursor < stb_textedit_stringlen(str) {
        stb_text_makeundo_replace(str, state, state.cursor, 1, 1)
        stb_textedit_deletechars(str, state.cursor, 1)
        text_len :: stb_textedit_insertchars(str, state.cursor, text)
        if text_len != 0 {
            state.cursor += text_len
            state.has_preferred_x = 0
        }
    }
    else {
        stb_textedit_delete_selection(str, state) // implicitly clamps
        text_len :: stb_textedit_insertchars(str, state.cursor, text)
        if text_len != 0 {
            stb_text_makeundo_insert(state, state.cursor, text_len)
            state.cursor += text_len
            state.has_preferred_x = 0
        }
    }
}

/** API char: process a character input */
stb_textedit_char :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState], ch : u8) {
    text :: u8.[ch]
    stb_textedit_text(str, state, text)
}

/** API key: process a keyboard input */
stb_textedit_key :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState], key : i32) {
    /*
     * retry: upstream's goto back here is a continue of this loop. Its switch is a chain of ifs, as a switch's cases
     * are literals and enum members, and the keys are constants.
     */
    key := key
    loop {
        // STB_TEXTEDIT_K_INSERT, which toggles insert_mode, isn't defined by Dear ImGui.
        if key == STB_TEXTEDIT_K_UNDO {
            stb_text_undo(str, state)
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_REDO {
            stb_text_redo(str, state)
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_LEFT {
            // if currently there's a selection, move cursor to start of selection
            if stb_text_has_selection(state) {
                stb_textedit_move_to_first(state)
            }
            else if state.cursor > 0 {
                state.cursor = imstb_textedit_getprevcharindex(str, state.cursor)
            }
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_RIGHT {
            // if currently there's a selection, move cursor to end of selection
            if stb_text_has_selection(state) {
                stb_textedit_move_to_last(str, state)
            }
            else {
                state.cursor = imstb_textedit_getnextcharindex(str, state.cursor)
            }
            stb_textedit_clamp(str, state)
            state.has_preferred_x = 0
        }
        else if key == (STB_TEXTEDIT_K_LEFT | STB_TEXTEDIT_K_SHIFT) {
            stb_textedit_clamp(str, state)
            stb_textedit_prep_selection_at_cursor(state)
            // move selection left
            if state.select_end > 0 {
                state.select_end = imstb_textedit_getprevcharindex(str, state.select_end)
            }
            state.cursor = state.select_end
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_WORDLEFT {
            if stb_text_has_selection(state) {
                stb_textedit_move_to_first(state)
            }
            else {
                state.cursor = stb_textedit_movewordleft(str, state.cursor)
                stb_textedit_clamp(str, state)
            }
        }
        else if key == (STB_TEXTEDIT_K_WORDLEFT | STB_TEXTEDIT_K_SHIFT) {
            if !stb_text_has_selection(state) {
                stb_textedit_prep_selection_at_cursor(state)
            }

            state.cursor = stb_textedit_movewordleft(str, state.cursor)
            state.select_end = state.cursor

            stb_textedit_clamp(str, state)
        }
        else if key == STB_TEXTEDIT_K_WORDRIGHT {
            if stb_text_has_selection(state) {
                stb_textedit_move_to_last(str, state)
            }
            else {
                state.cursor = stb_textedit_movewordright(str, state.cursor)
                stb_textedit_clamp(str, state)
            }
        }
        else if key == (STB_TEXTEDIT_K_WORDRIGHT | STB_TEXTEDIT_K_SHIFT) {
            if !stb_text_has_selection(state) {
                stb_textedit_prep_selection_at_cursor(state)
            }

            state.cursor = stb_textedit_movewordright(str, state.cursor)
            state.select_end = state.cursor

            stb_textedit_clamp(str, state)
        }
        else if key == (STB_TEXTEDIT_K_RIGHT | STB_TEXTEDIT_K_SHIFT) {
            stb_textedit_prep_selection_at_cursor(state)
            // move selection right
            state.select_end = imstb_textedit_getnextcharindex(str, state.select_end)
            stb_textedit_clamp(str, state)
            state.cursor = state.select_end
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_DOWN
            || key == (STB_TEXTEDIT_K_DOWN | STB_TEXTEDIT_K_SHIFT)
            || key == STB_TEXTEDIT_K_PGDOWN
            || key == (STB_TEXTEDIT_K_PGDOWN | STB_TEXTEDIT_K_SHIFT) {
            find : StbFindState
            row : StbTexteditRow
            sel :: (key & STB_TEXTEDIT_K_SHIFT) != 0
            is_page :: (key & ~STB_TEXTEDIT_K_SHIFT) == STB_TEXTEDIT_K_PGDOWN
            row_count :: if is_page { state.row_count_per_page } else { 1 }

            if !is_page && state.single_line != 0 {
                // on windows, up&down in single-line behave like left&right
                key = STB_TEXTEDIT_K_RIGHT | (key & STB_TEXTEDIT_K_SHIFT)
                continue
            }

            if sel {
                stb_textedit_prep_selection_at_cursor(state)
            }
            else if stb_text_has_selection(state) {
                stb_textedit_move_to_last(str, state)
            }

            // compute current position of cursor point
            stb_textedit_clamp(str, state)
            stb_textedit_find_charpos(&find, str, state.cursor, cast[i32](state.single_line))

            for j in 0..<row_count {
                goal_x :: if state.has_preferred_x != 0 { state.preferred_x } else { find.x }
                start :: find.first_char + find.length

                if find.length == 0 {
                    break
                }

                /*
                 * [DEAR IMGUI]
                 * going down while being on the last line shouldn't bring us to that line end
                 * if (STB_TEXTEDIT_GETCHAR(str, find.first_char + find.length - 1) != STB_TEXTEDIT_NEWLINE)
                 *    break;
                 */

                // now find character position down a row
                state.cursor = start
                stb_textedit_layoutrow(&row, str, state.cursor)
                x := row.x0
                with {
                    i : i32 = 0
                }
                loop {
                    dx :: stb_textedit_getwidth(str, start, i)
                    next :: imstb_textedit_getnextcharindex(str, state.cursor)
                    if dx == IMSTB_TEXTEDIT_GETWIDTH_NEWLINE {
                        break
                    }
                    x += dx
                    if x > goal_x {
                        break
                    }
                    i += next - state.cursor
                    state.cursor = next
                }
                while i < row.num_chars
                stb_textedit_clamp(str, state)

                if state.cursor == find.first_char + find.length {
                    str.last_move_direction_lr = cast[i8](ImGuiDir.Left)
                }
                state.has_preferred_x = 1
                state.preferred_x = goal_x

                if sel {
                    state.select_end = state.cursor
                }

                // go to next line
                find.first_char = find.first_char + find.length
                find.length = row.num_chars
            }
        }
        else if key == STB_TEXTEDIT_K_UP
            || key == (STB_TEXTEDIT_K_UP | STB_TEXTEDIT_K_SHIFT)
            || key == STB_TEXTEDIT_K_PGUP
            || key == (STB_TEXTEDIT_K_PGUP | STB_TEXTEDIT_K_SHIFT) {
            find : StbFindState
            row : StbTexteditRow
            prev_scan : i32 = 0
            sel :: (key & STB_TEXTEDIT_K_SHIFT) != 0
            is_page :: (key & ~STB_TEXTEDIT_K_SHIFT) == STB_TEXTEDIT_K_PGUP
            row_count :: if is_page { state.row_count_per_page } else { 1 }

            if !is_page && state.single_line != 0 {
                // on windows, up&down become left&right
                key = STB_TEXTEDIT_K_LEFT | (key & STB_TEXTEDIT_K_SHIFT)
                continue
            }

            if sel {
                stb_textedit_prep_selection_at_cursor(state)
            }
            else if stb_text_has_selection(state) {
                stb_textedit_move_to_first(state)
            }

            // compute current position of cursor point
            stb_textedit_clamp(str, state)
            stb_textedit_find_charpos(&find, str, state.cursor, cast[i32](state.single_line))

            for j in 0..<row_count {
                goal_x :: if state.has_preferred_x != 0 { state.preferred_x } else { find.x }

                // if there's no previous row set cursor to start of the line
                if find.prev_first == find.first_char {
                    state.cursor = find.first_char
                    stb_textedit_clamp(str, state)

                    if sel {
                        state.select_end = state.cursor
                    }
                    break
                }

                // now find character position up a row
                state.cursor = find.prev_first
                stb_textedit_layoutrow(&row, str, state.cursor)
                x := row.x0
                with {
                    i : i32 = 0
                }
                loop {
                    dx :: stb_textedit_getwidth(str, find.prev_first, i)
                    next :: imstb_textedit_getnextcharindex(str, state.cursor)
                    if dx == IMSTB_TEXTEDIT_GETWIDTH_NEWLINE {
                        break
                    }
                    x += dx
                    if x > goal_x {
                        break
                    }
                    i += next - state.cursor
                    state.cursor = next
                }
                while i < row.num_chars
                stb_textedit_clamp(str, state)

                if state.cursor == find.first_char {
                    str.last_move_direction_lr = cast[i8](ImGuiDir.Right)
                }
                else if state.cursor == find.prev_first {
                    str.last_move_direction_lr = cast[i8](ImGuiDir.Left)
                }
                state.has_preferred_x = 1
                state.preferred_x = goal_x

                if sel {
                    state.select_end = state.cursor
                }

                /*
                 * go to previous line
                 * (we need to scan previous line the hard way. maybe we could expose this as a new API function?)
                 */
                prev_scan = if find.prev_first > 0 { find.prev_first - 1 } else { 0 }
                loop {
                    prev :: imstb_textedit_getprevcharindex(str, prev_scan)
                    if stb_textedit_getchar(str, prev) == STB_TEXTEDIT_NEWLINE {
                        break
                    }
                    prev_scan = prev
                }
                while prev_scan > 0
                find.first_char = find.prev_first
                find.prev_first = stb_textedit_movelinestart(str, state, prev_scan)
            }
        }
        else if key == STB_TEXTEDIT_K_DELETE || key == (STB_TEXTEDIT_K_DELETE | STB_TEXTEDIT_K_SHIFT) {
            if stb_text_has_selection(state) {
                stb_textedit_delete_selection(str, state)
            }
            else {
                n :: stb_textedit_stringlen(str)
                if state.cursor < n {
                    stb_textedit_delete(
                        str,
                        state,
                        state.cursor,
                        imstb_textedit_getnextcharindex(str, state.cursor) - state.cursor
                    )
                }
            }
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_BACKSPACE || key == (STB_TEXTEDIT_K_BACKSPACE | STB_TEXTEDIT_K_SHIFT) {
            if stb_text_has_selection(state) {
                stb_textedit_delete_selection(str, state)
            }
            else {
                stb_textedit_clamp(str, state)
                if state.cursor > 0 {
                    prev :: imstb_textedit_getprevcharindex(str, state.cursor)
                    stb_textedit_delete(str, state, prev, state.cursor - prev)
                    state.cursor = prev
                }
            }
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_TEXTSTART {
            state.cursor = 0
            state.select_start = 0
            state.select_end = 0
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_TEXTEND {
            state.cursor = stb_textedit_stringlen(str)
            state.select_start = 0
            state.select_end = 0
            state.has_preferred_x = 0
        }
        else if key == (STB_TEXTEDIT_K_TEXTSTART | STB_TEXTEDIT_K_SHIFT) {
            stb_textedit_prep_selection_at_cursor(state)
            state.cursor = 0
            state.select_end = 0
            state.has_preferred_x = 0
        }
        else if key == (STB_TEXTEDIT_K_TEXTEND | STB_TEXTEDIT_K_SHIFT) {
            stb_textedit_prep_selection_at_cursor(state)
            state.cursor = stb_textedit_stringlen(str)
            state.select_end = state.cursor
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_LINESTART {
            stb_textedit_clamp(str, state)
            stb_textedit_move_to_first(state)
            state.cursor = stb_textedit_movelinestart(str, state, state.cursor)
            state.has_preferred_x = 0
        }
        else if key == STB_TEXTEDIT_K_LINEEND {
            stb_textedit_clamp(str, state)
            stb_textedit_move_to_last(str, state)
            state.cursor = stb_textedit_movelineend(str, state, state.cursor)
            state.has_preferred_x = 0
        }
        else if key == (STB_TEXTEDIT_K_LINESTART | STB_TEXTEDIT_K_SHIFT) {
            stb_textedit_clamp(str, state)
            stb_textedit_prep_selection_at_cursor(state)
            state.cursor = stb_textedit_movelinestart(str, state, state.cursor)
            state.select_end = state.cursor
            state.has_preferred_x = 0
        }
        else if key == (STB_TEXTEDIT_K_LINEEND | STB_TEXTEDIT_K_SHIFT) {
            stb_textedit_clamp(str, state)
            stb_textedit_prep_selection_at_cursor(state)
            state.cursor = stb_textedit_movelineend(str, state, state.cursor)
            state.select_end = state.cursor
            state.has_preferred_x = 0
        }
        else {
            /*
             * STB_TEXTEDIT_KEYTOTEXT, which maps a key to a character to insert, isn't defined by Dear ImGui,
             * which sends text through stb_textedit_text: it's not suitable for UTF-8 support with indices to
             * bytes.
             */
        }
        break
    }
}

/*
 * Undo processing
 *
 * @OPTIMIZE: the undo/redo buffer should be circular
 */

stb_textedit_flush_redo :: fn(state : ptr[mut StbUndoState]) {
    state.redo_point = IMSTB_TEXTEDIT_UNDOSTATECOUNT
    state.redo_char_point = IMSTB_TEXTEDIT_UNDOCHARCOUNT
}

/** discard the oldest entry in the undo list */
stb_textedit_discard_undo :: fn(state : ptr[mut StbUndoState]) {
    if state.undo_point > 0 {
        // if the 0th undo state has characters, clean those up
        if state.undo_rec[0].char_storage >= 0 {
            n :: state.undo_rec[0].insert_length
            // delete n characters from all other records
            state.undo_char_point -= n
            imstb_textedit_memmove(state.undo_char, 0, n, state.undo_char_point)
            // Bounds: undo_point is at most UNDOSTATECOUNT, the undo state's invariant
            assert(state.undo_point <= IMSTB_TEXTEDIT_UNDOSTATECOUNT, "undo_point is within undo_rec")
            for i in 0..<state.undo_point {
                if state.undo_rec[i].char_storage >= 0 {
                    state.undo_rec[i].char_storage -= n // @OPTIMIZE: get rid of char_storage and infer it
                }
            }
        }
        state.undo_point -= 1
        imstb_textedit_memmove(state.undo_rec, 0, 1, cast[i32](state.undo_point))
    }
}

/**
 * discard the oldest entry in the redo list--it's bad if this
 * ever happens, but because undo & redo have to store the actual
 * characters in different cases, the redo character buffer can
 * fill up even though the undo buffer didn't
 */
stb_textedit_discard_redo :: fn(state : ptr[mut StbUndoState]) {
    k :: IMSTB_TEXTEDIT_UNDOSTATECOUNT - 1

    if state.redo_point <= k {
        // if the k'th undo state has characters, clean those up
        if state.undo_rec[k].char_storage >= 0 {
            n :: state.undo_rec[k].insert_length
            // move the remaining redo character data to the end of the buffer
            state.redo_char_point += n
            imstb_textedit_memmove(
                state.undo_char,
                state.redo_char_point,
                state.redo_char_point - n,
                IMSTB_TEXTEDIT_UNDOCHARCOUNT - state.redo_char_point
            )
            // Bounds: redo_point is at least 0, the undo state's invariant
            assert(state.redo_point >= 0, "redo_point is within undo_rec")
            // adjust the position of all the other records to account for above memmove
            for i in state.redo_point..<k {
                if state.undo_rec[i].char_storage >= 0 {
                    state.undo_rec[i].char_storage += n
                }
            }
        }
        /*
         * now move all the redo records towards the end of the buffer; the first one is at 'redo_point'
         * [DEAR IMGUI]
         * Upstream asserts that both ends of the move are inside undo_rec before its memmove;
         * imstb_textedit_memmove checks the same.
         */
        move_size :: IMSTB_TEXTEDIT_UNDOSTATECOUNT - cast[i32](state.redo_point) - 1
        imstb_textedit_memmove(state.undo_rec, cast[i32](state.redo_point) + 1, cast[i32](state.redo_point), move_size)

        // now move redo_point to point to the new one
        state.redo_point += 1
    }
}

stb_text_create_undo_record :: fn(state : ptr[mut StbUndoState], numchars : i32) -> ptr[mut StbUndoRecord]? {
    // any time we create a new undo record, we discard redo
    stb_textedit_flush_redo(state)

    /*
     * if we have no free records, we have to make room, by sliding the
     * existing records down
     */
    if state.undo_point == IMSTB_TEXTEDIT_UNDOSTATECOUNT {
        stb_textedit_discard_undo(state)
    }

    // if the characters to store won't possibly fit in the buffer, we can't undo
    if numchars > IMSTB_TEXTEDIT_UNDOCHARCOUNT {
        state.undo_point = 0
        state.undo_char_point = 0
        return null
    }

    // if we don't have enough free characters in the buffer, we have to make room
    loop {
        stb_textedit_discard_undo(state)
    }
    while state.undo_char_point + numchars > IMSTB_TEXTEDIT_UNDOCHARCOUNT

    at :: state.undo_point
    // Bounds: undo_point is below UNDOSTATECOUNT here, as discard_undo made room, which the checks can't follow
    assert(at >= 0 && at < IMSTB_TEXTEDIT_UNDOSTATECOUNT, "a free undo record")
    state.undo_point = at + 1
    return &state.undo_rec[at]
}

/**
 * The characters of an undo record, length of them from storage in undo_char: upstream's &undo_char[storage], with
 * the length it's used with. The port's own, so a record's characters are checked to be in the buffer once.
 */
stb_text_undo_chars :: fn(state : ptr[mut StbUndoState], storage : i32, length : i32) -> mut u8[] {
    // Bounds: a record's characters are inside undo_char, the undo state's invariant
    assert(storage >= 0 && length >= 0, "an undo record's characters are inside undo_char")
    start :: cast[usize](storage)
    count :: cast[usize](length)
    // Bounds: as above
    assert(start <= state.undo_char.count, "an undo record's characters are inside undo_char")
    tail :: state.undo_char[start..]
    // Bounds: as above
    assert(count <= tail.count, "an undo record's characters are inside undo_char")
    return tail[..<count]
}

stb_text_createundo :: fn(
    state : ptr[mut StbUndoState],
    pos : i32,
    insert_len : i32,
    delete_len : i32
) -> ((mut u8[])?) {
    r :: stb_text_create_undo_record(state, insert_len) or_return null

    r.where = pos
    r.insert_length = insert_len
    r.delete_length = delete_len

    if insert_len == 0 {
        r.char_storage = -1
        return null
    }
    else {
        r.char_storage = state.undo_char_point
        state.undo_char_point += insert_len
        return stb_text_undo_chars(state, r.char_storage, insert_len)
    }
}

stb_text_undo :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState]) {
    s :: &state.undostate
    if s.undo_point == 0 {
        return void
    }

    // Bounds: undo_point is from 1 to redo_point, and redo_point at most UNDOSTATECOUNT, the undo state's invariant
    assert(
        s.undo_point > 0 && s.undo_point <= s.redo_point && s.redo_point <= IMSTB_TEXTEDIT_UNDOSTATECOUNT,
        "undo_point and redo_point are within undo_rec"
    )

    // we need to do two things: apply the undo record, and create a redo record
    u := s.undo_rec[s.undo_point - 1]
    r := &s.undo_rec[s.redo_point - 1]
    r.char_storage = -1

    r.insert_length = u.delete_length
    r.delete_length = u.insert_length
    r.where = u.where

    if u.delete_length != 0 {
        /*
         * if the undo record says to delete characters, then the redo record will
         * need to re-insert the characters that get deleted, so we need to store
         * them.
         */

        /*
         * there are three cases:
         *    there's enough room to store the characters
         *    characters stored for *redoing* don't leave room for redo
         *    characters stored for *undoing* don't leave room for redo
         * if the last is true, we have to bail
         */

        if s.undo_char_point + u.delete_length >= IMSTB_TEXTEDIT_UNDOCHARCOUNT {
            // the undo records take up too much character space; there's no space to store the redo characters
            r.insert_length = 0
        }
        else {
            // there's definitely room to store the characters eventually
            loop {
                // should never happen:
                if s.redo_point == IMSTB_TEXTEDIT_UNDOSTATECOUNT {
                    return void
                }
                // there's currently not enough room, so discard a redo record
                stb_textedit_discard_redo(s)
            }
            while s.undo_char_point + u.delete_length > s.redo_char_point
            // Bounds: redo_point is still from 1 to UNDOSTATECOUNT, which the checks can't follow through discard_redo
            assert(s.redo_point > 0 && s.redo_point <= IMSTB_TEXTEDIT_UNDOSTATECOUNT, "redo_point is within undo_rec")
            r = &s.undo_rec[s.redo_point - 1]
            /*
             * Upstream fills in only char_storage here. When discard_redo ran, redo_point moved up one, so r is a
             * record discard_redo copied up, not the one filled in above, and the redo would replay that record's
             * where and lengths with these characters: deleting past the end of the text, or inserting the wrong
             * text. So the port fills it in again.
             */
            r.insert_length = u.delete_length
            r.delete_length = u.insert_length
            r.where = u.where

            r.char_storage = s.redo_char_point - u.delete_length
            s.redo_char_point = s.redo_char_point - u.delete_length

            // now save the characters
            for &c, i in stb_text_undo_chars(s, r.char_storage, u.delete_length) {
                c^ = stb_textedit_getchar(str, u.where + cast[i32](i))
            }
        }

        // now we can carry out the deletion
        stb_textedit_deletechars(str, u.where, u.delete_length)
    }

    // check type of recorded action:
    if u.insert_length != 0 {
        // easy case: was a deletion, so we need to insert n characters
        u.insert_length = stb_textedit_insertchars(
            str,
            u.where,
            stb_text_undo_chars(s, u.char_storage, u.insert_length)
        )
        s.undo_char_point -= u.insert_length
    }

    state.cursor = u.where + u.insert_length
    state.select_start = state.cursor
    state.select_end = state.cursor

    s.undo_point -= 1
    s.redo_point -= 1
}

stb_text_redo :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState]) {
    s :: &state.undostate
    if s.redo_point == IMSTB_TEXTEDIT_UNDOSTATECOUNT {
        return void
    }

    // Bounds: undo_point is from 0 to redo_point, and redo_point below UNDOSTATECOUNT here, the undo state's invariant
    assert(
        s.undo_point >= 0 && s.undo_point <= s.redo_point && s.redo_point < IMSTB_TEXTEDIT_UNDOSTATECOUNT,
        "undo_point and redo_point are within undo_rec"
    )

    // we need to do two things: apply the redo record, and create an undo record
    u :: &s.undo_rec[s.undo_point]
    r := s.undo_rec[s.redo_point]

    /*
     * we KNOW there must be room for the undo record, because the redo record
     * was derived from an undo record
     */

    u.delete_length = r.insert_length
    u.insert_length = r.delete_length
    u.where = r.where
    u.char_storage = -1

    if r.delete_length != 0 {
        /*
         * the redo record requires us to delete characters, so the undo record
         * needs to store the characters
         */

        if s.undo_char_point + u.insert_length > s.redo_char_point {
            u.insert_length = 0
            u.delete_length = 0
        }
        else {
            u.char_storage = s.undo_char_point
            s.undo_char_point = s.undo_char_point + u.insert_length

            // now save the characters
            for &c, i in stb_text_undo_chars(s, u.char_storage, u.insert_length) {
                c^ = stb_textedit_getchar(str, u.where + cast[i32](i))
            }
        }

        stb_textedit_deletechars(str, r.where, r.delete_length)
    }

    if r.insert_length != 0 {
        // easy case: need to insert n characters
        r.insert_length = stb_textedit_insertchars(
            str,
            r.where,
            stb_text_undo_chars(s, r.char_storage, r.insert_length)
        )
        s.redo_char_point += r.insert_length
    }

    state.cursor = r.where + r.insert_length
    state.select_start = state.cursor
    state.select_end = state.cursor

    s.undo_point += 1
    s.redo_point += 1
}

stb_text_makeundo_insert :: fn(state : ptr[mut STB_TexteditState], where : i32, length : i32) {
    stb_text_createundo(&state.undostate, where, 0, length)
}

stb_text_makeundo_delete :: fn(
    str : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    where : i32,
    length : i32
) {
    p :: stb_text_createundo(&state.undostate, where, length, 0) or_return void
    for &c, i in p {
        c^ = stb_textedit_getchar(str, where + cast[i32](i))
    }
}

stb_text_makeundo_replace :: fn(
    str : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    where : i32,
    old_length : i32,
    new_length : i32
) {
    p :: stb_text_createundo(&state.undostate, where, old_length, new_length) or_return void
    for &c, i in p {
        c^ = stb_textedit_getchar(str, where + cast[i32](i))
    }
}

/** reset the state to default */
stb_textedit_clear_state :: fn(state : ptr[mut STB_TexteditState], is_single_line : i32) {
    state.undostate.undo_point = 0
    state.undostate.undo_char_point = 0
    state.undostate.redo_point = IMSTB_TEXTEDIT_UNDOSTATECOUNT
    state.undostate.redo_char_point = IMSTB_TEXTEDIT_UNDOCHARCOUNT
    state.select_start = 0
    state.select_end = 0
    state.cursor = 0
    state.has_preferred_x = 0
    state.preferred_x = 0
    state.cursor_at_end_of_line = 0
    state.initialized = 1
    state.single_line = cast[u8](is_single_line)
    state.insert_mode = 0
    state.row_count_per_page = 0
}

/** API initialize */
stb_textedit_initialize_state :: fn(state : ptr[mut STB_TexteditState], is_single_line : i32) {
    stb_textedit_clear_state(state, is_single_line)
}

stb_textedit_paste :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState], ctext : u8[]) -> i32 {
    return stb_textedit_paste_internal(str, state, ctext)
}

// hemera-format: off
/*
------------------------------------------------------------------------------
This software is available under 2 licenses -- choose whichever you prefer.
------------------------------------------------------------------------------
ALTERNATIVE A - MIT License
Copyright (c) 2017 Sean Barrett
Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:
The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.
THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
------------------------------------------------------------------------------
ALTERNATIVE B - Public Domain (www.unlicense.org)
This is free and unencumbered software released into the public domain.
Anyone is free to copy, modify, publish, use, compile, sell, or distribute this
software, either in source code form or as a compiled binary, for any purpose,
commercial or non-commercial, and by any means.
In jurisdictions that recognize copyright laws, the author or authors of this
software dedicate any and all copyright interest in the software to the public
domain. We make this dedication for the benefit of the public at large and to
the detriment of our heirs and successors. We intend this dedication to be an
overt act of relinquishment in perpetuity of all present and future rights to
this software under copyright law.
THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
------------------------------------------------------------------------------
*/
