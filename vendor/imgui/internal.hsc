package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"
import os from "std:os"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui_internal.h, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_internal.h's types, enums, flags, macros and inline functions.
 */

/** ImVec2ih: a 2D vector of 16-bit integers, used to save settings compactly. */
ImVec2ih :: alias i16[2]

/** C's float.h and limits.h values upstream uses. */
FLT_MAX     : f32 : 3.40282347e38
FLT_MIN     : f32 : 1.17549435e-38
FLT_EPSILON : f32 : 1.19209290e-07
INT_MAX     : i32 : 0x7FFFFFFF
INT_MIN     : i32 : -0x7FFFFFFF - 1
UINT_MAX    : u32 : 0xFFFFFFFF

/**
 * The body of a function not ported yet: it ends the program, through the context's assertion handler, saying which.
 * The port's own; README.md, Writing the Code.
 *
 * @param upstream What isn't ported, as upstream names it and why it stops, like "ImGui::BeginPopup isn't ported".
 * @param location Where it was called from, the stub; the caller's location by default.
 */
not_ported :: fn(upstream : string, location := #caller_location) #never_returns {
    runtime.assert(false, upstream, location)
    intrinsics.trap()
}

// [SECTION] Forward declarations

/** -> enum ImGuiActivateFlags_      // Flags: for navigation/focus function (will be for ActivateItem() later) */
ImGuiActivateFlags :: distinct alias u32

/** -> enum ImGuiDebugLogFlags_      // Flags: for show_debug_log_window, g.debug_log_flags */
ImGuiDebugLogFlags :: distinct alias u32

/** -> enum ImGuiFocusRequestFlags_  // Flags: for focus_window */
ImGuiFocusRequestFlags :: distinct alias u32

/** -> enum ImGuiItemStatusFlags_    // Flags: for g.last_item_data.status_flags */
ImGuiItemStatusFlags :: distinct alias u32

/** -> enum ImGuiOldColumnFlags_     // Flags: for begin_columns */
ImGuiOldColumnFlags :: distinct alias u32

/** -> enum ImGuiLogFlags_           // Flags: for log_begin text capturing function */
ImGuiLogFlags :: distinct alias u32

/** -> enum ImGuiNavRenderCursorFlags_//Flags: for render_nav_cursor */
ImGuiNavRenderCursorFlags :: distinct alias u32

/** -> enum ImGuiNavMoveFlags_       // Flags: for navigation requests */
ImGuiNavMoveFlags :: distinct alias u32

/** -> enum ImGuiNextItemDataFlags_  // Flags: for SetNextItemXXX() functions */
ImGuiNextItemDataFlags :: distinct alias u32

/** -> enum ImGuiNextWindowDataFlags_// Flags: for SetNextWindowXXX() functions */
ImGuiNextWindowDataFlags :: distinct alias u32

/** -> enum ImGuiScrollFlags_        // Flags: for scroll_to_item and navigation requests */
ImGuiScrollFlags :: distinct alias u32

/** -> enum ImGuiSeparatorFlags_     // Flags: for separator_ex */
ImGuiSeparatorFlags :: distinct alias u32

/** -> enum ImGuiTextFlags_          // Flags: for text_ex */
ImGuiTextFlags :: distinct alias u32

/** -> enum ImGuiTooltipFlags_       // Flags: for begin_tooltip_ex */
ImGuiTooltipFlags :: distinct alias u32

/** -> enum ImGuiTypingSelectFlags_  // Flags: for get_typing_select_request */
ImGuiTypingSelectFlags :: distinct alias u32

/** -> enum ImGuiWindowBgClickFlags_ // Flags: for overriding behavior of clicking on window background/void. */
ImGuiWindowBgClickFlags :: distinct alias u32

/** -> enum ImGuiWindowRefreshFlags_ // Flags: for set_next_window_refresh_policy */
ImGuiWindowRefreshFlags :: distinct alias u32

ImGuiTableColumnIdx :: alias i16

ImGuiTableDrawChannelIdx :: alias u16

// [SECTION] Context pointer

// [SECTION] Macros

/**
 * Internal Drag and Drop payload types. Strings starting with '_' are reserved for Dear ImGui. Payload == ImGuiWindow*
 */
IMGUI_PAYLOAD_TYPE_WINDOW :: "_IMWINDOW"

/*
 * Upstream's macros IMGUI_DEBUG_PRINTF and IMGUI_DEBUG_LOG_ACTIVEID..IMGUI_DEBUG_LOG_VIEWPORT: not generated but those
 * below.
 */

/**
 * IMGUI_DEBUG_LOG (imgui.h's): a line to the debug log, through debug_log. Until DEBUG LOG WINDOW is ported, nothing.
 *
 * @param format_string Hemera's format, a % for each of args.
 */
imgui_debug_log :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    // Until DEBUG LOG WINDOW is ported
    if IMGUI_DEBUG_LOG_PORTED {
        debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_ERROR: logged when g.debug_log_flags has EventError, else counted in g.debug_log_skipped_errors. */
imgui_debug_log_error :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventError) != 0 {
        imgui_debug_log(g, format_string, args)
    }
    else {
        g.debug_log_skipped_errors += 1
    }
}

/** IMGUI_DEBUG_LOG_ACTIVEID: logged when g.debug_log_flags has EventActiveId. */
imgui_debug_log_activeid :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventActiveId) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_FOCUS: logged when g.debug_log_flags has EventFocus. */
imgui_debug_log_focus :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventFocus) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_NAV: logged when g.debug_log_flags has EventNav. */
imgui_debug_log_nav :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventNav) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_POPUP: logged when g.debug_log_flags has EventPopup. */
imgui_debug_log_popup :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventPopup) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_CLIPPER: logged when g.debug_log_flags has EventClipper. */
imgui_debug_log_clipper :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventClipper) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_SELECTION: logged when g.debug_log_flags has EventSelection. */
imgui_debug_log_selection :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventSelection) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_TABLE: logged when g.debug_log_flags has EventTable. */
imgui_debug_log_table :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventTable) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_IO: logged when g.debug_log_flags has EventIO. */
imgui_debug_log_io :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventIO) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_DOCKING: logged when g.debug_log_flags has EventDocking. */
imgui_debug_log_docking :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventDocking) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_INPUTROUTING: logged when g.debug_log_flags has EventInputRouting. */
imgui_debug_log_inputrouting :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventInputRouting) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

/** IMGUI_DEBUG_LOG_VIEWPORT: logged when g.debug_log_flags has EventViewport. */
imgui_debug_log_viewport :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventViewport) != 0 {
        imgui_debug_log(g, format_string, args)
    }
}

// Upstream's macro IM_ASSERT_PARANOID(_EXPR): not generated.

IM_PI : f32 : 3.14159265358979323846

#if OS == .Windows {
    /**
     * Play it nice with Windows users (Update: since 2018-05, Notepad finally appears to support Unix-style carriage
     * returns!)
     */
    IM_NEWLINE :: "\r\n"
}
#else {
    IM_NEWLINE :: "\n"
}

/**
 * Until we move this to runtime and/or add proper tab support, at least allow users to compile-time override
 */
IM_TABSIZE :: (4)

/** IM_MEMALIGN: an offset rounded up to a multiple of an alignment, a power of two: IM_MEMALIGN(5,4)=8. */
im_memalign :: fn(off : i32, align : i32) -> i32 {
    return (off + (align - 1)) & ~(align - 1)
}

/** IM_F32_TO_INT8_UNBOUND: a channel from 0 to 1 as 0 to 255, rounded, not saturated; for display purpose. */
im_f32_to_int8_unbound :: fn(value : f32) -> i32 {
    return cast[i32](value * 255.0 + (if value >= 0 { 0.5 } else { -0.5 }))
}

// Upstream's macro IM_F32_TO_INT8_SAT(_VAL): not generated.

// Upstream's macro IM_TRUNC(_VAL): not generated.

// Upstream's macro IM_ROUND(_VAL): not generated.

// Upstream's macro IM_LIKELY: not generated.

// Upstream's macro IM_UNLIKELY: not generated.

// Upstream's macro IM_MSVC_WARNING_SUPPRESS(XXXX): not generated.

// Upstream's macro IM_DEBUG_BREAK(): not generated.

IM_PRId64 :: "lld"

IM_PRIu64 :: "llu"

IM_PRIX64 :: "llX"

/** IM_F32_TO_INT8_SAT. */
im_f32_to_int8_sat :: fn(value : f32) -> u32 {
    saturated :: if value < 0 { 0.0 } else if value > 1 { 1.0 } else { value }
    return cast[u32](saturated * 255.0 + 0.5)
}

/** IM_ROUND: to the nearest whole number, halves up, as (float)(int)(x + 0.5f) for positive x. */
im_round :: fn(x : f32) -> f32 {
    return intrinsics.trunc(x + 0.5)
}

// [SECTION] Generic helpers

/**
 * ImQsort: sort count elements of size_of_element bytes each, in place, by compare_func.
 *
 * Upstream calls C's qsort; this is a heapsort of the port's own over the same raw memory, so like qsort it isn't
 * stable: elements that compare equal may end in any order.
 *
 * @param base The first element; count * size_of_element bytes from it are read and written. May be anything when
 *     count is 0 or 1.
 * @param count How many elements, not bytes.
 * @param size_of_element Each element's size in bytes, at least 1.
 * @param compare_func Given two elements' addresses, less than 0 when the first goes first, more than 0 when the
 *     second does, 0 when either may.
 */
im_qsort :: fn(
    base : mut rawptr,
    count : usize,
    size_of_element : usize,
    compare_func : (fn(a0 : rawptr, a1 : rawptr) -> i32)
) {
    if count <= 1 {
        return void
    }
    // A max-heap of the elements, built from the last parent down, then taken apart from the top
    for start in 0..<count / 2 #reverse {
        qsort_sift_down(base, start, count, size_of_element, compare_func)
    }
    for end in 1..<count #reverse {
        qsort_swap(base, 0, end, size_of_element)
        qsort_sift_down(base, 0, end, size_of_element, compare_func)
    }
}

/** Move the element at root down a heap of the first count elements until neither child goes after it. */
qsort_sift_down :: fn(
    base : mut rawptr,
    root : usize,
    count : usize,
    size_of_element : usize,
    compare_func : (fn(a0 : rawptr, a1 : rawptr) -> i32)
) {
    at := root
    loop {
        child := at * 2 + 1
        if child + 1 < count && compare_func(base + child * size_of_element, base + (child + 1) * size_of_element) < 0 {
            child += 1
        }
        if compare_func(base + at * size_of_element, base + child * size_of_element) >= 0 {
            return void
        }
        qsort_swap(base, at, child, size_of_element)
        at = child
    }
    while at * 2 + 1 < count
}

/** Swap two elements' bytes. */
qsort_swap :: fn(base : mut rawptr, a : usize, b : usize, size_of_element : usize) {
    first :: view_of(cast[ptr[mut u8]](base + a * size_of_element), size_of_element)
    second :: view_of(cast[ptr[mut u8]](base + b * size_of_element), size_of_element)
    for i in 0..<size_of_element {
        kept :: first[i]
        first[i] = second[i]
        second[i] = kept
    }
}

// Helpers: Bit manipulation
im_is_power_of_two :: fn[T](v : T) -> bool {
    return v != 0 && (v & (v - 1)) == 0
}

im_is_power_of_two_or_zero :: fn(v : i32) -> bool {
    return (v & (v - 1)) == 0
}

im_upper_power_of_two :: fn(v : i32) -> i32 {
    n := v
    n -= 1
    n |= n >> 1
    n |= n >> 2
    n |= n >> 4
    n |= n >> 8
    n |= n >> 16
    n += 1
    return n
}

im_count_set_bits :: fn(v : u32) -> u32 {
    count : u32 = 0
    bits := v
    loop {
        bits = bits & (bits - 1)
        count += 1
    }
    while bits > 0
    return count
}

// Upstream's macro ImStrlen: a string's count.

// Upstream's macro ImMemchr: not generated.

im_to_upper :: fn(c : u8) -> u8 {
    return if c >= 'a' && c <= 'z' { c & ~cast[u8](32) } else { c }
}

im_char_is_blank_a :: fn(c : u8) -> bool {
    return c == ' ' || c == '\t'
}

im_char_is_blank_w :: fn(c : u32) -> bool {
    return c == cast[u32](' ') || c == cast[u32]('\t') || c == 0x3000
}

im_char_is_xdigit_a :: fn(c : u8) -> bool {
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'F') || (c >= 'a' && c <= 'f')
}

// Helpers: High-level text functions (DO NOT USE!!! THIS IS A MINIMAL SUBSET OF LARGER UPCOMING CHANGES)
ImDrawTextFlags_None : ImDrawTextFlags : 0
/** Must be == 1/true for legacy with 'bool cpu_fine_clip' arg to render_text */
ImDrawTextFlags_CpuFineClip : ImDrawTextFlags : 1 << 0
ImDrawTextFlags_WrapKeepBlanks : ImDrawTextFlags : 1 << 1
ImDrawTextFlags_StopOnNewLine : ImDrawTextFlags : 1 << 2

// Character classification for word-wrapping logic
ImWcharClass :: enum #backed_by(u32) {
    Blank,
    Punct,
    Other,
}

/** Upstream's FILE*: a file std:os opened, from im_file_open; ImFileHandle? where upstream's may be NULL. */
ImFileHandle :: alias os.File

// Upstream's macro ImFabs(X): not generated.

// Upstream's macro ImSqrt(X): not generated.

// Upstream's macro ImFmod(X, Y): not generated.

// Upstream's macro ImCos(X): not generated.

// Upstream's macro ImSin(X): not generated.

// Upstream's macro ImAcos(X): not generated.

// Upstream's macro ImAtan2(Y, X): not generated.

// Upstream's macro ImAtof(STR): not generated.

// Upstream's macro ImCeil(X): not generated.

/** ImSign: -1, 0 or 1, by the sign of x; 0 for NaN. Upstream's float and double overloads, one generic. */
im_sign :: fn[T](x : T) -> T {
    return if x < 0 { -1 } else if x > 0 { 1 } else { 0 }
}

/*
 * Converge to more precise solution using single step of Newton-Raphson method, repeating increases precision
 * Upstream's is SSE's estimate and a step only with IMGUI_ENABLE_SSE; without, as here, it's 1 / sqrt(x).
 */
im_rsqrt_precise :: fn(x : f32) -> f32 {
    return 1.0 / intrinsics.square_root(x)
}

/** ImIsFinite: false for NaN and infinities. */
im_is_finite :: fn(x : f32) -> bool {
    return x >= -FLT_MAX && x <= FLT_MAX
}

/** ImAddClampOverflow: a + b, or mn or mx where the sum would pass them. */
im_add_clamp_overflow :: fn[T](a : T, b : T, mn : T, mx : T) -> T {
    if b < 0 && (a < mn - b) {
        return mn
    }
    if b > 0 && (a > mx - b) {
        return mx
    }
    return a + b
}

/** ImSubClampOverflow: a - b, or mn or mx where the difference would pass them. */
im_sub_clamp_overflow :: fn[T](a : T, b : T, mn : T, mx : T) -> T {
    if b > 0 && (a < mn + b) {
        return mn
    }
    if b < 0 && (a > mx + b) {
        return mx
    }
    return a - b
}

/**
 * ImMod: a % b, truncated, as C's % and fmod are. A double goes through float, as upstream's overload does (its
 * FIXME).
 */
im_mod :: fn[T](a : T, b : T) -> T {
    #if T == f32 {
        return math.truncated_remainder(a, b)
    }
    #else_if T == f64 {
        // FIXME
        return cast[f64](math.truncated_remainder(cast[f32](a), cast[f32](b)))
    }
    #else {
        return a % b
    }
}

im_saturate :: fn(f : f32) -> f32 {
    return if f < 0.0 { 0.0 } else if f > 1.0 { 1.0 } else { f }
}

im_length_sqr :: fn(lhs : ImVec2) -> f32 {
    return (lhs.x * lhs.x) + (lhs.y * lhs.y)
}

im_length_sqr_vec4 :: fn(lhs : ImVec4) -> f32 {
    return (lhs.x * lhs.x) + (lhs.y * lhs.y) + (lhs.z * lhs.z) + (lhs.w * lhs.w)
}

im_inv_length :: fn(lhs : ImVec2, fail_value : f32) -> f32 {
    d :: (lhs.x * lhs.x) + (lhs.y * lhs.y)
    if d > 0.0 {
        return im_rsqrt(d)
    }
    return fail_value
}

/** IM_TRUNC: toward zero, as C's (float)(int)x; upstream uses it to keep positions on whole pixels. */
im_trunc :: fn(x : f32) -> f32 {
    return intrinsics.trunc(x)
}

im_trunc_vec2 :: fn(v : ImVec2) -> ImVec2 {
    return f32.[cast[f32](cast[i32](v.x)), cast[f32](cast[i32](v.y))]
}

im_trunc64 :: fn(f : f32) -> f32 {
    return cast[f32](cast[i64](f))
}

/** Decent replacement for floorf() */
im_floor :: fn(f : f32) -> f32 {
    return cast[f32](if f >= 0 || cast[f32](cast[i32](f)) == f { cast[i32](f) } else { cast[i32](f) - 1 })
}

/** ImCeil: upstream's macro for ceilf(), toward +infinity; for values an i32 holds. */
im_ceil :: fn(f : f32) -> f32 {
    return -im_floor(-f)
}

im_floor_vec2 :: fn(v : ImVec2) -> ImVec2 {
    return f32.[im_floor(v.x), im_floor(v.y)]
}

/** == IM_ROUND(). Positive values only. */
im_round_positive :: fn(f : f32) -> f32 {
    return cast[f32](cast[i32](f + 0.5))
}

/** Positive values only. */
im_round_positive64 :: fn(f : f32) -> f32 {
    return cast[f32](cast[i64](f + 0.5))
}

im_round_signed :: fn(f : f32) -> f32 {
    return cast[f32](cast[i32](if f >= 0.0 { f + 0.5 } else { f - 0.5 }))
}

im_round_signed_vec2 :: fn(v : ImVec2) -> ImVec2 {
    return f32.[im_round_signed(v.x), im_round_signed(v.y)]
}

im_round_signed64 :: fn(f : f32) -> f32 {
    return cast[f32](cast[i64](if f >= 0.0 { f + 0.5 } else { f - 0.5 }))
}

/** Consider using the bit-hack version (search for "0x1p120f"). */
im_ceil_fast :: fn(f : f32) -> f32 {
    i :: cast[i32](f)
    return cast[f32](if f > cast[f32](i) { i + 1 } else { i })
}

im_mod_positive :: fn(a : i32, b : i32) -> i32 {
    return (a + b) % b
}

im_dot :: fn(a : ImVec2, b : ImVec2) -> f32 {
    return a.x * b.x + a.y * b.y
}

im_rotate :: fn(v : ImVec2, cos_a : f32, sin_a : f32) -> ImVec2 {
    return f32.[v.x * cos_a - v.y * sin_a, v.x * sin_a + v.y * cos_a]
}

im_linear_sweep :: fn(current : f32, target : f32, speed : f32) -> f32 {
    if current < target {
        return min(current + speed, target)
    }
    if current > target {
        return max(current - speed, target)
    }
    return current
}

im_linear_remap_clamp :: fn(s0 : f32, s1 : f32, d0 : f32, d1 : f32, x : f32) -> f32 {
    return im_saturate((x - s0) / (s1 - s0)) * (d1 - d0) + d0
}

im_mul :: fn(lhs : ImVec2, rhs : ImVec2) -> ImVec2 {
    return f32.[lhs.x * rhs.x, lhs.y * rhs.y]
}

/** ImIsFloatAboveGuaranteedIntegerPrecision: whether f is past 2^24, where a float no longer holds every integer. */
im_is_float_above_guaranteed_integer_precision :: fn(f : f32) -> bool {
    return f <= -16777216 || f >= 16777216
}

im_exponential_moving_average :: fn(avg : f32, sample : f32, n : i32) -> f32 {
    result := avg
    result -= result / cast[f32](n)
    result += sample / cast[f32](n)
    return result
}

/** ImIsTruncated: whether a value is already a whole number. */
im_is_truncated :: fn(x : f32) -> bool {
    return intrinsics.trunc(x) == x
}

// Returns true if all parameters are whole numbers.
im_is_truncated4 :: fn(x : f32, y : f32, z : f32, w : f32) -> bool {
    return cast[f32](cast[i32](x)) == x
        && cast[f32](cast[i32](y)) == y
        && cast[f32](cast[i32](z)) == z
        && cast[f32](cast[i32](w)) == w
}

im_triangle_area :: fn(a : ImVec2, b : ImVec2, c : ImVec2) -> f32 {
    return abs((a.x * (b.y - c.y)) + (b.x * (c.y - a.y)) + (c.x * (a.y - b.y))) * 0.5
}

im_triangle_is_clockwise :: fn(a : ImVec2, b : ImVec2, c : ImVec2) -> bool {
    return ((b.x - a.x) * (c.y - b.y)) - ((c.x - b.x) * (b.y - a.y)) > 0.0
}

ImVec1 :: struct {
    x : f32,
}

// Helper: ImVec2i (2D vector, integer)
ImVec2i :: struct {
    x : i32,
    y : i32,
}

/*
 * Helper: ImRect (2D axis aligned bounding-box)
 * NB: we can't rely on ImVec2 math operators being available here!
 */
ImRect :: struct {
    /** Upper-left */
    min : ImVec2,
    /** Lower-right */
    max : ImVec2,
}

rect_get_center :: fn(rect : ptr[ImRect]) -> ImVec2 {
    return f32.[(rect.min.x + rect.max.x) * 0.5, (rect.min.y + rect.max.y) * 0.5]
}

rect_get_size :: fn(rect : ptr[ImRect]) -> ImVec2 {
    return f32.[rect.max.x - rect.min.x, rect.max.y - rect.min.y]
}

rect_get_width :: fn(rect : ptr[ImRect]) -> f32 {
    return rect.max.x - rect.min.x
}

rect_get_height :: fn(rect : ptr[ImRect]) -> f32 {
    return rect.max.y - rect.min.y
}

rect_get_area :: fn(rect : ptr[ImRect]) -> f32 {
    return (rect.max.x - rect.min.x) * (rect.max.y - rect.min.y)
}

/** Top-left */
rect_get_tl :: fn(rect : ptr[ImRect]) -> ImVec2 {
    return rect.min
}

/** Top-right */
rect_get_tr :: fn(rect : ptr[ImRect]) -> ImVec2 {
    return f32.[rect.max.x, rect.min.y]
}

/** Bottom-left */
rect_get_bl :: fn(rect : ptr[ImRect]) -> ImVec2 {
    return f32.[rect.min.x, rect.max.y]
}

/** Bottom-right */
rect_get_br :: fn(rect : ptr[ImRect]) -> ImVec2 {
    return rect.max
}

/** Whether a point is inside a rectangle: min included, max not. */
rect_contains :: fn(r : ImRect, p : ImVec2) -> bool {
    return p.x >= r.min.x && p.y >= r.min.y && p.x < r.max.x && p.y < r.max.y
}

rect_contains_rect :: fn(rect : ptr[ImRect], r : ImRect) -> bool {
    return r.min.x >= rect.min.x && r.min.y >= rect.min.y && r.max.x <= rect.max.x && r.max.y <= rect.max.y
}

rect_contains_with_pad :: fn(rect : ptr[ImRect], p : ImVec2, pad : ImVec2) -> bool {
    return p.x >= rect.min.x - pad.x
        && p.y >= rect.min.y - pad.y
        && p.x < rect.max.x + pad.x
        && p.y < rect.max.y + pad.y
}

/** Whether two rectangles share any area. */
rect_overlaps :: fn(a : ImRect, b : ImRect) -> bool {
    return b.min.y < a.max.y && b.max.y > a.min.y && b.min.x < a.max.x && b.max.x > a.min.x
}

rect_add :: fn(rect : ptr[mut ImRect], p : ImVec2) {
    if rect.min.x > p.x {
        rect.min.x = p.x
    }
    if rect.min.y > p.y {
        rect.min.y = p.y
    }
    if rect.max.x < p.x {
        rect.max.x = p.x
    }
    if rect.max.y < p.y {
        rect.max.y = p.y
    }
}

rect_add_rect :: fn(rect : ptr[mut ImRect], r : ImRect) {
    if rect.min.x > r.min.x {
        rect.min.x = r.min.x
    }
    if rect.min.y > r.min.y {
        rect.min.y = r.min.y
    }
    if rect.max.x < r.max.x {
        rect.max.x = r.max.x
    }
    if rect.max.y < r.max.y {
        rect.max.y = r.max.y
    }
}

rect_add_x :: fn(rect : ptr[mut ImRect], x : f32) {
    if rect.min.x > x {
        rect.min.x = x
    }
    if rect.max.x < x {
        rect.max.x = x
    }
}

rect_add_y :: fn(rect : ptr[mut ImRect], y : f32) {
    if rect.min.y > y {
        rect.min.y = y
    }
    if rect.max.y < y {
        rect.max.y = y
    }
}

rect_expand :: fn(rect : ptr[mut ImRect], amount : f32) {
    rect.min.x -= amount
    rect.min.y -= amount
    rect.max.x += amount
    rect.max.y += amount
}

rect_expand_vec2 :: fn(rect : ptr[mut ImRect], amount : ImVec2) {
    rect.min.x -= amount.x
    rect.min.y -= amount.y
    rect.max.x += amount.x
    rect.max.y += amount.y
}

rect_translate :: fn(rect : ptr[mut ImRect], d : ImVec2) {
    rect.min.x += d.x
    rect.min.y += d.y
    rect.max.x += d.x
    rect.max.y += d.y
}

rect_translate_x :: fn(rect : ptr[mut ImRect], dx : f32) {
    rect.min.x += dx
    rect.max.x += dx
}

rect_translate_y :: fn(rect : ptr[mut ImRect], dy : f32) {
    rect.min.y += dy
    rect.max.y += dy
}

/**
 * ImRect::ClipWith: a rectangle cut to what's inside another. Simple version, may lead to an inverted rectangle, which
 * is fine for Contains/Overlaps test but not for display. Upstream changes the rectangle in place; the spike's gives a
 * new one.
 */
rect_clip_with :: fn(r : ImRect, clip : ImRect) -> ImRect {
    return ImRect.{
        min = f32.[max(r.min.x, clip.min.x), max(r.min.y, clip.min.y)],
        max = f32.[min(r.max.x, clip.max.x), min(r.max.y, clip.max.y)],
    }
}

/** Full version, ensure both points are fully clipped. */
rect_clip_with_full :: fn(rect : ptr[mut ImRect], r : ImRect) {
    rect.min = f32.[clamp(rect.min.x, r.min.x, r.max.x), clamp(rect.min.y, r.min.y, r.max.y)]
    rect.max = f32.[clamp(rect.max.x, r.min.x, r.max.x), clamp(rect.max.y, r.min.y, r.max.y)]
}

rect_shrink_clamp :: fn(rect : ptr[mut ImRect], inset_min : ImVec2, inset_max : ImVec2) {
    rect.min.x = min(rect.min.x + inset_min.x, rect.max.x)
    rect.min.y = min(rect.min.y + inset_min.y, rect.max.y)
    rect.max.x = max(rect.max.x - inset_max.x, rect.min.x)
    rect.max.y = max(rect.max.y - inset_max.y, rect.min.y)
}

rect_is_inverted :: fn(rect : ptr[ImRect]) -> bool {
    return rect.min.x > rect.max.x || rect.min.y > rect.max.y
}

rect_to_vec4 :: fn(rect : ptr[ImRect]) -> ImVec4 {
    return f32.[rect.min.x, rect.min.y, rect.max.x, rect.max.y]
}

/** ImRect::AsVec4: upstream's reinterprets the rectangle in place; a rectangle is laid out as the four floats are. */
rect_as_vec4 :: fn(rect : ptr[ImRect]) -> ImVec4 {
    return cast[ptr[ImVec4]](cast[rawptr](rect))^
}

/*
 * Upstream's macros IM_BITARRAY_TESTBIT(_ARRAY, _N) and IM_BITARRAY_CLEARBIT(_ARRAY, _N) are the functions below:
 * with no pointer arithmetic, a bit array is a view of its words, so they're the same.
 */

/**
 * ImBitArrayGetStorageSizeInBytes: the bytes a bit array of bitcount bits takes, whole 32-bit words.
 *
 * @param bitcount How many bits, at least 0.
 */
im_bit_array_get_storage_size_in_bytes :: fn(bitcount : i32) -> usize {
    return cast[usize]((bitcount + 31) >> 5) << 2
}

/**
 * ImBitArrayClearAllBits: clear a bit array's first bitcount bits, rounded up to whole words.
 *
 * @param arr The words; upstream's ImU32*, a view here so its count bounds what's written.
 * @param bitcount How many bits, at most 32 times the words there are.
 */
im_bit_array_clear_all_bits :: fn(arr : mut u32[], bitcount : i32) {
    words :: cast[usize]((bitcount + 31) >> 5)
    assert(words <= arr.count, "ImBitArrayClearAllBits: no such bits")
    for i in 0..<words {
        arr[i] = 0
    }
}

/**
 * ImBitArrayTestBit: whether bit n is set.
 *
 * @param arr The words, bit n of the array bit (n & 31) of word n >> 5.
 * @param n Which bit, from 0 to 32 times the words there are, less 1.
 */
im_bit_array_test_bit :: fn(arr : u32[], n : i32) -> bool {
    word :: cast[usize](n >> 5)
    // Bounds: upstream reads past the end of a bit array for a bit it doesn't have
    if n < 0 || word >= arr.count {
        assert(false, "ImBitArrayTestBit: no such bit")
        return false
    }
    mask :: cast[u32](1) << cast[u32](n & 31)
    return (arr[word] & mask) != 0
}

/** ImBitArrayClearBit: clear bit n, from 0 to 32 times the words there are, less 1. */
im_bit_array_clear_bit :: fn(arr : mut u32[], n : i32) {
    word :: cast[usize](n >> 5)
    // Bounds: upstream writes past the end of a bit array for a bit it doesn't have
    if n < 0 || word >= arr.count {
        assert(false, "ImBitArrayClearBit: no such bit")
        return void
    }
    mask :: cast[u32](1) << cast[u32](n & 31)
    arr[word] &= ~mask
}

/** ImBitArraySetBit: set bit n, from 0 to 32 times the words there are, less 1. */
im_bit_array_set_bit :: fn(arr : mut u32[], n : i32) {
    word :: cast[usize](n >> 5)
    // Bounds: upstream writes past the end of a bit array for a bit it doesn't have
    if n < 0 || word >= arr.count {
        assert(false, "ImBitArraySetBit: no such bit")
        return void
    }
    mask :: cast[u32](1) << cast[u32](n & 31)
    arr[word] |= mask
}

/** Works on range [n..n2) */
im_bit_array_set_bit_range :: fn(arr : mut u32[], n : i32, n2 : i32) {
    at := n
    last :: n2 - 1
    loop {
        a_mod :: at & 31
        b_mod :: (if last > (at | 31) { 31 } else { last & 31 }) + 1
        mask :: cast[u32]((cast[u64](1) << cast[u64](b_mod)) - 1) & ~cast[u32]((cast[u64](1) << cast[u64](a_mod)) - 1)
        word :: cast[usize](at >> 5)
        // Bounds: upstream writes past the end of a bit array for bits it doesn't have
        if at < 0 || word >= arr.count {
            assert(false, "ImBitArraySetBitRange: no such bits")
            return void
        }
        arr[word] |= mask
        at = (at + 32) & ~31
    }
    while at <= last
}

/** Name for use in structs: upstream's ImU32*, a view of the words here, as im_bit_array_test_bit and the rest take. */
ImBitArrayPtr :: alias mut u32[]

/**
 * Helper: ImBitArray class (wrapper over ImBitArray functions)
 * Store 1-bit per value. Upstream's constructor clears every bit, as a new one's zeroed fields do here; OFFSET's
 * default of 0 can't be written, so every use gives it.
 */
ImBitArray :: struct[BITCOUNT : i32, OFFSET : i32] {
    data : u32[(BITCOUNT + 31) >> 5],
}

bit_array_clear_all_bits :: fn[BITCOUNT : i32, OFFSET : i32](bit_array : ptr[mut ImBitArray[BITCOUNT, OFFSET]]) {
    for &word in bit_array.data {
        word^ = 0
    }
}

/** Also upstream's operator[]. */
bit_array_test_bit :: fn[BITCOUNT : i32, OFFSET : i32](bit_array : ptr[ImBitArray[BITCOUNT, OFFSET]], n : i32) -> bool {
    at :: n + OFFSET
    assert(at >= 0 && at < BITCOUNT, "ImBitArray::TestBit: no such bit")
    return im_bit_array_test_bit(bit_array.data, at)
}

bit_array_set_bit :: fn[BITCOUNT : i32, OFFSET : i32](bit_array : ptr[mut ImBitArray[BITCOUNT, OFFSET]], n : i32) {
    at :: n + OFFSET
    assert(at >= 0 && at < BITCOUNT, "ImBitArray::SetBit: no such bit")
    im_bit_array_set_bit(bit_array.data, at)
}

bit_array_set_all_bits :: fn[BITCOUNT : i32, OFFSET : i32](bit_array : ptr[mut ImBitArray[BITCOUNT, OFFSET]]) {
    for &word in bit_array.data {
        word^ = 0xFFFFFFFF
    }
}

bit_array_clear_bit :: fn[BITCOUNT : i32, OFFSET : i32](bit_array : ptr[mut ImBitArray[BITCOUNT, OFFSET]], n : i32) {
    at :: n + OFFSET
    assert(at >= 0 && at < BITCOUNT, "ImBitArray::ClearBit: no such bit")
    im_bit_array_clear_bit(bit_array.data, at)
}

/** Works on range [n..n2) */
bit_array_set_bit_range :: fn[BITCOUNT : i32, OFFSET : i32](
    bit_array : ptr[mut ImBitArray[BITCOUNT, OFFSET]],
    n : i32,
    n2 : i32
) {
    at :: n + OFFSET
    at2 :: n2 + OFFSET
    assert(at >= 0 && at < BITCOUNT && at2 > at && at2 <= BITCOUNT, "ImBitArray::SetBitRange: no such bits")
    im_bit_array_set_bit_range(bit_array.data, at, at2)
}

/*
 * Helper: ImBitVector
 * Store 1-bit per value.
 */
ImBitVector :: struct {
    storage : u32[..],
}

bit_vector_create :: fn(bit_vector : ptr[mut ImBitVector], sz : i32) {
    array_resize(&bit_vector.storage, cast[usize]((sz + 31) >> 5))
    for &word in bit_vector.storage {
        word^ = 0
    }
}

bit_vector_clear :: fn(g : ptr[mut ImGuiContext], bit_vector : ptr[mut ImBitVector]) {
    array_free(&bit_vector.storage)
}

bit_vector_test_bit :: fn(bit_vector : ptr[ImBitVector], n : i32) -> bool {
    assert(n < cast[i32](bit_vector.storage.count << 5), "ImBitVector::TestBit: no such bit")
    return im_bit_array_test_bit(bit_vector.storage, n)
}

bit_vector_set_bit :: fn(bit_vector : ptr[mut ImBitVector], n : i32) {
    assert(n < cast[i32](bit_vector.storage.count << 5), "ImBitVector::SetBit: no such bit")
    im_bit_array_set_bit(bit_vector.storage, n)
}

bit_vector_clear_bit :: fn(bit_vector : ptr[mut ImBitVector], n : i32) {
    assert(n < cast[i32](bit_vector.storage.count << 5), "ImBitVector::ClearBit: no such bit")
    im_bit_array_clear_bit(bit_vector.storage, n)
}

/*
 * Helper: ImSpan<>
 * Pointing to a span of data we don't own: a view, T[] (README, Types), so it has no functions of its own.
 */

/*
 * Helper: ImSpanAllocator<>
 * Facilitate storing multiple chunks into a single large block (the "arena")
 * - Usage: call Reserve() N times, allocate GetArenaSizeInBytes() worth, pass it to SetArenaBasePtr(), call GetSpan() N
 * times to retrieve the aligned ranges.
 */
ImSpanAllocator :: struct[CHUNKS : i32] {
    /** The arena, set by span_allocator_set_arena_base_ptr; upstream's char*, raw memory rather than text. */
    base_ptr : mut rawptr,
    curr_off : i32,
    curr_idx : i32,
    offsets  : i32[CHUNKS],
    sizes    : i32[CHUNKS],
}

span_allocator_reserve :: fn[CHUNKS : i32](
    span_allocator : ptr[mut ImSpanAllocator[CHUNKS]],
    n : i32,
    sz : usize,
    a : i32 = 4
) {
    assert(n == span_allocator.curr_idx && n < CHUNKS, "ImSpanAllocator::Reserve: chunks are reserved in order")
    // Bounds: a negative n, which the assert above doesn't rule out when curr_idx is
    if n < 0 {
        return void
    }
    span_allocator.curr_off = im_memalign(span_allocator.curr_off, a)
    span_allocator.offsets[n] = span_allocator.curr_off
    span_allocator.sizes[n] = cast[i32](sz)
    span_allocator.curr_idx += 1
    span_allocator.curr_off += cast[i32](sz)
}

span_allocator_get_arena_size_in_bytes :: fn[CHUNKS : i32](span_allocator : ptr[mut ImSpanAllocator[CHUNKS]]) -> i32 {
    return span_allocator.curr_off
}

span_allocator_set_arena_base_ptr :: fn[CHUNKS : i32](
    span_allocator : ptr[mut ImSpanAllocator[CHUNKS]],
    base_ptr #escaping : mut rawptr
) {
    span_allocator.base_ptr = base_ptr
}

span_allocator_get_span_ptr_begin :: fn[CHUNKS : i32](
    span_allocator : ptr[mut ImSpanAllocator[CHUNKS]],
    n : i32
) -> mut rawptr {
    assert(n >= 0 && n < CHUNKS && span_allocator.curr_idx == CHUNKS, "ImSpanAllocator::GetSpanPtrBegin: no such span")
    return span_allocator.base_ptr + cast[usize](span_allocator.offsets[n])
}

span_allocator_get_span_ptr_end :: fn[CHUNKS : i32](
    span_allocator : ptr[mut ImSpanAllocator[CHUNKS]],
    n : i32
) -> mut rawptr {
    assert(n >= 0 && n < CHUNKS && span_allocator.curr_idx == CHUNKS, "ImSpanAllocator::GetSpanPtrEnd: no such span")
    return span_allocator.base_ptr + cast[usize](span_allocator.offsets[n] + span_allocator.sizes[n])
}

/** ImSpanAllocator::GetSpan: span n, as a view of whole Ts; the span's view can change the arena's elements. */
span_allocator_get_span :: fn[CHUNKS : i32, T](
    span_allocator : ptr[mut ImSpanAllocator[CHUNKS]],
    n : i32,
    span : ptr[mut (mut T[])]
) {
    assert(n >= 0 && n < CHUNKS, "ImSpanAllocator::GetSpan: no such span")
    begin :: span_allocator_get_span_ptr_begin(span_allocator, n)
    /*
     * Upstream's GetSpanPtrEnd(n) - GetSpanPtrBegin(n) is the span's size; read here without a pointer cast to an
     * integer
     */
    span^ = view_of(cast[ptr[mut T]](begin), cast[usize](span_allocator.sizes[n]) / size_of(T))
}

/*
 * Helper: ImStableVector<>
 * Allocating chunks of BLOCKSIZE items. Objects pointers are never invalidated when growing, only by clear().
 * Important: does not destruct anything!
 * Implemented only the minimum set of functions we need for it.
 */
ImStableVector :: struct[T, BLOCKSIZE : i32] {
    size : i32,
    capacity : i32,
    /** Each block's first item, from new_array, BLOCKSIZE items long. */
    blocks : ptr[mut T][..],
}

/** ~ImStableVector frees every block: whoever frees one calls this, or stable_vector_clear. */
free_stable_vector :: fn[T, BLOCKSIZE : i32](stable_vector : ptr[mut ImStableVector[T, BLOCKSIZE]]) {
    for block in stable_vector.blocks {
        free_array(view_of(block, cast[usize](BLOCKSIZE)))
    }
    array_free(&stable_vector.blocks)
}

stable_vector_clear :: fn[T, BLOCKSIZE : i32](
    g : ptr[mut ImGuiContext],
    stable_vector : ptr[mut ImStableVector[T, BLOCKSIZE]]
) {
    stable_vector.size = 0
    stable_vector.capacity = 0
    // Upstream's clear_delete
    free_stable_vector(stable_vector)
}

stable_vector_resize :: fn[T, BLOCKSIZE : i32](stable_vector : ptr[mut ImStableVector[T, BLOCKSIZE]], new_size : i32) {
    if new_size > stable_vector.capacity {
        stable_vector_reserve(stable_vector, new_size)
    }
    stable_vector.size = new_size
}

stable_vector_reserve :: fn[T, BLOCKSIZE : i32](stable_vector : ptr[mut ImStableVector[T, BLOCKSIZE]], new_cap : i32) {
    capacity :: im_memalign(new_cap, BLOCKSIZE)
    old_count :: stable_vector.capacity / BLOCKSIZE
    new_count :: capacity / BLOCKSIZE
    if new_count <= old_count {
        return void
    }
    // Upstream's IM_ALLOC leaves a block's items as they were; new_array gives them their defaults
    for n in old_count..<new_count {
        block, error :: new_array(T, cast[usize](BLOCKSIZE))
        if error != null || block.count == 0 {
            assert(false, "ImStableVector::reserve: out of memory")
            return void
        }
        array_add(&stable_vector.blocks, &block[0])
    }
    stable_vector.capacity = capacity
}

/** ImStableVector::operator[] */
stable_vector_at :: fn[T, BLOCKSIZE : i32](
    stable_vector : ptr[mut ImStableVector[T, BLOCKSIZE]],
    i : i32
) -> ptr[mut T] {
    assert(i >= 0 && i < stable_vector.size, "ImStableVector::operator[]: no such item")
    block :: cast[usize](i / BLOCKSIZE)
    // Bounds: an item past the blocks reserved, which size never is
    if block >= stable_vector.blocks.count {
        assert(false, "ImStableVector::operator[]: no block for the item")
    }
    items :: view_of(stable_vector.blocks[min(block, stable_vector.blocks.count - 1)], cast[usize](BLOCKSIZE))
    item :: cast[usize](i % BLOCKSIZE)
    // Bounds: i % BLOCKSIZE is below BLOCKSIZE, the view's count, which the checks don't connect
    if item >= items.count {
        assert(false, "ImStableVector::operator[]: no such item")
    }
    return &items[min(item, items.count - 1)]
}

stable_vector_push_back :: fn[T, BLOCKSIZE : i32](
    stable_vector : ptr[mut ImStableVector[T, BLOCKSIZE]],
    v : ptr[T]
) -> ptr[mut T] {
    i :: stable_vector.size
    assert(i >= 0, "ImStableVector::push_back: a size below 0")
    if stable_vector.size == stable_vector.capacity {
        stable_vector_reserve(stable_vector, stable_vector.capacity + BLOCKSIZE)
    }
    stable_vector.size += 1
    item :: stable_vector_at(stable_vector, i)
    item^ = v^
    return item
}

/*
 * Helper: ImPool<>
 * Basic keyed storage for contiguous instances, slow/amortized insertion, O(1) indexable, O(Log N) queries by ID over
 * a dense/hot buffer, Honor constructor/destructor. Add/remove invalidate all pointers. Indexes have the same lifetime
 * as the associated object.
 * Upstream's destructors run as items are removed and cleared; Hemera's types have none, so whoever owns what an item
 * holds frees it first.
 */
ImPoolIdx :: alias i32

ImPool :: struct[T] {
    /** Contiguous data */
    buf : T[..],
    /** ID->Index */
    map : ImGuiStorage,
    /** Next free idx to use */
    free_idx : ImPoolIdx,
    /** Number of active/alive items (for display purpose) */
    alive_count : ImPoolIdx,
}

pool_get_by_key :: fn[T](pool : ptr[mut ImPool[T]], key : ImGuiID) -> ptr[mut T]? {
    idx :: storage_get_int(&pool.map, key, -1)
    return if idx != -1 { pool_get_by_index(pool, idx) } else { null }
}

pool_get_by_index :: fn[T](pool : ptr[mut ImPool[T]], n : ImPoolIdx) -> ptr[mut T] {
    at :: cast[usize](n)
    assert(n >= 0 && at < pool.buf.count, "ImPool::GetByIndex: no such item")
    // Bounds: the assert's at < count, which the checks don't carry past the call
    return &pool.buf[min(at, pool.buf.count - 1)]
}

pool_get_or_add_by_key :: fn[T](pool : ptr[mut ImPool[T]], key : ImGuiID) -> ptr[mut T] {
    p_idx :: storage_get_int_ref(&pool.map, key, -1)
    if p_idx^ != -1 {
        return pool_get_by_index(pool, p_idx^)
    }
    p_idx^ = pool.free_idx
    return pool_add(pool)
}

pool_clear :: fn[T](g : ptr[mut ImGuiContext], pool : ptr[mut ImPool[T]]) {
    storage_clear(g, &pool.map)
    array_free(&pool.buf)
    pool.free_idx = 0
    pool.alive_count = 0
}

pool_add :: fn[T](pool : ptr[mut ImPool[T]]) -> ptr[mut T] {
    idx :: pool.free_idx
    if cast[usize](idx) == pool.buf.count {
        array_resize(&pool.buf, pool.buf.count + 1)
        pool.free_idx += 1
    }
    else {
        // A removed item's first four bytes hold the next free index, as pool_remove_index left them
        pool.free_idx = cast[ptr[i32]](cast[rawptr](pool_get_by_index(pool, idx)))^
    }
    item :: pool_get_by_index(pool, idx)
    item^ = T.{}
    pool.alive_count += 1
    return item
}

pool_reserve :: fn[T](pool : ptr[mut ImPool[T]], capacity : i32) {
    array_reserve(&pool.buf, cast[usize](capacity))
    array_reserve(&pool.map.data, cast[usize](capacity))
}

/*
 * To iterate a ImPool: for (int n = 0; n < pool.GetMapSize(); n++) if (T* t = pool.TryGetMapData(n)) { ... }
 * Can be avoided if you know .Remove() has never been called on the pool, or AliveCount == GetMapSize()
 */
/** Number of active/alive items in the pool (for display purpose) */
pool_get_alive_count :: fn[T](pool : ptr[ImPool[T]]) -> i32 {
    return pool.alive_count
}

/**
 * It is the map we need iterate to find valid items, since we don't have "alive" storage anywhere
 */
pool_get_map_size :: fn[T](pool : ptr[ImPool[T]]) -> i32 {
    return cast[i32](pool.map.data.count)
}

pool_get_buf_size :: fn[T](pool : ptr[ImPool[T]]) -> i32 {
    return cast[i32](pool.buf.count)
}

pool_get_index :: fn[T](pool : ptr[ImPool[T]], p : ptr[T]) -> ImPoolIdx {
    assert(pool_contains(pool, p), "ImPool::GetIndex: not one of the pool's items")
    return cast[ImPoolIdx]((cast[usize](p) - pool_data_address(pool)) / size_of(T))
}

pool_contains :: fn[T](pool : ptr[ImPool[T]], p : ptr[T]) -> bool {
    data :: pool_data_address(pool)
    at :: cast[usize](p)
    return at >= data && at < data + pool.buf.count * size_of(T)
}

/** The address of the pool's first item, 0 before it has memory. The port's own. */
pool_data_address :: fn[T](pool : ptr[ImPool[T]]) -> usize {
    return cast[usize](cast[ptr[runtime.ResizableArray]](cast[rawptr](&pool.buf)).data)
}

/** ImPool::Remove(ImGuiID key, const T* p) */
pool_remove :: fn[T](pool : ptr[mut ImPool[T]], key : ImGuiID, p : ptr[T]) {
    pool_remove_index(pool, key, pool_get_index(pool, p))
}

/** ImPool::Remove(ImGuiID key, ImPoolIdx idx) */
pool_remove_index :: fn[T](pool : ptr[mut ImPool[T]], key : ImGuiID, idx : ImPoolIdx) {
    item :: pool_get_by_index(pool, idx)
    cast[ptr[mut i32]](cast[mut rawptr](item))^ = pool.free_idx
    pool.free_idx = idx
    storage_set_int(&pool.map, key, -1)
    pool.alive_count -= 1
}

pool_try_get_map_data :: fn[T](pool : ptr[mut ImPool[T]], n : ImPoolIdx) -> ptr[mut T]? {
    at :: cast[usize](n)
    assert(n >= 0 && at < pool.map.data.count, "ImPool::TryGetMapData: no such entry")
    // Bounds: the assert's at < count
    if at >= pool.map.data.count {
        return null
    }
    idx :: pool.map.data[at].val_i
    if idx == -1 {
        return null
    }
    return pool_get_by_index(pool, idx)
}

/*
 * Helper: ImChunkStream<>
 * Build and iterate a contiguous stream of variable-sized structures.
 * This is used by Settings to store persistent data while reducing allocation count.
 * We store the chunk size first, and align the final size on 4-byte boundaries.
 * The tedious/zealous amount of casting is to avoid -Wcast-align warnings.
 */
ImChunkStream :: struct[T] {
    buf : u8[..],
}

/** The bytes before each chunk, its size. */
CHUNK_STREAM_HDR_SZ : usize : 4

chunk_stream_clear :: fn[T](g : ptr[mut ImGuiContext], chunk_stream : ptr[mut ImChunkStream[T]]) {
    array_free(&chunk_stream.buf)
}

chunk_stream_empty :: fn[T](chunk_stream : ptr[ImChunkStream[T]]) -> bool {
    return chunk_stream.buf.count == 0
}

chunk_stream_size :: fn[T](chunk_stream : ptr[ImChunkStream[T]]) -> i32 {
    return cast[i32](chunk_stream.buf.count)
}

/**
 * ImChunkStream::alloc_chunk: room for a T of sz bytes at the end, zeroed; it isn't given T's defaults, as upstream's
 * caller placement-news it. Every chunk's pointer is invalidated, as the stream may move.
 */
chunk_stream_alloc_chunk :: fn[T](chunk_stream : ptr[mut ImChunkStream[T]], sz : usize) -> ptr[mut T] {
    size :: cast[usize](im_memalign(cast[i32](CHUNK_STREAM_HDR_SZ + sz), 4))
    off :: chunk_stream.buf.count
    array_resize(&chunk_stream.buf, off + size)
    data :: runtime.resizable(&chunk_stream.buf).data
    cast[ptr[mut i32]](cast[mut rawptr](data + off))^ = cast[i32](size)
    return cast[ptr[mut T]](cast[mut rawptr](data + off + CHUNK_STREAM_HDR_SZ))
}

/**
 * ImChunkStream::begin: the first chunk, or null for an empty stream. Upstream tests for no memory rather than none
 * used, the same thing as its clear frees the memory.
 */
chunk_stream_begin :: fn[T](chunk_stream : ptr[mut ImChunkStream[T]]) -> ptr[mut T]? {
    if chunk_stream.buf.count == 0 {
        return null
    }
    return cast[ptr[mut T]](cast[mut rawptr](runtime.resizable(&chunk_stream.buf).data + CHUNK_STREAM_HDR_SZ))
}

chunk_stream_next_chunk :: fn[T](chunk_stream : ptr[mut ImChunkStream[T]], p : ptr[mut T]) -> ptr[mut T]? {
    off :: cast[usize](chunk_stream_offset_from_ptr(chunk_stream, p))
    next :: off + cast[usize](chunk_stream_chunk_size(chunk_stream, p))
    if next == chunk_stream.buf.count + CHUNK_STREAM_HDR_SZ {
        return null
    }
    assert(next < chunk_stream.buf.count, "ImChunkStream::next_chunk: past the end")
    return chunk_stream_ptr_from_offset(chunk_stream, cast[i32](next))
}

chunk_stream_chunk_size :: fn[T](chunk_stream : ptr[mut ImChunkStream[T]], p : ptr[T]) -> i32 {
    return cast[ptr[i32]](cast[rawptr](p) - CHUNK_STREAM_HDR_SZ)^
}

/** ImChunkStream::end: just past the last chunk, which isn't one to read; null before the stream has memory. */
chunk_stream_end :: fn[T](chunk_stream : ptr[mut ImChunkStream[T]]) -> ptr[mut T]? {
    data :: runtime.resizable(&chunk_stream.buf).data
    if data == null {
        return null
    }
    return cast[ptr[mut T]](cast[mut rawptr](data + chunk_stream.buf.count))
}

chunk_stream_offset_from_ptr :: fn[T](chunk_stream : ptr[mut ImChunkStream[T]], p : ptr[T]) -> i32 {
    data :: cast[usize](runtime.resizable(&chunk_stream.buf).data)
    at :: cast[usize](p)
    assert(at >= data + CHUNK_STREAM_HDR_SZ && at < data + chunk_stream.buf.count, "ImChunkStream: not a chunk of it")
    return cast[i32](at - data)
}

chunk_stream_ptr_from_offset :: fn[T](chunk_stream : ptr[mut ImChunkStream[T]], off : i32) -> ptr[mut T] {
    assert(off >= 4 && cast[usize](off) < chunk_stream.buf.count, "ImChunkStream::ptr_from_offset: no such chunk")
    return cast[ptr[mut T]](cast[mut rawptr](runtime.resizable(&chunk_stream.buf).data + cast[usize](off)))
}

chunk_stream_swap :: fn[T](chunk_stream : ptr[mut ImChunkStream[T]], rhs : ptr[mut ImChunkStream[T]]) {
    kept :: rhs.buf
    rhs.buf = chunk_stream.buf
    chunk_stream.buf = kept
}

/*
 * Helper: ImGuiTextIndex
 * Maintain a line index for a text buffer. This is a strong candidate to be moved into the public API.
 */
ImGuiTextIndex :: struct {
    offsets : i32[..],
    /** Because we don't own text buffer we need to maintain end_offset (may bake in LineOffsets?) */
    end_offset : i32,
}

text_index_clear :: fn(g : ptr[mut ImGuiContext], text_index : ptr[mut ImGuiTextIndex]) {
    array_free(&text_index.offsets)
    text_index.end_offset = 0
}

text_index_size :: fn(text_index : ptr[mut ImGuiTextIndex]) -> i32 {
    return cast[i32](text_index.offsets.count)
}

/**
 * ImGuiTextIndex::get_line_begin: where line n starts.
 *
 * @param base The text indexed, from its first byte.
 * @param n The line, from 0 to text_index_size less 1; 0 for a text with no lines.
 * @return The rest of base from the line's first byte, upstream's pointer as the port gives one (README, Writing the
 *     Code); base.count less its count is the offset.
 */
text_index_get_line_begin :: fn(text_index : ptr[mut ImGuiTextIndex], base : string, n : i32) -> string {
    off :: if text_index.offsets.count != 0 { text_index_offset(text_index, n) } else { 0 }
    return string_rest(base, off)
}

/**
 * ImGuiTextIndex::get_line_end: where line n ends, at its '\n' or at the end of what's indexed.
 *
 * @param base The text indexed, from its first byte.
 * @param n The line, from 0 to text_index_size less 1.
 * @return The rest of base from the line's end, its '\n' first; base.count less its count is the offset.
 */
text_index_get_line_end :: fn(text_index : ptr[mut ImGuiTextIndex], base : string, n : i32) -> string {
    next :: cast[usize](n + 1)
    off :: if n + 1 >= 0 && next < text_index.offsets.count {
        text_index_offset(text_index, n + 1) - 1
    }
    else {
        text_index.end_offset
    }
    return string_rest(base, off)
}

/** The offset line n starts at, which has to be one of the index's. */
text_index_offset :: fn(text_index : ptr[ImGuiTextIndex], n : i32) -> i32 {
    at :: cast[usize](n)
    assert(n >= 0 && at < text_index.offsets.count, "ImGuiTextIndex: no such line")
    // Bounds: the assert's at < count
    if at >= text_index.offsets.count {
        return 0
    }
    return text_index.offsets[at]
}

/**
 * The rest of a text from a byte offset: upstream's text + off, as a string. The port's own.
 *
 * @param text The text.
 * @param off The offset, from 0 to text.count; past either end, the nearest is taken, as upstream would read memory
 *     that isn't the text's.
 * @return text from off to its end; its count is text.count less off.
 */
string_rest :: fn(text : string, off : i32) -> string {
    at :: cast[usize](max(off, 0))
    if at >= text.count {
        return text[text.count..]
    }
    return text[at..]
}

// [Internal] Types
ImGuiTextFilterItem :: struct {
    /**
     * Offset within parent's buffer, its input_buf. Upstream's is a pointer into it, which a copy of the filter, as
     * make_text_filter gives, would leave pointing into the old one's.
     */
    begin : i32,
    /** Length of text (non-zero terminated) */
    len : i32,
    /** Number of consecutive items forming an end chain. >0 when beginning of an AND chain, =0 otherwise. */
    count_include : i16,
    /** Storage for multi-sources versions of PassFilter(). Unused by core library. */
    match_includes_mask : u16,
}

/*
 * Helper: ImGuiPackedDate (sizeof() == 2)
 * Store a date in a way that is efficient to read/write in text form. If we stored e.g. number of days since Epoch we'd
 * need costlier back and forth. This is specifically designed to be able to prune old .ini data.
 */
ImGuiPackedDate :: struct {
    /** Year since 2000      // We can change to another offset e.g. 1970 but this is easier to watch in debugger. */
    year : u16,
    /** Month (1-12) */
    month : u16,
    /** Day (1-31) */
    day : u16,
}

/** ImGuiPackedDate(int yyyymmdd): Pack; upstream's bitfields keep the low 7, 4 and 5 bits, as these do. */
make_packed_date :: fn(yyyymmdd : i32) -> ImGuiPackedDate {
    return ImGuiPackedDate.{
        year = cast[u16](((yyyymmdd / 10000) - 2000) & 0x7F),
        month = cast[u16](((yyyymmdd / 100) % 100) & 0x0F),
        day = cast[u16]((yyyymmdd % 100) & 0x1F),
    }
}

packed_date_is_valid :: fn(packed_date : ptr[mut ImGuiPackedDate]) -> bool {
    return packed_date.year != 0 && packed_date.month != 0 && packed_date.day != 0
}

/** Unpack */
packed_date_unpack :: fn(packed_date : ptr[ImGuiPackedDate]) -> i32 {
    if packed_date.year != 0 && packed_date.month != 0 && packed_date.day != 0 {
        return ((cast[i32](packed_date.year) + 2000) * 10000)
            + (cast[i32](packed_date.month) * 100)
            + cast[i32](packed_date.day)
    }
    return 0
}

/** FIXME-OPT: Stupid but enough for what we do with it. */
packed_date_subtract_months :: fn(packed_date : ptr[mut ImGuiPackedDate], m : i32) {
    left := m
    loop {
        // Upstream's 7-bit year wraps below 0, as these bits do
        if packed_date.month == 1 {
            packed_date.year = (packed_date.year - 1) & 0x7F
        }
        packed_date.month = if packed_date.month == 1 { 12 } else { packed_date.month - 1 }
        left -= 1
    }
    while left > 0
}

/** ImRsqrt: one over the square root; upstream's precise form, as Hemera's square root is correctly rounded. */
im_rsqrt :: fn(x : f32) -> f32 {
    return 1.0 / intrinsics.square_root(x)
}

// [SECTION] ImDrawList support

// Upstream's macro IM_ROUNDUP_TO_EVEN(_V): not generated.

IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MIN :: 4

IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MAX :: 512

/** IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_CALC: how many segments keep a circle within max_error of round. */
im_drawlist_circle_auto_segment_calc :: fn(radius : f32, max_error : f32) -> i32 {
    segments :: cast[i32](intrinsics.ceil(IM_PI / math.acos(1 - min(max_error, radius) / radius)))
    even :: ((segments + 1) / 2) * 2
    return clamp(even, IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MIN, IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MAX)
}

// Raw equation from im_drawlist_circle_auto_segment_calc rewritten for 'r' and 'error'.
/** IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_CALC_R: the radius at which n segments are max_error from round. */
im_drawlist_circle_auto_segment_calc_r :: fn(n : f32, max_error : f32) -> f32 {
    return max_error / (1 - math.cos(IM_PI / max(n, IM_PI)))
}

// Upstream's macro IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_CALC_ERROR(_N,_RAD): not generated.

IM_DRAWLIST_ARCFAST_TABLE_SIZE :: (48)

IM_DRAWLIST_ARCFAST_SAMPLE_MAX :: IM_DRAWLIST_ARCFAST_TABLE_SIZE

IM_DRAWLIST_TEX_LINES_WIDTH_MAX :: (32)

IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH :: (4)

IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT :: (4)

IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX :: (16)

IM_DRAWLIST_TEX_CORNERS_THICKNESS_MAX :: (4)

IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT :: ((IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH - 1)
    * IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT
    + 1)

/*
 * Data shared between all ImDrawList instances
 * Conceptually this could have been called e.g. ImDrawListSharedContext
 * Typically one ImGui context would create and maintain one of these.
 * You may want to create your own instance if you try to use ImDrawList completely without ImGui. In that case, watch
 * out for future changes to this structure.
 */
ImDrawListSharedData :: struct {
    /** UV of white pixel in the atlas (== font_atlas.tex_uv_white_pixel) */
    tex_uv_white_pixel : ImVec2,
    /** UV of anti-aliased lines in the atlas (== font_atlas.builder.tex_uv_lines) */
    tex_uv_lines : ptr[ImVec4[DRAWLIST_TEX_LINES_COUNT]]?, // Upstream: const ImVec4*; a pointer to the builder's whole array, so indexing it is bounds checked
    /** UV of rounded corner (== font_atlas.builder.tex_uv_corners) */
    tex_uv_corners : ptr[ImVec4[DRAWLIST_TEX_CORNERS_COUNT]]?, // Upstream: const ImVec4*; as tex_uv_lines
    /** Current font atlas */
    font_atlas : ptr[mut ImFontAtlas]?,
    /** Current font (used for simplified AddText overload) */
    font : ptr[mut ImFont]?,
    /** Current font size (used for simplified AddText overload) */
    font_size : f32,
    /** Current font scale (== font_size / font.font_size) */
    font_scale : f32,
    /** Tessellation tolerance when using PathBezierCurveTo() */
    curve_tessellation_max_error : f32,
    /** Number of circle segments to use per pixel of radius for AddCircle() etc */
    circle_tessellation_max_error : f32,
    /**
     * Initial flags at the beginning of the frame (it is possible to alter flags on a per-drawlist basis afterwards)
     */
    initial_draw_flags : ImDrawFlags,
    /** Value for PushClipRectFullscreen() */
    clip_rect_fullscreen : ImVec4,
    /** Temporary write buffer */
    temp_buffer : ImVec2[..],
    /** All draw lists associated to this ImDrawListSharedData */
    draw_lists : ptr[mut ImDrawList][..],
    /**
     * [OPTIONAL] Link to Dear ImGui context. 99% of ImDrawList/ImFontAtlas can function without an ImGui context, but
     * this facilitate handling one legacy edge case.
     */
    context_ : ptr[mut ImGuiContext]?,
    /** Sample points on the quarter of the circle. */
    arc_fast_vtx : ImVec2[IM_DRAWLIST_ARCFAST_TABLE_SIZE],
    /** Cutoff radius after which arc drawing will fallback to slower PathArcTo() */
    arc_fast_radius_cutoff : f32,
    /** Precomputed segment count for given radius before we calculate it dynamically (to avoid calculation overhead) */
    circle_segment_counts : u8[64],
    /*
     * The port's own scratch. Upstream reinterprets temp_buffer's memory as floats (the squared lengths
     * _AddPolyline() and AddConvexPolyFilled() keep after the normals) and as ImTriangulator's nodes and node pointers;
     * Hemera can't view one array's memory as another type's without raw pointers, which the bounds checks can't
     * follow, so each has an array of its own type.
     */
    /** Squared segment lengths, beside the normals in temp_buffer. */
    temp_sqr_lengths : f32[..],
    /** ImTriangulator's nodes. */
    temp_triangulator_nodes : ImTriangulatorNode[..],
    /** ImTriangulator's ears then reflexes, points_count of each. */
    temp_triangulator_node_ptrs : Optional[ptr[mut ImTriangulatorNode]][..],
}

// Upstream's ImDrawListSharedData() does more than set fields: make_draw_list_shared_data.
/** ImDrawListSharedData(): the arc table. */
make_draw_list_shared_data :: fn() -> ImDrawListSharedData {
    data := ImDrawListSharedData.{}
    for i in 0..<IM_DRAWLIST_ARCFAST_TABLE_SIZE {
        a :: (cast[f32](i) * 2 * IM_PI) / cast[f32](IM_DRAWLIST_ARCFAST_TABLE_SIZE)
        data.arc_fast_vtx[i] = f32.[math.cos(a), math.sin(a)]
    }
    return data
}

ImDrawDataBuilder :: struct {
    /** Pointers to global layers for: regular, tooltip. LayersP[0] is owned by draw_data. */
    layers : Optional[ptr[mut ptr[mut ImDrawList][..]]][2],
    layer_data1 : ptr[mut ImDrawList][..],
}

ImFontStackData :: struct {
    font : ptr[mut ImFont]?,
    /** ~~ style.font_size_base */
    font_size_before_scaling : f32,
    /** ~~ g.font_size */
    font_size_after_scaling : f32,
}

/** How many baked line widths there are: every whole width to WIDTH_MAX, then the detailed ones. */
DRAWLIST_TEX_LINES_COUNT :: IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT

/** How many baked corners there are: each rounding to ROUNDING_MAX, for each thickness to THICKNESS_MAX. */
DRAWLIST_TEX_CORNERS_COUNT :: IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX * IM_DRAWLIST_TEX_CORNERS_THICKNESS_MAX

// [SECTION] Style support

ImGuiCol_TextMixedValue :: ImGuiCol.TextDisabled

ImGuiStyleVarInfo :: struct {
    /** 1+ */
    count : u32,
    data_type : ImGuiDataType,
    /** Offset in parent structure */
    offset : u32,
}

style_var_info_get_var_ptr :: fn(style_var_info : ptr[ImGuiStyleVarInfo], parent : rawptr) -> rawptr {
    return parent + cast[usize](style_var_info.offset)
}

// Stacked color modifier, backup of modified data so we can restore it
ImGuiColorMod :: struct {
    col : ImGuiCol,
    backup_value : ImVec4,
}

// Stacked style modifier, backup of modified data so we can restore it. Data type inferred from the variable.
ImGuiStyleMod :: struct {
    var_idx : ImGuiStyleVar,
    using union_ : ImGuiStyleModUnion,
}

/** ImGuiStyleModUnion: the members of ImGuiStyleMod's anonymous union, upstream's. */
ImGuiStyleModUnion :: struct #union {
    backup_int : i32[2],
    backup_float : f32[2],
}

// [SECTION] Data types support

ImGuiDataTypeStorage :: struct {
    /** Opaque storage to fit any data up to ImGuiDataType_COUNT */
    data : u8[8],
}

// Type information associated to one ImGuiDataType. Retrieve with DataTypeGetInfo().
ImGuiDataTypeInfo :: struct {
    /** Size in bytes */
    size : usize,
    /** Short descriptive name for the type, for debugging */
    name : string,
    /** Default printf format for the type */
    print_fmt : string,
    /** Default scanf format for the type */
    scan_fmt : string,
}

/*
 * Extend ImGuiDataType_
 * ImGuiDataTypePrivate_'s members are in ImGuiDataType, in api.hsc.
 */

// [SECTION] Widgets support: flags, enums, data structures

/*
 * Extend ImGuiItemFlags
 * - input: PushItemFlag() manipulates g.CurrentItemFlags, g.NextItemData.ItemFlags, ItemAdd() calls may add extra flags
 *   too.
 * - output: stored in g.LastItemData.ItemFlags
 */
/** false     // [ALPHA] Allow hovering interactions but underlying value is not changed. */
ImGuiItemFlags_ReadOnly : ImGuiItemFlags : 1 << 11
/** false     // Disable hoverable check in item_hoverable */
ImGuiItemFlags_NoWindowHoverableCheck : ImGuiItemFlags : 1 << 13
/** false     // Allow being overlapped by another widget. Not-hovered to Hovered transition deferred by a frame. */
ImGuiItemFlags_AllowOverlap : ImGuiItemFlags : 1 << 14
/**
 * false     // Nav keyboard/gamepad mode doesn't disable hover highlight (behave as if
 * nav_highlight_item_under_nav==false).
 */
ImGuiItemFlags_NoNavDisableMouseHover : ImGuiItemFlags : 1 << 15
/** false     // Skip calling mark_item_edited */
ImGuiItemFlags_NoMarkEdited : ImGuiItemFlags : 1 << 16
/**
 * false     // [EXPERIMENTAL: Not very well specced] Clicking doesn't take focus. Automatically sets
 * ImGuiButtonFlags_NoFocus + ImGuiButtonFlags_NoNavFocus in button_behavior.
 */
ImGuiItemFlags_NoFocus : ImGuiItemFlags : 1 << 17
/**
 * false     // [WIP] Auto-activate input mode when tab focused. Currently only used and supported by a few items before
 * it becomes a generic feature.
 */
ImGuiItemFlags_Inputable : ImGuiItemFlags : 1 << 20
/** false     // Set by set_next_item_selection_user_data */
ImGuiItemFlags_HasSelectionUserData : ImGuiItemFlags : 1 << 21
/** false     // Set by set_next_item_selection_user_data */
ImGuiItemFlags_IsMultiSelect : ImGuiItemFlags : 1 << 22
/** Please don't change, use push_item_flag instead. */
ImGuiItemFlags_Default_ : ImGuiItemFlags : ImGuiItemFlags_AutoClosePopups | ImGuiItemFlags_LiveEditOnInputText

/*
 * Status flags for an already submitted item
 * - output: stored in g.LastItemData.StatusFlags
 */
ImGuiItemStatusFlags_None : ImGuiItemStatusFlags : 0
/**
 * Mouse position is within item rectangle (does NOT mean that the window is in correct z-order and can be hovered!,
 * this is only one part of the most-common IsItemHovered test)
 */
ImGuiItemStatusFlags_HoveredRect : ImGuiItemStatusFlags : 1 << 0
/** g.last_item_data.display_rect is valid */
ImGuiItemStatusFlags_HasDisplayRect : ImGuiItemStatusFlags : 1 << 1
/** Value exposed by item was edited in the current frame (should match the bool return value of most widgets) */
ImGuiItemStatusFlags_Edited : ImGuiItemStatusFlags : 1 << 2
/**
 * Set when selectable, tree_node reports toggling a selection. We can't report "Selected", only state changes, in
 * order to easily handle clipping with less issues.
 */
ImGuiItemStatusFlags_ToggledSelection : ImGuiItemStatusFlags : 1 << 3
/** Set when tree_node reports toggling their open state. */
ImGuiItemStatusFlags_ToggledOpen : ImGuiItemStatusFlags : 1 << 4
/** Set if the widget/group is able to provide data for the ImGuiItemStatusFlags_Deactivated flag. */
ImGuiItemStatusFlags_HasDeactivated : ImGuiItemStatusFlags : 1 << 5
/** Only valid if ImGuiItemStatusFlags_HasDeactivated is set. */
ImGuiItemStatusFlags_Deactivated : ImGuiItemStatusFlags : 1 << 6
/** Override the hovered_window test to allow cross-window hover testing. */
ImGuiItemStatusFlags_HoveredWindow : ImGuiItemStatusFlags : 1 << 7
/**
 * [WIP] Set when item is overlapping the current clipping rectangle (Used internally. Please don't use yet: API/system
 * will change as we refactor Itemadd()).
 */
ImGuiItemStatusFlags_Visible : ImGuiItemStatusFlags : 1 << 8
/** g.last_item_data.clip_rect is valid. */
ImGuiItemStatusFlags_HasClipRect : ImGuiItemStatusFlags : 1 << 9
/** g.last_item_data.shortcut valid. Set by set_next_item_shortcut -> item_add. */
ImGuiItemStatusFlags_HasShortcut : ImGuiItemStatusFlags : 1 << 10
/** Similar to ImGuiItemStatusFlags_Edited but bypassing ImGuiItemFlags_NoMarkEdited. */
ImGuiItemStatusFlags_EditedInternal : ImGuiItemStatusFlags : 1 << 11
/** Item is an openable (e.g. TreeNode) */
ImGuiItemStatusFlags_Openable : ImGuiItemStatusFlags : 1 << 20
/** Opened status */
ImGuiItemStatusFlags_Opened : ImGuiItemStatusFlags : 1 << 21
/** Item is a checkable (e.g. CheckBox, MenuItem) */
ImGuiItemStatusFlags_Checkable : ImGuiItemStatusFlags : 1 << 22
/** Checked status */
ImGuiItemStatusFlags_Checked : ImGuiItemStatusFlags : 1 << 23
/** Item is a text-inputable (e.g. InputText, SliderXXX, DragXXX) */
ImGuiItemStatusFlags_Inputable : ImGuiItemStatusFlags : 1 << 24

// Extend ImGuiHoveredFlags_
ImGuiHoveredFlags_DelayMask_ : ImGuiHoveredFlags : ImGuiHoveredFlags_DelayNone
    | ImGuiHoveredFlags_DelayShort
    | ImGuiHoveredFlags_DelayNormal
    | ImGuiHoveredFlags_NoSharedDelay
ImGuiHoveredFlags_AllowedMaskForIsWindowHovered : ImGuiHoveredFlags : ImGuiHoveredFlags_ChildWindows
    | ImGuiHoveredFlags_RootWindow
    | ImGuiHoveredFlags_AnyWindow
    | ImGuiHoveredFlags_NoPopupHierarchy
    | ImGuiHoveredFlags_DockHierarchy
    | ImGuiHoveredFlags_AllowWhenBlockedByPopup
    | ImGuiHoveredFlags_AllowWhenBlockedByActiveItem
    | ImGuiHoveredFlags_ForTooltip
    | ImGuiHoveredFlags_Stationary
ImGuiHoveredFlags_AllowedMaskForIsItemHovered : ImGuiHoveredFlags : ImGuiHoveredFlags_AllowWhenBlockedByPopup
    | ImGuiHoveredFlags_AllowWhenBlockedByActiveItem
    | ImGuiHoveredFlags_AllowWhenOverlapped
    | ImGuiHoveredFlags_AllowWhenDisabled
    | ImGuiHoveredFlags_NoNavOverride
    | ImGuiHoveredFlags_ForTooltip
    | ImGuiHoveredFlags_Stationary
    | ImGuiHoveredFlags_DelayMask_

// Extend ImGuiInputTextFlags_
/** For internal use by input_text_multiline */
ImGuiInputTextFlags_Multiline : ImGuiInputTextFlags : 1 << 26
/** For internal use by temp_input_text, will skip calling item_add. Require bounding-box to strictly match. */
ImGuiInputTextFlags_TempInput : ImGuiInputTextFlags : 1 << 27
/** For internal use by input_scalar and temp_input_scalar */
ImGuiInputTextFlags_LocalizeDecimalPoint : ImGuiInputTextFlags : 1 << 28

// Extend ImGuiButtonFlags_
/** return true on click (mouse down event) */
ImGuiButtonFlags_PressedOnClick : ImGuiButtonFlags : 1 << 4
/** [Default] return true on click + release on same item <-- this is what the majority of Button are using */
ImGuiButtonFlags_PressedOnClickRelease : ImGuiButtonFlags : 1 << 5
/** return true on click + release even if the release event is not done while hovering the item */
ImGuiButtonFlags_PressedOnClickReleaseAnywhere : ImGuiButtonFlags : 1 << 6
/**
 * return true on release (default requires click+release). Prior to 2026/03/20 this implied
 * ImGuiButtonFlags_NoHoldingActiveId but they are separate now.
 */
ImGuiButtonFlags_PressedOnRelease : ImGuiButtonFlags : 1 << 7
/** return true on double-click (default requires click+release) */
ImGuiButtonFlags_PressedOnDoubleClick : ImGuiButtonFlags : 1 << 8
/**
 * return true when held into while we are drag and dropping another item (used by e.g. tree nodes, collapsing headers)
 */
ImGuiButtonFlags_PressedOnDragDropHold : ImGuiButtonFlags : 1 << 9
/** allow interactions even if a child window is overlapping */
ImGuiButtonFlags_FlattenChildren : ImGuiButtonFlags : 1 << 11
/**
 * vertically align button to match text baseline - button_ex only // FIXME: Should be removed and handled by
 * small_button, not possible currently because of dc.cursor_pos_prev_line
 */
ImGuiButtonFlags_AlignTextBaseLine : ImGuiButtonFlags : 1 << 15
/** disable mouse interaction if a key modifier is held */
ImGuiButtonFlags_NoKeyModsAllowed : ImGuiButtonFlags : 1 << 16
/** don't set active_id while holding the mouse (ImGuiButtonFlags_PressedOnClick only) */
ImGuiButtonFlags_NoHoldingActiveId : ImGuiButtonFlags : 1 << 17
/**
 * don't override navigation focus when activated (FIXME: this is essentially used every time an item uses
 * ImGuiItemFlags_NoNav, but because legacy specs don't requires last_item_data to be set button_behavior, we can't poll
 * g.last_item_data.item_flags)
 */
ImGuiButtonFlags_NoNavFocus : ImGuiButtonFlags : 1 << 18
/** don't report as hovered when nav focus is on this item */
ImGuiButtonFlags_NoHoveredOnFocus : ImGuiButtonFlags : 1 << 19
/**
 * don't set key/input owner on the initial click (note: mouse buttons are keys! often, the key in question will be
 * ImGuiKey.MouseLeft!)
 */
ImGuiButtonFlags_NoSetKeyOwner : ImGuiButtonFlags : 1 << 20
/**
 * don't test key/input owner when polling the key (note: mouse buttons are keys! often, the key in question will be
 * ImGuiKey.MouseLeft!)
 */
ImGuiButtonFlags_NoTestKeyOwner : ImGuiButtonFlags : 1 << 21
/** [EXPERIMENTAL: Not very well specced]. Don't focus parent window when clicking. */
ImGuiButtonFlags_NoFocus : ImGuiButtonFlags : 1 << 22
ImGuiButtonFlags_PressedOnMask_ : ImGuiButtonFlags : ImGuiButtonFlags_PressedOnClick
    | ImGuiButtonFlags_PressedOnClickRelease
    | ImGuiButtonFlags_PressedOnClickReleaseAnywhere
    | ImGuiButtonFlags_PressedOnRelease
    | ImGuiButtonFlags_PressedOnDoubleClick
    | ImGuiButtonFlags_PressedOnDragDropHold
ImGuiButtonFlags_PressedOnDefault_ : ImGuiButtonFlags : ImGuiButtonFlags_PressedOnClickRelease

// Extend ImGuiSliderFlags_
/** Should this slider be orientated vertically? */
ImGuiSliderFlags_Vertical : ImGuiSliderFlags : 1 << 20
/** Consider using g.next_item_data.item_flags |= ImGuiItemFlags_ReadOnly instead. */
ImGuiSliderFlags_ReadOnly : ImGuiSliderFlags : 1 << 21

// Extend ImGuiSelectableFlags_
ImGuiSelectableFlags_NoHoldingActiveID : ImGuiSelectableFlags : 1 << 20
/** Override button behavior to react on Click (default is Click+Release) */
ImGuiSelectableFlags_SelectOnClick : ImGuiSelectableFlags : 1 << 22
/** Override button behavior to react on Release (default is Click+Release) */
ImGuiSelectableFlags_SelectOnRelease : ImGuiSelectableFlags : 1 << 23
/**
 * Span all avail width even if we declared less for layout purpose. FIXME: We may be able to remove this (added in
 * 6251d379, 2bcafc86 for menus)
 */
ImGuiSelectableFlags_SpanAvailWidth : ImGuiSelectableFlags : 1 << 24
/** Set Nav/Focus ID on mouse hover (used by MenuItem) */
ImGuiSelectableFlags_SetNavIdOnHover : ImGuiSelectableFlags : 1 << 25
/** Disable padding each side with item_spacing * 0.5f */
ImGuiSelectableFlags_NoPadWithHalfSpacing : ImGuiSelectableFlags : 1 << 26
/**
 * Don't set key/input owner on the initial click (note: mouse buttons are keys! often, the key in question will be
 * ImGuiKey.MouseLeft!)
 */
ImGuiSelectableFlags_NoSetKeyOwner : ImGuiSelectableFlags : 1 << 27

// Extend ImGuiTreeNodeFlags_
/** Don't claim nav focus when interacting with this item (#8551) */
ImGuiTreeNodeFlags_NoNavFocus : ImGuiTreeNodeFlags : 1 << 27
/** FIXME-WIP: Hard-coded for collapsing_header */
ImGuiTreeNodeFlags_ClipLabelForTrailingButton : ImGuiTreeNodeFlags : 1 << 28
/** FIXME-WIP: Turn Down arrow into an Up arrow, for reversed trees (#6517) */
ImGuiTreeNodeFlags_UpsideDownArrow : ImGuiTreeNodeFlags : 1 << 29
ImGuiTreeNodeFlags_OpenOnMask_ : ImGuiTreeNodeFlags : ImGuiTreeNodeFlags_OpenOnDoubleClick
    | ImGuiTreeNodeFlags_OpenOnArrow
ImGuiTreeNodeFlags_DrawLinesMask_ : ImGuiTreeNodeFlags : ImGuiTreeNodeFlags_DrawLinesNone
    | ImGuiTreeNodeFlags_DrawLinesFull
    | ImGuiTreeNodeFlags_DrawLinesToNodes

ImGuiSeparatorFlags_None : ImGuiSeparatorFlags : 0
/** Axis default to current layout type, so generally Horizontal unless e.g. in a menu bar */
ImGuiSeparatorFlags_Horizontal : ImGuiSeparatorFlags : 1 << 0
ImGuiSeparatorFlags_Vertical : ImGuiSeparatorFlags : 1 << 1
/** Make separator cover all columns of a legacy columns set. */
ImGuiSeparatorFlags_SpanAllColumns : ImGuiSeparatorFlags : 1 << 2

/*
 * Flags for FocusWindow(). This is not called ImGuiFocusFlags to avoid confusion with public-facing ImGuiFocusedFlags.
 * FIXME: Once we finishing replacing more uses of GetTopMostPopupModal()+IsWindowWithinBeginStackOf()
 * and FindBlockingModal() with this, we may want to change the flag to be opt-out instead of opt-in.
 */
ImGuiFocusRequestFlags_None : ImGuiFocusRequestFlags : 0
/** Find last focused child (if any) and focus it instead. */
ImGuiFocusRequestFlags_RestoreFocusedChild : ImGuiFocusRequestFlags : 1 << 0
/** Do not set focus if the window is below a modal. */
ImGuiFocusRequestFlags_UnlessBelowModal : ImGuiFocusRequestFlags : 1 << 1

ImGuiTextFlags_None : ImGuiTextFlags : 0
ImGuiTextFlags_NoWidthForLargeClippedText : ImGuiTextFlags : 1 << 0

ImGuiTooltipFlags_None : ImGuiTooltipFlags : 0
/** Clear/ignore previously submitted tooltip (defaults to append) */
ImGuiTooltipFlags_OverridePrevious : ImGuiTooltipFlags : 1 << 1

/*
 * FIXME: this is in development, not exposed/functional as a generic feature yet.
 * Horizontal/Vertical enums are fixed to 0/1 so they may be used to index ImVec2
 */
ImGuiLayoutType :: enum #backed_by(u32) {
    Horizontal,
    Vertical,
}

// Flags for LogBegin() text capturing function
ImGuiLogFlags_None            : ImGuiLogFlags : 0
ImGuiLogFlags_OutputTTY       : ImGuiLogFlags : 1 << 0
ImGuiLogFlags_OutputFile      : ImGuiLogFlags : 1 << 1
ImGuiLogFlags_OutputBuffer    : ImGuiLogFlags : 1 << 2
ImGuiLogFlags_OutputClipboard : ImGuiLogFlags : 1 << 3
ImGuiLogFlags_OutputMask_     : ImGuiLogFlags : ImGuiLogFlags_OutputTTY
    | ImGuiLogFlags_OutputFile
    | ImGuiLogFlags_OutputBuffer
    | ImGuiLogFlags_OutputClipboard

// X/Y enums are fixed to 0/1 so they may be used to index ImVec2
ImGuiAxis :: enum #backed_by(u32) {
    X,
    Y,
    /** Upstream: -1; Hemera's enums are unsigned, so it's after the rest. */
    None,
}

ImGuiPlotType :: enum #backed_by(u32) {
    Lines,
    Histogram,
}

// Storage data for BeginComboPreview()/EndComboPreview()
ImGuiComboPreviewData :: struct {
    preview_rect                      : ImRect,
    backup_cursor_pos                 : ImVec2,
    backup_cursor_max_pos             : ImVec2,
    backup_cursor_pos_prev_line       : ImVec2,
    backup_prev_line_text_base_offset : f32,
    backup_work_rect_max_x            : f32,
    backup_content_rect_max_x         : f32,
    backup_layout                     : ImGuiLayoutType,
    within_preview                    : i32,
}

// Stacked storage data for BeginGroup()/EndGroup()
ImGuiGroupData :: struct {
    window_id                         : ImGuiID,
    backup_cursor_pos                 : ImVec2,
    backup_cursor_max_pos             : ImVec2,
    backup_cursor_pos_prev_line       : ImVec2,
    backup_indent                     : ImVec1,
    backup_group_offset               : ImVec1,
    backup_curr_line_size             : ImVec2,
    backup_curr_line_text_base_offset : f32,
    backup_active_id_is_alive         : ImGuiID,
    backup_any_id_has_been_edited_this_frame : bool,
    backup_deactivated_id_is_alive           : bool,
    backup_hovered_id_is_alive               : bool,
    backup_is_same_line                      : bool,
    emit_item : bool,
}

/*
 * Simple column measurement, currently used for MenuItem() only.. This is very short-sighted/throw-away code and NOT a
 * generic helper.
 */
ImGuiMenuColumns :: struct {
    total_width : u32,
    next_total_width : u32,
    spacing : u16,
    /** Always zero for now */
    offset_icon : u16,
    /** Offsets are locked in Update() */
    offset_label : u16,
    offset_shortcut : u16,
    offset_mark : u16,
    /** Width of:   Icon, Label, Shortcut, Mark  (accumulators for current frame) */
    widths : u16[4],
}

/*
 * Internal temporary state for deactivating InputText() instances.
 * Store as part of ImGuiDeactivatedItemData?
 */
ImGuiInputTextDeactivatedState :: struct {
    /** widget id owning the text state (which just got deactivated) */
    id : ImGuiID,
    elapse_frame : i32,
    /** text buffer */
    text_a : u8[..],
}

input_text_deactivated_state_clear_free_memory :: fn(
    input_text_deactivated_state : ptr[mut ImGuiInputTextDeactivatedState]
) {
    input_text_deactivated_state.id = 0
    input_text_deactivated_state.elapse_frame = 0
    runtime.array_free(&input_text_deactivated_state.text_a)
}

IMSTB_TEXTEDIT_GETWIDTH_NEWLINE :: (-1.0)

IMSTB_TEXTEDIT_UNDOSTATECOUNT :: 99

IMSTB_TEXTEDIT_UNDOCHARCOUNT :: 999

ImStbTexteditState :: alias STB_TexteditState

/*
 * Internal state of the currently focused/edited text input box
 * For a given item ID, access with ImGui::GetInputTextState()
 */
ImGuiInputTextState :: struct {
    /** parent UI context (needs to be set explicitly by parent). */
    ctx : ptr[mut ImGuiContext],
    /** State for stb_textedit.h. Upstream's constructor allocates it: whoever makes the state must. */
    stb : ptr[mut ImStbTexteditState],
    /** copy of input_text flags. may be used to check if e.g. ImGuiInputTextFlags_Password is set. */
    flags : ImGuiInputTextFlags,
    /** widget id owning the text state */
    id : ImGuiID,
    /** UTF-8 length of the string in text_a (in bytes) */
    text_len : i32,
    /**
     * == text_a.data unless read-only, in which case == buf passed to input_text. For _ReadOnly fields, pointer will be
     * null outside the input_text call.
     */
    text_src : string,
    /**
     * main UTF8 buffer. text_a.size is a buffer size! Should always be >= buf_size passed by user (and of course >=
     * CurLenA + 1).
     */
    text_a : u8[..],
    /**
     * value to revert to when pressing Escape = backup of end-user buffer at the time of focus (in UTF-8, unaltered)
     */
    text_to_revert_to : u8[..],
    /** temporary storage for callback to support automatic reconcile of undo-stack */
    callback_text_backup : u8[..],
    /** end-user buffer capacity (include zero terminator) */
    buf_capacity : i32,
    /** horizontal offset (managed manually) + vertical scrolling (pulled from child window's own Scroll.y) */
    scroll : ImVec2,
    /** last line count (solely for debugging) */
    line_count : i32,
    /** word-wrapping width */
    wrap_width : f32,
    /** timer for cursor blink, reset on every user action so the cursor reappears immediately */
    cursor_anim : f32,
    /** set when we want scrolling to follow the current cursor position (not always!) */
    cursor_follow : bool,
    /** set when we want scrolling to be centered over the cursor position (while resizing a word-wrapping field) */
    cursor_center_y : bool,
    /** after a double-click to select all, we ignore further mouse drags to update selection */
    selected_all_mouse_lock : bool,
    /** edited since activated */
    edited_before : bool,
    /** edited this frame */
    edited_this_frame : bool,
    validated_this_frame : bool,
    /** force a reload of user buf so it may be modified externally. may be automatic in future version. */
    want_reload_user_buf : bool,
    /**
     * ImGuiDir.Left or ImGuiDir.Right. track last movement direction so when cursor cross over a word-wrapping
     * boundaries we can display it on either line depending on last move.s
     */
    last_move_direction_lr : i8,
    reload_selection_start : i32,
    reload_selection_end : i32,
    /**
     * The port's own: a read-only field's text, copied from the user's buf during its call with a 0 after it, which
     * text_src views there. Upstream points TextSrc at buf itself (a field of the context can't view a caller's
     * buffer here), and leaves TextA as it is, as this copy does.
     */
    read_only_text : u8[..],
}

input_text_state_clear_text :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    input_text_state.text_len = 0
    // Bounds: upstream writes TextA[0] trusting the state was set up
    if input_text_state.text_a.count > 0 {
        input_text_state.text_a[0] = 0
    }
    input_text_state_cursor_clamp(input_text_state)
}

input_text_state_clear_free_memory :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    runtime.array_free(&input_text_state.text_a)
    runtime.array_free(&input_text_state.text_to_revert_to)
}

/** ImGuiInputTextState::GetText: the text edited, text_a's first text_len bytes; empty when there's none. */
input_text_state_get_text :: fn(input_text_state : ptr[mut ImGuiInputTextState]) -> string {
    text_a :: input_text_state.text_a
    return string_of_bytes(text_a[0..<min(cast[usize](max(input_text_state.text_len, 0)), text_a.count)])
}

ImGuiWindowRefreshFlags_None : ImGuiWindowRefreshFlags : 0
/** [EXPERIMENTAL] Try to keep existing contents, USER MUST NOT HONOR BEGIN() RETURNING FALSE AND NOT APPEND. */
ImGuiWindowRefreshFlags_TryToAvoidRefresh : ImGuiWindowRefreshFlags : 1 << 0
/** [EXPERIMENTAL] Always refresh on hover */
ImGuiWindowRefreshFlags_RefreshOnHover : ImGuiWindowRefreshFlags : 1 << 1
/** [EXPERIMENTAL] Always refresh on focus */
ImGuiWindowRefreshFlags_RefreshOnFocus : ImGuiWindowRefreshFlags : 1 << 2

ImGuiWindowBgClickFlags_None : ImGuiWindowBgClickFlags : 0
/** Click on bg/void + drag to move window. Cleared by default when using io.config_windows_move_from_title_bar_only. */
ImGuiWindowBgClickFlags_Move : ImGuiWindowBgClickFlags : 1 << 0

ImGuiNextWindowDataFlags_None                : ImGuiNextWindowDataFlags : 0
ImGuiNextWindowDataFlags_HasPos              : ImGuiNextWindowDataFlags : 1 << 0
ImGuiNextWindowDataFlags_HasSize             : ImGuiNextWindowDataFlags : 1 << 1
ImGuiNextWindowDataFlags_HasContentSize      : ImGuiNextWindowDataFlags : 1 << 2
ImGuiNextWindowDataFlags_HasCollapsed        : ImGuiNextWindowDataFlags : 1 << 3
ImGuiNextWindowDataFlags_HasSizeConstraint   : ImGuiNextWindowDataFlags : 1 << 4
ImGuiNextWindowDataFlags_HasFocus            : ImGuiNextWindowDataFlags : 1 << 5
ImGuiNextWindowDataFlags_HasBgAlpha          : ImGuiNextWindowDataFlags : 1 << 6
ImGuiNextWindowDataFlags_HasScroll           : ImGuiNextWindowDataFlags : 1 << 7
ImGuiNextWindowDataFlags_HasWindowFlags      : ImGuiNextWindowDataFlags : 1 << 8
ImGuiNextWindowDataFlags_HasChildFlags       : ImGuiNextWindowDataFlags : 1 << 9
ImGuiNextWindowDataFlags_HasRefreshPolicy    : ImGuiNextWindowDataFlags : 1 << 10
ImGuiNextWindowDataFlags_HasAllowResizeFlags : ImGuiNextWindowDataFlags : 1 << 11
ImGuiNextWindowDataFlags_HasViewport         : ImGuiNextWindowDataFlags : 1 << 12
ImGuiNextWindowDataFlags_HasDock             : ImGuiNextWindowDataFlags : 1 << 13
ImGuiNextWindowDataFlags_HasWindowClass      : ImGuiNextWindowDataFlags : 1 << 14

// Storage for SetNexWindow** functions
ImGuiNextWindowData :: struct {
    has_flags        : ImGuiNextWindowDataFlags,
    pos_cond         : ImGuiCond,
    size_cond        : ImGuiCond,
    collapsed_cond   : ImGuiCond,
    dock_cond        : ImGuiCond,
    pos_val          : ImVec2,
    pos_pivot_val    : ImVec2,
    size_val         : ImVec2,
    content_size_val : ImVec2,
    scroll_val       : ImVec2,
    /** Flags to set. Use set_next_window_flags! */
    window_flags_set : ImGuiWindowFlags,
    window_flags_clear : ImGuiWindowFlags,
    /** Flags to set. Use set_next_window_child_flags. */
    child_flags_set         : ImGuiChildFlags,
    child_flags_clear       : ImGuiChildFlags,
    pos_undock              : bool,
    collapsed_val           : bool,
    size_constraint_rect    : ImRect,
    size_callback           : ImGuiSizeCallback?,
    size_callback_user_data : rawptr,
    /** Override background alpha */
    bg_alpha_val : f32,
    viewport_id  : ImGuiID,
    dock_id      : ImGuiID,
    window_class : ImGuiWindowClass,
    /**
     * (Always on) This is not exposed publicly, so we don't clear it and it doesn't have a corresponding flag (could
     * we? for consistency?)
     */
    menu_bar_offset_min_val : ImVec2,
    refresh_flags_val : ImGuiWindowRefreshFlags,
    allow_resize_flags_val : i32,
}

/** ImGuiNextWindowData::ClearFlags: what SetNextWindow* asked for, taken by the Begin it was for. */
next_window_data_clear_flags :: fn(next_window_data : ptr[mut ImGuiNextWindowData]) {
    next_window_data.has_flags = ImGuiNextWindowDataFlags_None
}

ImGuiNextItemDataFlags_None           : ImGuiNextItemDataFlags : 0
ImGuiNextItemDataFlags_HasWidth       : ImGuiNextItemDataFlags : 1 << 0
ImGuiNextItemDataFlags_HasOpen        : ImGuiNextItemDataFlags : 1 << 1
ImGuiNextItemDataFlags_HasShortcut    : ImGuiNextItemDataFlags : 1 << 2
ImGuiNextItemDataFlags_HasRefVal      : ImGuiNextItemDataFlags : 1 << 3
ImGuiNextItemDataFlags_HasStorageID   : ImGuiNextItemDataFlags : 1 << 4
ImGuiNextItemDataFlags_HasColorMarker : ImGuiNextItemDataFlags : 1 << 5

ImGuiNextItemData :: struct {
    /** Called has_flags instead of Flags to avoid mistaking this */
    has_flags : ImGuiNextItemDataFlags,
    /** Currently only tested/used for ImGuiItemFlags_AllowOverlap and ImGuiItemFlags_HasSelectionUserData. */
    item_flags_set : ImGuiItemFlags,
    /** Set by set_next_item_selection_user_data */
    focus_scope_id : ImGuiID,
    /**
     * Set by set_next_item_selection_user_data (note that NULL/0 is a valid value, we use -1 ==
     * ImGuiSelectionUserData_Invalid to mark invalid values)
     */
    selection_user_data : ImGuiSelectionUserData = -1,
    /** Set by set_next_item_width */
    width : f32,
    /** Set by set_next_item_shortcut */
    shortcut : ImGuiKeyChord,
    /** Set by set_next_item_shortcut */
    shortcut_flags : ImGuiInputFlags,
    /** Set by set_next_item_open */
    open_val : bool,
    /** Set by set_next_item_open */
    open_cond : u8,
    /** Not exposed yet, for ImGuiInputTextFlags_ParseEmptyAsRefVal */
    ref_val : ImGuiDataTypeStorage,
    /** Set by set_next_item_storage_id */
    storage_id : ImGuiID,
    /**
     * Set by set_next_item_color_marker. Not exposed yet, supported by DragScalar,SliderScalar and for
     * ImGuiSliderFlags_ColorMarkers.
     */
    color_marker : u32,
}

// Also cleared manually by ItemAdd()!
next_item_data_clear_flags :: fn(next_item_data : ptr[mut ImGuiNextItemData]) {
    next_item_data.has_flags = ImGuiNextItemDataFlags_None
    next_item_data.item_flags_set = ImGuiItemFlags_None
}

// Status storage for the last submitted item
ImGuiLastItemData :: struct {
    id : ImGuiID,
    /** See ImGuiItemFlags_ (called 'InFlags' before v1.91.4). */
    item_flags : ImGuiItemFlags,
    /** See ImGuiItemStatusFlags_ */
    status_flags : ImGuiItemStatusFlags,
    /** Full rectangle */
    rect : ImRect,
    /** Navigation scoring rectangle (not displayed) */
    nav_rect : ImRect,
    /** Display rectangle. ONLY VALID IF (status_flags & ImGuiItemStatusFlags_HasDisplayRect) is set. */
    display_rect : ImRect,
    /**
     * Clip rectangle at the time of submitting item. ONLY VALID IF (status_flags & ImGuiItemStatusFlags_HasClipRect) is
     * set..
     */
    clip_rect : ImRect,
    /**
     * Shortcut at the time of submitting item. ONLY VALID IF (status_flags & ImGuiItemStatusFlags_HasShortcut) is set..
     */
    shortcut : ImGuiKeyChord,
}

/*
 * Store data emitted by TreeNode() for usage by TreePop()
 * - To implement ImGuiTreeNodeFlags_NavLeftJumpsToParent: store the minimum amount of data
 * which we can't infer in TreePop(), to perform the equivalent of NavApplyItemToResult().
 * Only stored when the node is a potential candidate for landing on a Left arrow jump.
 */
ImGuiTreeNodeStackData :: struct {
    id : ImGuiID,
    tree_flags : ImGuiTreeNodeFlags,
    /** Used for nav landing */
    item_flags : ImGuiItemFlags,
    /** Used for nav landing */
    nav_rect                : ImRect,
    draw_lines_x1           : f32,
    draw_lines_to_nodes_y2  : f32,
    draw_lines_table_column : ImGuiTableColumnIdx,
}

// sizeof() = 20
ImGuiErrorRecoveryState :: struct {
    size_of_window_stack      : i16,
    size_of_id_stack          : i16,
    size_of_tree_stack        : i16,
    size_of_color_stack       : i16,
    size_of_style_var_stack   : i16,
    size_of_font_stack        : i16,
    size_of_focus_scope_stack : i16,
    size_of_group_stack       : i16,
    size_of_item_flags_stack  : i16,
    size_of_begin_popup_stack : i16,
    size_of_disabled_stack    : i16,
}

// Storage for each window pushed into the stack.
ImGuiWindowStackData :: struct {
    window : ptr[mut ImGuiWindow],
    parent_last_item_data_backup : ImGuiLastItemData,
    /** Store size of various stacks for asserting */
    stack_sizes_in_begin : ImGuiErrorRecoveryState,
    /** Non-child window override disabled flag */
    disabled_override_reenable : bool,
    disabled_override_reenable_alpha_backup : f32,
    parent_last_combo_preview_rect : ImRect,
}

ImGuiShrinkWidthItem :: struct {
    index : i32,
    width : f32,
    initial_width : f32,
}

ImGuiPtrOrIndex :: struct {
    /** Either field can be set, not both. e.g. Dock node tab bars are loose while begin_tab_bar ones are in a pool. */
    ptr : rawptr,
    /** Usually index in a main pool. */
    index : i32,
}

/*
 * Data used by IsItemDeactivated()/IsItemDeactivatedAfterEdit() functions
 * Also see ImGuiInputTextDeactivatedState which is an extension for this for InputText()
 */
ImGuiDeactivatedItemData :: struct {
    id                     : ImGuiID,
    elapse_frame           : i32,
    has_been_edited_before : bool,
    is_alive               : bool,
}

// [SECTION] Popup support

ImGuiPopupPositionPolicy :: enum #backed_by(u32) {
    Default,
    ComboBox,
    Tooltip,
}

// Storage for popup stacks (g.OpenPopupStack and g.BeginPopupStack)
ImGuiPopupData :: struct {
    /** Set on open_popup */
    popup_id : ImGuiID,
    /** Resolved on begin_popup - may stay unresolved if user never calls open_popup */
    window : ptr[mut ImGuiWindow]?,
    /** Set on open_popup, a nav_window that will be restored on popup close */
    restore_nav_window : ptr[mut ImGuiWindow]?,
    /**
     * Resolved on begin_popup. Actually a ImGuiNavLayer type (declared down below), initialized to -1 which is not
     * part of an enum, but serves well-enough as "not any of layers" value
     */
    parent_nav_layer : i32 = -1,
    /** Set on open_popup */
    open_frame_count : i32 = -1,
    /**
     * Set on open_popup, we need this to differentiate multiple menu sets from each others (e.g. inside menu bar vs
     * loose menu items)
     */
    open_parent_id : ImGuiID,
    /** Set on open_popup, preferred popup position (typically == open_mouse_pos when using mouse) */
    open_popup_pos : ImVec2,
    /** Set on open_popup, copy of mouse position at the time of opening popup */
    open_mouse_pos : ImVec2,
}

// [SECTION] Inputs support

ImBitArrayForNamedKeys :: alias ImBitArray[ImGuiKey_NamedKey_COUNT, -ImGuiKey_NamedKey_BEGIN]

ImGuiKey_LegacyNativeKey_BEGIN :: 0

ImGuiKey_LegacyNativeKey_END :: 512

ImGuiKey_Keyboard_BEGIN :: (ImGuiKey_NamedKey_BEGIN)

ImGuiKey_Keyboard_END :: (ImGuiKey.GamepadStart)

ImGuiKey_Gamepad_BEGIN :: (ImGuiKey.GamepadStart)

ImGuiKey_Gamepad_END :: (cast[u32](ImGuiKey.GamepadRStickDown) + 1)

ImGuiKey_Mouse_BEGIN :: (ImGuiKey.MouseLeft)

ImGuiKey_Mouse_END :: (cast[u32](ImGuiKey.MouseWheelY) + 1)

ImGuiKey_Aliases_BEGIN :: (ImGuiKey_Mouse_BEGIN)

ImGuiKey_Aliases_END :: (ImGuiKey_Mouse_END)

ImGuiKey_NavKeyboardTweakSlow :: ImGuiMod_Ctrl

ImGuiKey_NavKeyboardTweakFast :: ImGuiMod_Shift

ImGuiKey_NavGamepadTweakSlow :: ImGuiKey.GamepadL1

ImGuiKey_NavGamepadTweakFast :: ImGuiKey.GamepadR1

/** ImGuiKey_NavGamepadActivate: the gamepad button that activates, by io.config_nav_swap_gamepad_buttons. */
imgui_key_nav_gamepad_activate :: fn(g : ptr[ImGuiContext]) -> ImGuiKey {
    return if g.io.config_nav_swap_gamepad_buttons { ImGuiKey.GamepadFaceRight } else { ImGuiKey.GamepadFaceDown }
}

/** ImGuiKey_NavGamepadCancel: the gamepad button that cancels, by io.config_nav_swap_gamepad_buttons. */
imgui_key_nav_gamepad_cancel :: fn(g : ptr[ImGuiContext]) -> ImGuiKey {
    return if g.io.config_nav_swap_gamepad_buttons { ImGuiKey.GamepadFaceDown } else { ImGuiKey.GamepadFaceRight }
}

ImGuiKey_NavGamepadMenu :: ImGuiKey.GamepadFaceLeft

ImGuiKey_NavGamepadContextMenu :: ImGuiKey.GamepadFaceUp

ImGuiInputEventType :: enum #backed_by(u32) {
    None,
    MousePos,
    MouseWheel,
    MouseButton,
    MouseViewport,
    Key,
    Text,
    Focus,
}
ImGuiInputEventType_COUNT :: 8

ImGuiInputSource :: enum #backed_by(u32) {
    None,
    /** Note: may be Mouse or TouchScreen or Pen. See io.mouse_source to distinguish them. */
    Mouse,
    Keyboard,
    Gamepad,
}
ImGuiInputSource_COUNT :: 4

/*
 * FIXME: Structures in the union below need to be declared as anonymous unions appears to be an extension?
 * Using ImVec2() would fail on Clang 'union member 'MousePos' has a non-trivial default constructor'
 */
ImGuiInputEventMousePos :: struct {
    pos_x : f32,
    pos_y : f32,
    mouse_source : ImGuiMouseSource,
}

ImGuiInputEventMouseWheel :: struct {
    wheel_x : f32,
    wheel_y : f32,
    mouse_source : ImGuiMouseSource,
}

ImGuiInputEventMouseButton :: struct {
    button : i32,
    down : bool,
    mouse_source : ImGuiMouseSource,
}

ImGuiInputEventMouseViewport :: struct {
    hovered_viewport_id : ImGuiID,
}

ImGuiInputEventKey :: struct {
    key : ImGuiKey,
    down : bool,
    analog_value : f32,
}

ImGuiInputEventText :: struct {
    char : u32,
}

ImGuiInputEventAppFocused :: struct {
    focused : bool,
}

ImGuiInputEvent :: struct {
    type_ : ImGuiInputEventType,
    source : ImGuiInputSource,
    /** Unique, sequential increasing integer to identify an event (if you need to correlate them to other data). */
    event_id : u32,
    using union_ : ImGuiInputEventUnion,
    added_by_test_engine : bool,
}

/** ImGuiInputEventUnion: the members of ImGuiInputEvent's anonymous union, upstream's. */
ImGuiInputEventUnion :: struct #union {
    mouse_pos      : ImGuiInputEventMousePos,
    mouse_wheel    : ImGuiInputEventMouseWheel,
    mouse_button   : ImGuiInputEventMouseButton,
    mouse_viewport : ImGuiInputEventMouseViewport,
    key            : ImGuiInputEventKey,
    text           : ImGuiInputEventText,
    app_focused    : ImGuiInputEventAppFocused,
}

ImGuiKeyOwner_Any :: cast[ImGuiID](0)

ImGuiKeyOwner_NoOwner :: cast[ImGuiID](-1)

ImGuiKeyRoutingIndex :: alias i16

// Routing table entry (sizeof() == 16 bytes)
ImGuiKeyRoutingData :: struct {
    next_entry_index : ImGuiKeyRoutingIndex = -1,
    /** Technically we'd only need 4-bits but for simplify we store ImGuiMod_ values which need 16-bits. */
    mods : u16,
    /** [DEBUG] For debug display */
    routing_curr_score : u16,
    /** Lower is better (0: perfect score) */
    routing_next_score : u16,
    routing_curr : ImGuiID = ImGuiKeyOwner_NoOwner,
    routing_next : ImGuiID = ImGuiKeyOwner_NoOwner,
}

/** Every entry of ImGuiKeyRoutingTable.index at -1, as upstream's constructor and Clear() leave it. */
key_routing_index_none :: fn() -> ImGuiKeyRoutingIndex[ImGuiKey_NamedKey_COUNT] {
    index : ImGuiKeyRoutingIndex[ImGuiKey_NamedKey_COUNT]
    for i in 0..<ImGuiKey_NamedKey_COUNT {
        index[i] = -1
    }
    return index
}

ImGuiKeyRoutingIndex_None :: #run key_routing_index_none()

/*
 * Routing table: maintain a desired owner for each possible key-chord (key + mods), and setup owner in NewFrame() when
 * mods are matching. Stored in main context (1 instance)
 */
ImGuiKeyRoutingTable :: struct {
    /** Index of first entry in Entries[] */
    index : ImGuiKeyRoutingIndex[ImGuiKey_NamedKey_COUNT] = ImGuiKeyRoutingIndex_None,
    entries : ImGuiKeyRoutingData[..],
    /** Double-buffer to avoid reallocation (could use a shared buffer) */
    entries_next : ImGuiKeyRoutingData[..],
}

key_routing_table_clear :: fn(g : ptr[mut ImGuiContext], key_routing_table : ptr[mut ImGuiKeyRoutingTable]) {
    key_routing_table.index = ImGuiKeyRoutingIndex_None
    runtime.array_free(&key_routing_table.entries)
    runtime.array_free(&key_routing_table.entries_next)
}

/*
 * This extends ImGuiKeyData but only for named keys (legacy keys don't support the new features)
 * Stored in main context (1 per named key). In the future it might be merged into ImGuiKeyData.
 */
ImGuiKeyOwnerData :: struct {
    owner_curr : ImGuiID = ImGuiKeyOwner_NoOwner,
    owner_next : ImGuiID = ImGuiKeyOwner_NoOwner,
    /** Reading this key requires explicit owner id (until end of frame). Set by ImGuiInputFlags_LockThisFrame. */
    lock_this_frame : bool,
    /**
     * Reading this key requires explicit owner id (until key is released). Set by ImGuiInputFlags_LockUntilRelease.
     * When this is true lock_this_frame is always true as well.
     */
    lock_until_release : bool,
}

/*
 * Extend ImGuiInputFlags_
 * Flags for extended versions of IsKeyPressed(), IsMouseClicked(), Shortcut(), SetKeyOwner(), SetItemKeyOwner()
 * Don't mistake with ImGuiInputTextFlags! (which is for ImGui::InputText() function)
 */
/** Repeat rate: Regular (default) */
ImGuiInputFlags_RepeatRateDefault : ImGuiInputFlags : 1 << 1
/** Repeat rate: Fast */
ImGuiInputFlags_RepeatRateNavMove : ImGuiInputFlags : 1 << 2
/** Repeat rate: Faster */
ImGuiInputFlags_RepeatRateNavTweak : ImGuiInputFlags : 1 << 3
/**
 * Stop repeating when released (default for all functions except Shortcut). This only exists to allow overriding
 * shortcut default behavior.
 */
ImGuiInputFlags_RepeatUntilRelease : ImGuiInputFlags : 1 << 4
/** Stop repeating when released OR if keyboard mods are changed (default for Shortcut) */
ImGuiInputFlags_RepeatUntilKeyModsChange : ImGuiInputFlags : 1 << 5
/**
 * Stop repeating when released OR if keyboard mods are leaving the None state. Allows going from Mod+Key to Key by
 * releasing Mod.
 */
ImGuiInputFlags_RepeatUntilKeyModsChangeFromNone : ImGuiInputFlags : 1 << 6
/** Stop repeating when released OR if any other keyboard key is pressed during the repeat */
ImGuiInputFlags_RepeatUntilOtherKeyPress : ImGuiInputFlags : 1 << 7
/**
 * Further accesses to key data will require EXPLICIT owner ID (ImGuiKeyOwner_Any/0 will NOT accepted for polling).
 * Cleared at end of frame.
 */
ImGuiInputFlags_LockThisFrame : ImGuiInputFlags : 1 << 20
/**
 * Further accesses to key data will require EXPLICIT owner ID (ImGuiKeyOwner_Any/0 will NOT accepted for polling).
 * Cleared when the key is released or at end of each frame if key is released.
 */
ImGuiInputFlags_LockUntilRelease : ImGuiInputFlags : 1 << 21
/** Only set if item is hovered (default to both) */
ImGuiInputFlags_CondHovered : ImGuiInputFlags : 1 << 22
/** Only set if item is active (default to both) */
ImGuiInputFlags_CondActive                     : ImGuiInputFlags : 1 << 23
ImGuiInputFlags_CondDefault_                   : ImGuiInputFlags : ImGuiInputFlags_CondHovered
    | ImGuiInputFlags_CondActive
ImGuiInputFlags_RepeatRateMask_                : ImGuiInputFlags : ImGuiInputFlags_RepeatRateDefault
    | ImGuiInputFlags_RepeatRateNavMove
    | ImGuiInputFlags_RepeatRateNavTweak
ImGuiInputFlags_RepeatUntilMask_               : ImGuiInputFlags : ImGuiInputFlags_RepeatUntilRelease
    | ImGuiInputFlags_RepeatUntilKeyModsChange
    | ImGuiInputFlags_RepeatUntilKeyModsChangeFromNone
    | ImGuiInputFlags_RepeatUntilOtherKeyPress
ImGuiInputFlags_RepeatMask_                    : ImGuiInputFlags : ImGuiInputFlags_Repeat
    | ImGuiInputFlags_RepeatRateMask_
    | ImGuiInputFlags_RepeatUntilMask_
ImGuiInputFlags_CondMask_                      : ImGuiInputFlags : ImGuiInputFlags_CondHovered
    | ImGuiInputFlags_CondActive
ImGuiInputFlags_RouteTypeMask_                 : ImGuiInputFlags : ImGuiInputFlags_RouteActive
    | ImGuiInputFlags_RouteFocused
    | ImGuiInputFlags_RouteGlobal
    | ImGuiInputFlags_RouteAlways
ImGuiInputFlags_RouteOptionsMask_              : ImGuiInputFlags : ImGuiInputFlags_RouteOverFocused
    | ImGuiInputFlags_RouteOverActive
    | ImGuiInputFlags_RouteUnlessBgFocused
    | ImGuiInputFlags_RouteFromRootWindow
ImGuiInputFlags_SupportedByIsKeyPressed        : ImGuiInputFlags : ImGuiInputFlags_RepeatMask_
ImGuiInputFlags_SupportedByIsMouseClicked      : ImGuiInputFlags : ImGuiInputFlags_Repeat
ImGuiInputFlags_SupportedByShortcut            : ImGuiInputFlags : ImGuiInputFlags_RepeatMask_
    | ImGuiInputFlags_RouteTypeMask_
    | ImGuiInputFlags_RouteOptionsMask_
ImGuiInputFlags_SupportedBySetNextItemShortcut : ImGuiInputFlags : ImGuiInputFlags_RepeatMask_
    | ImGuiInputFlags_RouteTypeMask_
    | ImGuiInputFlags_RouteOptionsMask_
    | ImGuiInputFlags_Tooltip
ImGuiInputFlags_SupportedBySetKeyOwner         : ImGuiInputFlags : ImGuiInputFlags_LockThisFrame
    | ImGuiInputFlags_LockUntilRelease
ImGuiInputFlags_SupportedBySetItemKeyOwner     : ImGuiInputFlags : ImGuiInputFlags_SupportedBySetKeyOwner
    | ImGuiInputFlags_CondMask_

// [SECTION] Clipper support

// Note that Max is exclusive, so perhaps should be using a Begin/End convention.
ImGuiListClipperRange :: struct {
    min : i32,
    max : i32,
    /** Begin/End are absolute position (will be converted to indices later) */
    pos_to_index_convert : bool,
    /** Add to Min after converting to indices */
    pos_to_index_offset_min : i8,
    /** Add to Min after converting to indices */
    pos_to_index_offset_max : i8,
}

list_clipper_range_from_indices :: fn(min : i32, max : i32) -> ImGuiListClipperRange {
    return ImGuiListClipperRange.{min = min, max = max}
}

list_clipper_range_from_positions :: fn(y1 : f32, y2 : f32, off_min : i32, off_max : i32) -> ImGuiListClipperRange {
    return ImGuiListClipperRange.{
        min = cast[i32](y1),
        max = cast[i32](y2),
        pos_to_index_convert = true,
        pos_to_index_offset_min = cast[i8](off_min),
        pos_to_index_offset_max = cast[i8](off_max),
    }
}

// Temporary clipper data, buffers shared/reused between instances
ImGuiListClipperData :: struct {
    /**
     * Upstream: ImGuiListClipper*, which End() reads to fix the outer clipper's TempData. A clipper is usually on its
     * caller's stack, which the context can't keep a pointer to, so this is only its address, to check End() is
     * given the clipper that began; the port's Step() and End() find their data at the top of the stack instead.
     */
    list_clipper     : uintptr,
    lossyness_offset : f32,
    step_no          : i32,
    items_frozen     : i32,
    ranges           : ImGuiListClipperRange[..],
}

list_clipper_data_reset :: fn(list_clipper_data : ptr[mut ImGuiListClipperData], clipper : ptr[mut ImGuiListClipper]) {
    list_clipper_data.list_clipper = cast[uintptr](clipper)
    list_clipper_data.step_no = 0
    list_clipper_data.items_frozen = 0
    runtime.array_reset(&list_clipper_data.ranges)
}

// [SECTION] Navigation support

ImGuiActivateFlags_None : ImGuiActivateFlags : 0
/** Favor activation that requires keyboard text input (e.g. for Slider/Drag). Default for Enter key. */
ImGuiActivateFlags_PreferInput : ImGuiActivateFlags : 1 << 0
/**
 * Favor activation for tweaking with arrows or gamepad (e.g. for Slider/Drag). Default for Space key and if keyboard is
 * not used.
 */
ImGuiActivateFlags_PreferTweak : ImGuiActivateFlags : 1 << 1
/** Request widget to preserve state if it can (e.g. InputText will try to preserve cursor/selection) */
ImGuiActivateFlags_TryToPreserveState : ImGuiActivateFlags : 1 << 2
/** Activation requested by a tabbing request (ImGuiNavMoveFlags_IsTabbing) */
ImGuiActivateFlags_FromTabbing : ImGuiActivateFlags : 1 << 3
/** Activation requested by an item shortcut via set_next_item_shortcut function. */
ImGuiActivateFlags_FromShortcut : ImGuiActivateFlags : 1 << 4
/** Activation requested by an api request (ImGuiNavMoveFlags_FocusApi) */
ImGuiActivateFlags_FromFocusApi : ImGuiActivateFlags : 1 << 5

/*
 * Early work-in-progress API for ScrollToItem()
 * FIXME: Missing flags to request making both edges visible when possible.
 */
ImGuiScrollFlags_None : ImGuiScrollFlags : 0
/** If item is not visible: scroll as little as possible on X axis to bring item back into view [default for X axis] */
ImGuiScrollFlags_KeepVisibleEdgeX : ImGuiScrollFlags : 1 << 0
/**
 * If item is not visible: scroll as little as possible on Y axis to bring item back into view [default for Y axis for
 * windows that are already visible]
 */
ImGuiScrollFlags_KeepVisibleEdgeY : ImGuiScrollFlags : 1 << 1
/** If item is not visible: scroll to make the item centered on X axis [rarely used] */
ImGuiScrollFlags_KeepVisibleCenterX : ImGuiScrollFlags : 1 << 2
/** If item is not visible: scroll to make the item centered on Y axis */
ImGuiScrollFlags_KeepVisibleCenterY : ImGuiScrollFlags : 1 << 3
/** Always center the result item on X axis [rarely used] */
ImGuiScrollFlags_AlwaysCenterX : ImGuiScrollFlags : 1 << 4
/** Always center the result item on Y axis [default for Y axis for appearing window) */
ImGuiScrollFlags_AlwaysCenterY : ImGuiScrollFlags : 1 << 5
/**
 * Disable forwarding scrolling to parent window if required to keep item/rect visible (only scroll window the function
 * was applied to).
 */
ImGuiScrollFlags_NoScrollParent : ImGuiScrollFlags : 1 << 6
ImGuiScrollFlags_MaskX_ : ImGuiScrollFlags : ImGuiScrollFlags_KeepVisibleEdgeX
    | ImGuiScrollFlags_KeepVisibleCenterX
    | ImGuiScrollFlags_AlwaysCenterX
ImGuiScrollFlags_MaskY_ : ImGuiScrollFlags : ImGuiScrollFlags_KeepVisibleEdgeY
    | ImGuiScrollFlags_KeepVisibleCenterY
    | ImGuiScrollFlags_AlwaysCenterY

ImGuiNavRenderCursorFlags_None : ImGuiNavRenderCursorFlags : 0
/** Compact highlight, no padding/distance from focused item */
ImGuiNavRenderCursorFlags_Compact : ImGuiNavRenderCursorFlags : 1 << 1
/**
 * Draw rectangular highlight if (g.nav_id == id) even when g.nav_cursor_visible == false, aka even when using the
 * mouse.
 */
ImGuiNavRenderCursorFlags_AlwaysDraw : ImGuiNavRenderCursorFlags : 1 << 2

ImGuiNavMoveFlags_None : ImGuiNavMoveFlags : 0
/** On failed request, restart from opposite side */
ImGuiNavMoveFlags_LoopX : ImGuiNavMoveFlags : 1 << 0
ImGuiNavMoveFlags_LoopY : ImGuiNavMoveFlags : 1 << 1
/**
 * On failed request, request from opposite side one line down (when NavDir==right) or one line up (when NavDir==left)
 */
ImGuiNavMoveFlags_WrapX : ImGuiNavMoveFlags : 1 << 2
/** This is not super useful but provided for completeness */
ImGuiNavMoveFlags_WrapY : ImGuiNavMoveFlags : 1 << 3
ImGuiNavMoveFlags_WrapMask_ : ImGuiNavMoveFlags : ImGuiNavMoveFlags_LoopX
    | ImGuiNavMoveFlags_LoopY
    | ImGuiNavMoveFlags_WrapX
    | ImGuiNavMoveFlags_WrapY
/**
 * Allow scoring and considering the current nav_id as a move target candidate. This is used when the move source is
 * offset (e.g. pressing PageDown actually needs to send a Up move request, if we are pressing PageDown from the
 * bottom-most item we need to stay in place)
 */
ImGuiNavMoveFlags_AllowCurrentNavId : ImGuiNavMoveFlags : 1 << 4
/**
 * Store alternate result in nav_move_result_local_visible that only comprise elements that are already fully visible
 * (used by PageUp/PageDown)
 */
ImGuiNavMoveFlags_AlsoScoreVisibleSet : ImGuiNavMoveFlags : 1 << 5
/** Force scrolling to min/max (used by Home/End) // FIXME-NAV: Aim to remove or reword as ImGuiScrollFlags */
ImGuiNavMoveFlags_ScrollToEdgeY : ImGuiNavMoveFlags : 1 << 6
ImGuiNavMoveFlags_Forwarded : ImGuiNavMoveFlags : 1 << 7
/** Dummy scoring for debug purpose, don't apply result */
ImGuiNavMoveFlags_DebugNoResult : ImGuiNavMoveFlags : 1 << 8
/**
 * Requests from focus API can land/focus/activate items even if they are marked with _NoTabStop (see
 * nav_process_item_for_tabbing_request for details)
 */
ImGuiNavMoveFlags_FocusApi : ImGuiNavMoveFlags : 1 << 9
/** == Focus + Activate if item is Inputable + DontChangeNavHighlight */
ImGuiNavMoveFlags_IsTabbing : ImGuiNavMoveFlags : 1 << 10
/** Identify a PageDown/PageUp request. */
ImGuiNavMoveFlags_IsPageMove : ImGuiNavMoveFlags : 1 << 11
/** Activate/select target item. */
ImGuiNavMoveFlags_Activate : ImGuiNavMoveFlags : 1 << 12
/** Don't trigger selection by not setting g.NavJustMovedTo */
ImGuiNavMoveFlags_NoSelect : ImGuiNavMoveFlags : 1 << 13
/** Do not alter the nav cursor visible state */
ImGuiNavMoveFlags_NoSetNavCursorVisible : ImGuiNavMoveFlags : 1 << 14
/** (Experimental) Do not clear active id when applying move result */
ImGuiNavMoveFlags_NoClearActiveId : ImGuiNavMoveFlags : 1 << 15

ImGuiNavLayer :: enum #backed_by(u32) {
    /** Main scrolling layer */
    Main,
    /** Menu layer (access with Alt) */
    Menu,
}
ImGuiNavLayer_COUNT :: 2

// Storage for navigation query/results
ImGuiNavItemData :: struct {
    /** Init,Move    // Best candidate window (result->ItemWindow->RootWindowForNav == request.window) */
    window : ptr[mut ImGuiWindow]?,
    /** Init,Move    // Best candidate item ID */
    id : ImGuiID,
    /** Init,Move    // Best candidate focus scope ID */
    focus_scope_id : ImGuiID,
    /** Init,Move    // Best candidate bounding box in window relative space */
    rect_rel : ImRect,
    /** ????,Move    // Best candidate item flags */
    item_flags : ImGuiItemFlags,
    /** Move    // Best candidate box distance to current nav_id */
    dist_box : f32 = FLT_MAX,
    /** Move    // Best candidate center distance to current nav_id */
    dist_center : f32 = FLT_MAX,
    /** Move    // Best candidate axial distance to current nav_id */
    dist_axial : f32 = FLT_MAX,
    /**
     * I+Mov    // Best candidate set_next_item_selection_user_data value. Valid if (item_flags &
     * ImGuiItemFlags_HasSelectionUserData)
     */
    selection_user_data : ImGuiSelectionUserData = -1,
}

/** ImGuiNavItemData::Clear: no candidate; rect_rel is left as it was, as upstream leaves it. */
nav_item_data_clear :: fn(nav_item_data : ptr[mut ImGuiNavItemData]) {
    nav_item_data.window = null
    nav_item_data.id = 0
    nav_item_data.focus_scope_id = 0
    nav_item_data.item_flags = ImGuiItemFlags_None
    nav_item_data.selection_user_data = -1
    nav_item_data.dist_box = FLT_MAX
    nav_item_data.dist_center = FLT_MAX
    nav_item_data.dist_axial = FLT_MAX
}

// Storage for PushFocusScope(), g.FocusScopeStack[], g.NavFocusRoute[]
ImGuiFocusScopeData :: struct {
    id : ImGuiID,
    window_id : ImGuiID,
}

// [SECTION] Typing-select support

// Flags for GetTypingSelectRequest()
ImGuiTypingSelectFlags_None : ImGuiTypingSelectFlags : 0
/**
 * Backspace to delete character inputs. If using: ensure get_typing_select_request is not called more than once per
 * frame (filter by e.g. focus state)
 */
ImGuiTypingSelectFlags_AllowBackspace : ImGuiTypingSelectFlags : 1 << 0
/** Allow "single char" search mode which is activated when pressing the same character multiple times. */
ImGuiTypingSelectFlags_AllowSingleCharMode : ImGuiTypingSelectFlags : 1 << 1

// Returned by GetTypingSelectRequest(), designed to eventually be public.
ImGuiTypingSelectRequest :: struct {
    /** Flags passed to get_typing_select_request */
    flags : ImGuiTypingSelectFlags,
    search_buffer_len : i32,
    /** Search buffer contents (use full string. unless single_char_mode is set, in which case use single_char_size). */
    search_buffer : string,
    /** Set when buffer was modified this frame, requesting a selection. */
    select_request : bool,
    /**
     * Notify when buffer contains same character repeated, to implement special mode. In this situation it preferred to
     * not display any on-screen search indication.
     */
    single_char_mode : bool,
    /**
     * Length in bytes of first letter codepoint (1 for ascii, 2-4 for UTF-8). If (search_buffer_len==RepeatCharSize)
     * only 1 letter has been input.
     */
    single_char_size : i8,
}

// Storage for GetTypingSelectRequest()
ImGuiTypingSelectState :: struct {
    /** User-facing data */
    request : ImGuiTypingSelectRequest,
    /** Search buffer: no need to make dynamic as this search is very transient. */
    search_buffer      : u8[64],
    focus_scope        : ImGuiID,
    last_request_frame : i32,
    last_request_time  : f32,
    /**
     * After a certain single char repeat count we lock into single_char_mode. Two benefits: 1) buffer never fill, 2) we
     * can provide an immediate SingleChar mode without timer elapsing.
     */
    single_char_mode_lock : bool,
}

/** ImGuiTypingSelectState::Clear: empties the search buffer and leaves single-character mode. */
typing_select_state_clear :: fn(g : ptr[mut ImGuiContext], typing_select_state : ptr[mut ImGuiTypingSelectState]) {
    // We preserve remaining data for easier debugging
    typing_select_state.search_buffer[0] = 0
    typing_select_state.single_char_mode_lock = false
}

// [SECTION] Columns support

// Flags for internal's BeginColumns(). This is an obsolete API. Prefer using BeginTable() nowadays!
ImGuiOldColumnFlags_None : ImGuiOldColumnFlags : 0
/** Disable column dividers */
ImGuiOldColumnFlags_NoBorder : ImGuiOldColumnFlags : 1 << 0
/** Disable resizing columns when clicking on the dividers */
ImGuiOldColumnFlags_NoResize : ImGuiOldColumnFlags : 1 << 1
/** Disable column width preservation when adjusting columns */
ImGuiOldColumnFlags_NoPreserveWidths : ImGuiOldColumnFlags : 1 << 2
/** Disable forcing columns to fit within window */
ImGuiOldColumnFlags_NoForceWithinWindow : ImGuiOldColumnFlags : 1 << 3
/**
 * Restore pre-1.51 behavior of extending the parent window contents size but _without affecting the columns width at
 * all_. Will eventually remove.
 */
ImGuiOldColumnFlags_GrowParentContentsSize : ImGuiOldColumnFlags : 1 << 4

ImGuiOldColumnData :: struct {
    /** Column start offset, normalized 0.0 (far left) -> 1.0 (far right) */
    offset_norm : f32,
    offset_norm_before_resize : f32,
    /** Not exposed */
    flags : ImGuiOldColumnFlags,
    clip_rect : ImRect,
}

ImGuiOldColumns :: struct {
    id               : ImGuiID,
    flags            : ImGuiOldColumnFlags,
    is_first_frame   : bool,
    is_being_resized : bool,
    current          : i32,
    count            : i32,
    /** Offsets from HostWorkRect.min.x */
    off_min_x : f32,
    /** Offsets from HostWorkRect.min.x */
    off_max_x : f32,
    line_min_y : f32,
    line_max_y : f32,
    /** Backup of cursor_pos at the time of begin_columns */
    host_cursor_pos_y : f32,
    /** Backup of cursor_max_pos at the time of begin_columns */
    host_cursor_max_pos_x : f32,
    /** Backup of clip_rect at the time of begin_columns */
    host_initial_clip_rect : ImRect,
    /** Backup of clip_rect during push_columns_background/pop_columns_background */
    host_backup_clip_rect : ImRect,
    /** Backup of work_rect at the time of begin_columns */
    host_backup_parent_work_rect : ImRect,
    columns : ImGuiOldColumnData[..],
    splitter : ImDrawListSplitter,
}

// [SECTION] Box-select support

ImGuiBoxSelectState :: struct {
    id : ImGuiID,
    is_active : bool,
    is_starting : bool,
    /** Starting click was not from an item. */
    is_started_from_void : bool,
    is_started_set_nav_id_once : bool,
    request_clear : bool,
    /** Latched key-mods for box-select logic. */
    key_mods : ImGuiKeyChord,
    /** Start position in window-contents relative space (to support scrolling) */
    start_pos_rel : ImVec2,
    /** End position in window-contents relative space */
    end_pos_rel : ImVec2,
    /** Scrolling accumulator (to behave at high-frame spaces) */
    scroll_accum : ImVec2,
    window : ptr[mut ImGuiWindow]?,
    /**
     * (Temp/Transient, here in hot area). Set/cleared by the begin_multi_select/end_multi_select owning active
     * box-select.
     */
    unclip_mode : bool,
    /**
     * Rectangle where item_add clipping may be temporarily disabled. Need support by multi-select supporting widgets.
     */
    unclip_rect : ImRect,
    /** Per-axis versions. */
    unclip_rects : ImRect[2],
    /** Selection rectangle in absolute coordinates (derived every frame from BoxSelectStartPosRel and mouse_pos) */
    box_select_rect_prev : ImRect,
    box_select_rect_curr : ImRect,
}

// [SECTION] Multi-select support

ImGuiSelectionUserData_Invalid :: cast[ImGuiSelectionUserData](-1)

// Temporary storage for multi-select
ImGuiMultiSelectTempData :: struct {
    /**
     * MUST BE FIRST FIELD. Requests are set and returned by begin_multi_select/end_multi_select + written to by user
     * during the loop.
     */
    io : ImGuiMultiSelectIO = ImGuiMultiSelectIO.{
        range_src_item = ImGuiSelectionUserData_Invalid,
        nav_id_item = ImGuiSelectionUserData_Invalid,
    },
    storage : ptr[mut ImGuiMultiSelectState]?,
    /** Copied from g.current_focus_scope_id (unless another selection scope was pushed manually) */
    focus_scope_id        : ImGuiID,
    flags                 : ImGuiMultiSelectFlags,
    scope_rect_min        : ImVec2,
    backup_cursor_max_pos : ImVec2,
    box_select_id         : ImGuiID,
    key_mods              : ImGuiKeyChord,
    /** -1: no operation, 0: clear all, 1: select all. */
    loop_request_set_all : i8,
    /** Set when switching IO from begin_multi_select to end_multi_select state. */
    is_end_io : bool,
    /**
     * Set if currently focusing the selection scope (any item of the selection). May be used if you have custom
     * shortcut associated to selection.
     */
    is_focused : bool,
    /**
     * Set by begin_multi_select when using Shift+Navigation. Because scrolling may be affected we can't afford a frame
     * of lag with Shift+Navigation.
     */
    is_keyboard_set_range : bool,
    nav_id_passed_by : bool,
    /** Set by the item that matches range_src_item. */
    range_src_passed_by : bool,
    /** Set by the item that matches nav_just_moved_to_id when IsSetRange is set. */
    range_dst_passed_by : bool,
    is_sole_or_unknown_selection_size : bool,
}

/** ImGuiMultiSelectTempData::Clear: every field zero but io, which clear_io resets, keeping its requests' memory. */
multi_select_temp_data_clear :: fn(
    g : ptr[mut ImGuiContext],
    multi_select_temp_data : ptr[mut ImGuiMultiSelectTempData]
) {
    // Zero-clear except IO as we preserve IO.Requests[] buffer allocation.
    io :: multi_select_temp_data.io
    multi_select_temp_data^ = ImGuiMultiSelectTempData.{io = io}
    multi_select_temp_data_clear_io(multi_select_temp_data)
}

/** ImGuiMultiSelectTempData::ClearIO: no requests (their memory kept), and no range source or nav item. */
multi_select_temp_data_clear_io :: fn(multi_select_temp_data : ptr[mut ImGuiMultiSelectTempData]) {
    runtime.array_reset(&multi_select_temp_data.io.requests)
    multi_select_temp_data.io.range_src_item = ImGuiSelectionUserData_Invalid
    multi_select_temp_data.io.nav_id_item = ImGuiSelectionUserData_Invalid
    multi_select_temp_data.io.nav_id_selected = false
    multi_select_temp_data.io.range_src_reset = false
}

// Persistent storage for multi-select (as long as selection is alive)
ImGuiMultiSelectState :: struct {
    window : ptr[mut ImGuiWindow]?,
    id : ImGuiID,
    /** Last used frame-count, for GC. */
    last_frame_active : i32,
    /** Set by begin_multi_select based on optional info provided by user. May be -1 if unknown. */
    last_selection_size : i32,
    /** -1 (don't have) or true/false */
    range_selected : i8 = -1,
    /** -1 (don't have) or true/false */
    nav_id_selected : i8 = -1,
    range_src_item : ImGuiSelectionUserData = ImGuiSelectionUserData_Invalid,
    /** set_next_item_selection_user_data value for nav_id (if part of submitted items) */
    nav_id_item : ImGuiSelectionUserData = ImGuiSelectionUserData_Invalid,
}

// [SECTION] Docking support

DOCKING_HOST_DRAW_CHANNEL_BG :: 0

DOCKING_HOST_DRAW_CHANNEL_FG :: 1

// Extend ImGuiDockNodeFlags_
/**
 * Saved // A dockspace is a node that occupies space within an existing user window. Otherwise the node is floating and
 * creates its own window.
 */
ImGuiDockNodeFlags_DockSpace : ImGuiDockNodeFlags : 1 << 10
/**
 * Saved // The central node has 2 main properties: stay visible when empty, only use "remaining" spaces from its
 * neighbor.
 */
ImGuiDockNodeFlags_CentralNode : ImGuiDockNodeFlags : 1 << 11
/** Saved // Tab bar is completely unavailable. No triangle in the corner to enable it back. */
ImGuiDockNodeFlags_NoTabBar : ImGuiDockNodeFlags : 1 << 12
/**
 * Saved // Tab bar is hidden, with a triangle in the corner to show it again (NB: actual tab-bar instance may be
 * destroyed as this is only used for single-window tab bar)
 */
ImGuiDockNodeFlags_HiddenTabBar : ImGuiDockNodeFlags : 1 << 13
/** Saved // Disable window/docking menu (that one that appears instead of the collapse button) */
ImGuiDockNodeFlags_NoWindowMenuButton : ImGuiDockNodeFlags : 1 << 14
/** Saved // Disable close button */
ImGuiDockNodeFlags_NoCloseButton : ImGuiDockNodeFlags : 1 << 15
/** // */
ImGuiDockNodeFlags_NoResizeX : ImGuiDockNodeFlags : 1 << 16
/** // */
ImGuiDockNodeFlags_NoResizeY : ImGuiDockNodeFlags : 1 << 17
/**
 * // Any docked window will automatically be focus-route chained (window.parent_window_for_focus_route set to this) so
 * shortcut in this window can run when any docked window is focused.
 */
ImGuiDockNodeFlags_DockedWindowsInFocusRoute : ImGuiDockNodeFlags : 1 << 18
/** // Disable this node from splitting other windows/nodes. */
ImGuiDockNodeFlags_NoDockingSplitOther : ImGuiDockNodeFlags : 1 << 19
/** // Disable other windows/nodes from being docked over this node. */
ImGuiDockNodeFlags_NoDockingOverMe : ImGuiDockNodeFlags : 1 << 20
/** // Disable this node from being docked over another window or non-empty node. */
ImGuiDockNodeFlags_NoDockingOverOther : ImGuiDockNodeFlags : 1 << 21
/** // Disable this node from being docked over an empty node (e.g. DockSpace with no other windows) */
ImGuiDockNodeFlags_NoDockingOverEmpty      : ImGuiDockNodeFlags : 1 << 22
ImGuiDockNodeFlags_NoDocking               : ImGuiDockNodeFlags : ImGuiDockNodeFlags_NoDockingOverMe
    | ImGuiDockNodeFlags_NoDockingOverOther
    | ImGuiDockNodeFlags_NoDockingOverEmpty
    | ImGuiDockNodeFlags_NoDockingSplit
    | ImGuiDockNodeFlags_NoDockingSplitOther
ImGuiDockNodeFlags_SharedFlagsInheritMask_ : ImGuiDockNodeFlags : ~0
ImGuiDockNodeFlags_NoResizeFlagsMask_      : ImGuiDockNodeFlags : ImGuiDockNodeFlags_NoResize
    | ImGuiDockNodeFlags_NoResizeX
    | ImGuiDockNodeFlags_NoResizeY
ImGuiDockNodeFlags_LocalFlagsTransferMask_ : ImGuiDockNodeFlags : ImGuiDockNodeFlags_NoDockingSplit
    | ImGuiDockNodeFlags_NoResizeFlagsMask_
    | ImGuiDockNodeFlags_AutoHideTabBar
    | ImGuiDockNodeFlags_CentralNode
    | ImGuiDockNodeFlags_NoTabBar
    | ImGuiDockNodeFlags_HiddenTabBar
    | ImGuiDockNodeFlags_NoWindowMenuButton
    | ImGuiDockNodeFlags_NoCloseButton
ImGuiDockNodeFlags_SavedFlagsMask_         : ImGuiDockNodeFlags : ImGuiDockNodeFlags_NoResizeFlagsMask_
    | ImGuiDockNodeFlags_DockSpace
    | ImGuiDockNodeFlags_CentralNode
    | ImGuiDockNodeFlags_NoTabBar
    | ImGuiDockNodeFlags_HiddenTabBar
    | ImGuiDockNodeFlags_NoWindowMenuButton
    | ImGuiDockNodeFlags_NoCloseButton

// Store the source authority (dock node vs window) of a field
ImGuiDataAuthority :: enum #backed_by(u32) {
    Auto,
    DockNode,
    Window,
}

ImGuiDockNodeState :: enum #backed_by(u32) {
    Unknown,
    HostWindowHiddenBecauseSingleWindow,
    HostWindowHiddenBecauseWindowsAreResizing,
    HostWindowVisible,
}

// sizeof() 176~216
ImGuiDockNode :: struct {
    id : ImGuiID,
    /** (Write) Flags shared by all nodes of a same dockspace hierarchy (inherited from the root node) */
    shared_flags : ImGuiDockNodeFlags,
    /** (Write) Flags specific to this node */
    local_flags : ImGuiDockNodeFlags,
    /** (Write) Flags specific to this node, applied from windows */
    local_flags_in_windows : ImGuiDockNodeFlags,
    /** (Read)  Effective flags (== shared_flags | LocalFlagsInNode | local_flags_in_windows) */
    merged_flags : ImGuiDockNodeFlags,
    state : ImGuiDockNodeState,
    parent_node : ptr[mut ImGuiDockNode]?,
    /** [Split node only] Child nodes (left/right or top/bottom). Consider switching to an array. */
    child_nodes : Optional[ptr[mut ImGuiDockNode]][2],
    /** Note: unordered list! Iterate tab_bar.tabs for user-order. */
    windows : ptr[mut ImGuiWindow][..],
    tab_bar : ptr[mut ImGuiTabBar]?,
    /** Current position */
    pos : ImVec2,
    /** Current size */
    size : ImVec2,
    /**
     * [Split node only] Last explicitly written-to size (overridden when using a splitter affecting the node), used to
     * calculate Size.
     */
    size_ref : ImVec2,
    /** [Split node only] Split axis (X or Y) */
    split_axis : ImGuiAxis = .None,
    last_bg_color : u32 = IM_COL32_WHITE,
    /** [Root node only] */
    window_class : ImGuiWindowClass,
    host_window : ptr[mut ImGuiWindow]?,
    /**
     * Generally points to the window whose ID is == selected_tab_id, but when CTRL+Tabbing this can be a different
     * window.
     */
    visible_window : ptr[mut ImGuiWindow]?,
    /** [Root node only] Pointer to central node. */
    central_node : ptr[mut ImGuiDockNode]?,
    /** [Root node only] Set when there is a single visible node within the hierarchy. */
    only_node_with_windows : ptr[mut ImGuiDockNode]?,
    /** [Root node only] */
    count_node_with_windows : i32,
    /**
     * Last frame number the node was updated or kept alive explicitly with dock_space +
     * ImGuiDockNodeFlags_KeepAliveOnly
     */
    last_frame_alive : i32 = -1,
    /** Last frame number the node was updated. */
    last_frame_active : i32 = -1,
    /** Last frame number the node was focused. */
    last_frame_focused : i32 = -1,
    /** [Root node only] Which of our child docking nodes (any ancestor in the hierarchy) was last focused. */
    last_focused_node_id : ImGuiID,
    /** [Leaf node only] Which of our tabs/windows is selected. */
    selected_tab_id : ImGuiID,
    /** [Leaf node only] Set when closing a specific tab/window. */
    want_close_tab_id : ImGuiID,
    /** Reference viewport ID from visible window when host_window == NULL. */
    ref_viewport_id : ImGuiID,
    /** ImGuiDataAuthority */
    authority_for_pos : u8 = cast[u8](ImGuiDataAuthority.DockNode),
    authority_for_size : u8 = cast[u8](ImGuiDataAuthority.DockNode),
    authority_for_viewport : u8,
    /** Set to false when the node is hidden (usually disabled as it has no active window) */
    is_visible : bool = true,
    is_focused : bool,
    is_bg_drawn_this_frame : bool,
    /**
     * Provide space for a close button (if any of the docked windows has one). Note that button may be hidden on window
     * without one.
     */
    has_close_button : bool,
    has_window_menu_button : bool,
    has_central_node_child : bool,
    /** Set when closing all tabs at once. */
    want_close_all : bool,
    want_lock_size_once : bool,
    /** After a node extraction we need to transition toward moving the newly created host window */
    want_mouse_move : bool,
    want_hidden_tab_bar_update : bool,
    want_hidden_tab_bar_toggle : bool,
}

/** ImGuiDockNode::IsRootNode: whether the node has no parent. */
dock_node_is_root_node :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return dock_node.parent_node == null
}

/** ImGuiDockNode::IsDockSpace: whether the node is a dockspace's (ImGuiDockNodeFlags_DockSpace in merged_flags). */
dock_node_is_dock_space :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return (dock_node.merged_flags & ImGuiDockNodeFlags_DockSpace) != 0
}

/** ImGuiDockNode::IsFloatingNode: whether the node is a root that isn't a dockspace, so carries its own host window. */
dock_node_is_floating_node :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return dock_node.parent_node == null && (dock_node.merged_flags & ImGuiDockNodeFlags_DockSpace) == 0
}

/** ImGuiDockNode::IsCentralNode: whether the node is its dockspace's central node. */
dock_node_is_central_node :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return (dock_node.merged_flags & ImGuiDockNodeFlags_CentralNode) != 0
}

// Hidden tab bar can be shown back by clicking the small triangle
dock_node_is_hidden_tab_bar :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return (dock_node.merged_flags & ImGuiDockNodeFlags_HiddenTabBar) != 0
}

// Never show a tab bar
dock_node_is_no_tab_bar :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return (dock_node.merged_flags & ImGuiDockNodeFlags_NoTabBar) != 0
}

/** ImGuiDockNode::IsSplitNode: whether the node is split in two child nodes. */
dock_node_is_split_node :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return dock_node.child_nodes[0] != null
}

/** ImGuiDockNode::IsLeafNode: whether the node has no child nodes, so holds windows. */
dock_node_is_leaf_node :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return dock_node.child_nodes[0] == null
}

/** ImGuiDockNode::IsEmpty: whether the node has neither child nodes nor windows. */
dock_node_is_empty :: fn(dock_node : ptr[ImGuiDockNode]) -> bool {
    return dock_node.child_nodes[0] == null && dock_node.windows.count == 0
}

/** ImGuiDockNode::Rect: the node's rectangle, from pos and size, in screen pixels. */
dock_node_rect :: fn(dock_node : ptr[ImGuiDockNode]) -> ImRect {
    return ImRect.{dock_node.pos, dock_node.pos + dock_node.size}
}

/** ImGuiDockNode::SetLocalFlags: local_flags set, and merged_flags with them. */
dock_node_set_local_flags :: fn(dock_node : ptr[mut ImGuiDockNode], flags : ImGuiDockNodeFlags) {
    dock_node.local_flags = flags
    dock_node_update_merged_flags(dock_node)
}

/** ImGuiDockNode::UpdateMergedFlags: merged_flags worked out again from the shared, local and windows' flags. */
dock_node_update_merged_flags :: fn(dock_node : ptr[mut ImGuiDockNode]) {
    dock_node.merged_flags = dock_node.shared_flags | dock_node.local_flags | dock_node.local_flags_in_windows
}

/*
 * List of colors that are stored at the time of Begin() into Docked Windows.
 * We currently store the packed colors in a simple array window->DockStyle.Colors[].
 * A better solution may involve appending into a log of colors in ImGuiContext + store offsets into those arrays in
 * ImGuiWindow, but it would be more complex as we'd need to double-buffer both as e.g. drop target may refer to window
 * from last frame.
 */
ImGuiWindowDockStyleCol :: enum #backed_by(u32) {
    Text,
    TabHovered,
    TabFocused,
    TabSelected,
    TabSelectedOverline,
    TabDimmed,
    TabDimmedSelected,
    TabDimmedSelectedOverline,
    UnsavedMarker,
}
ImGuiWindowDockStyleCol_COUNT :: 9

/*
 * We don't store style.Alpha: dock_node->LastBgColor embeds it and otherwise it would only affect the docking tab,
 * which intuitively I would say we don't want to.
 */
ImGuiWindowDockStyle :: struct {
    colors : u32[ImGuiWindowDockStyleCol_COUNT],
}

ImGuiDockContext :: struct {
    /** Map ID -> ImGuiDockNode*: Active nodes */
    nodes             : ImGuiStorage,
    requests          : ImGuiDockRequest[..],
    nodes_settings    : ImGuiDockNodeSettings[..],
    want_full_rebuild : bool,
}

// [SECTION] Viewport support

/*
 * ImGuiViewport Private/Internals fields (cardinal sin: we are using inheritance!)
 * Every instance of ImGuiViewport is in fact a ImGuiViewportP.
 */
ImGuiViewportP :: struct {
    using ImGuiViewport,
    /** Set when the viewport is owned by a window (and ImGuiViewportFlags_CanHostOtherWindows is NOT set) */
    window : ptr[mut ImGuiWindow]?,
    idx : i32 = -1,
    /** Last frame number this viewport was activated by a window */
    last_frame_active : i32 = -1,
    /**
     * Last stamp number from when a window hosted by this viewport was focused (by comparing this value between two
     * viewports we have an implicit viewport z-order we use as fallback)
     */
    last_focused_stamp_count : i32 = -1,
    last_name_hash           : ImGuiID,
    last_pos                 : ImVec2,
    last_size                : ImVec2,
    /** Window opacity (when dragging dockable windows/viewports we make them transparent) */
    alpha : f32 = 1.0,
    last_alpha : f32 = 1.0,
    /**
     * Instead of maintaining a LastFocusedWindow (which may be harder to correctly maintain), we merely store whether
     * nav_window != NULL last time the viewport was focused.
     */
    last_focused_had_nav_window : bool,
    platform_monitor : i16 = -1,
    /**
     * Convenience background (0) and foreground (1) draw lists. We use them to draw software mouser cursor when
     * io.mouse_draw_cursor is set and to draw most debug overlays.
     */
    bg_fg_draw_lists : Optional[ptr[mut ImDrawList]][2],
    /** Last frame the background (0) and foreground (1) draw lists were used. */
    bg_fg_draw_lists_last_frame_active : i32[2] = i32.[-1, -1],
    /** Timestamps for Gc. */
    bg_fg_draw_lists_last_time_active : f32[2] = f32.[-1, -1],
    draw_data_p : ImDrawData,
    /** Temporary data while building final ImDrawData */
    draw_data_builder  : ImDrawDataBuilder,
    last_platform_pos  : ImVec2 = f32.[FLT_MAX, FLT_MAX],
    last_platform_size : ImVec2 = f32.[FLT_MAX, FLT_MAX],
    last_renderer_size : ImVec2 = f32.[FLT_MAX, FLT_MAX],
    /** Work Area inset locked for the frame. GetWorkRect() always fits within GetMainRect(). */
    work_inset_min : ImVec2,
    /** " */
    work_inset_max : ImVec2,
    /** Work Area inset accumulator for current frame, to become next frame's WorkInset */
    build_work_inset_min : ImVec2,
    /** " */
    build_work_inset_max : ImVec2,
}

/*
 * Upstream's ~ImGuiViewportP() deletes bg_fg_draw_lists[0] and [1] when they're set: whoever frees a viewport must
 * free them.
 */

viewport_p_clear_request_flags :: fn(viewport_p : ptr[mut ImGuiViewportP]) {
    viewport_p.platform_request_close = false
    viewport_p.platform_request_move = false
    viewport_p.platform_request_resize = false
}

/*
 * Calculate work rect pos/size given a set of offset (we have 1 pair of offset for rect locked from last frame data,
 * and 1 pair for currently building rect)
 */
viewport_p_calc_work_rect_pos :: fn(viewport_p : ptr[ImGuiViewportP], inset_min : ImVec2) -> ImVec2 {
    return f32.[viewport_p.pos.x + inset_min.x, viewport_p.pos.y + inset_min.y]
}

viewport_p_calc_work_rect_size :: fn(
    viewport_p : ptr[ImGuiViewportP],
    inset_min : ImVec2,
    inset_max : ImVec2
) -> ImVec2 {
    return f32.[
        max(0, viewport_p.size.x - inset_min.x - inset_max.x),
        max(0, viewport_p.size.y - inset_min.y - inset_max.y)
    ]
}

// Update public fields
viewport_p_update_work_rect :: fn(viewport_p : ptr[mut ImGuiViewportP]) {
    viewport_p.work_pos = viewport_p_calc_work_rect_pos(viewport_p, viewport_p.work_inset_min)
    viewport_p.work_size = viewport_p_calc_work_rect_size(
        viewport_p,
        viewport_p.work_inset_min,
        viewport_p.work_inset_max
    )
}

/*
 * Helpers to retrieve ImRect (we don't need to store BuildWorkRect as every access tend to change it, hence the code
 * asymmetry)
 */
viewport_p_get_main_rect :: fn(viewport_p : ptr[ImGuiViewportP]) -> ImRect {
    return ImRect.{viewport_p.pos, viewport_p.pos + viewport_p.size}
}

viewport_p_get_work_rect :: fn(viewport_p : ptr[ImGuiViewportP]) -> ImRect {
    return ImRect.{viewport_p.work_pos, viewport_p.work_pos + viewport_p.work_size}
}

viewport_p_get_build_work_rect :: fn(viewport_p : ptr[ImGuiViewportP]) -> ImRect {
    pos :: viewport_p_calc_work_rect_pos(viewport_p, viewport_p.build_work_inset_min)
    size :: viewport_p_calc_work_rect_size(viewport_p, viewport_p.build_work_inset_min, viewport_p.build_work_inset_max)
    return ImRect.{pos, pos + size}
}

// [SECTION] Settings support

/*
 * Windows data saved in imgui.ini file
 * Because we never destroy or rename ImGuiWindowSettings, we can store the names in a separate buffer easily.
 * (this is designed to be stored in a ImChunkStream buffer, with the variable-length Name following our structure)
 */
ImGuiWindowSettings :: struct {
    id : ImGuiID,
    /** NB: Settings positions are stored RELATIVE to the viewport! Whereas runtime ones are absolute positions. */
    pos          : ImVec2ih,
    size         : ImVec2ih,
    viewport_pos : ImVec2ih,
    viewport_id  : ImGuiID,
    /**
     * ID of last known dock_node (even if the dock_node is invisible because it has only 1 active window), or 0 if
     * none.
     */
    dock_id : ImGuiID,
    /** ID of window class if specified */
    class_id : ImGuiID,
    /**
     * Order of the last time the window was visible within its dock_node. This is used to reorder windows that are
     * reappearing on the same frame. The same value may be shared by windows that were active and windows that were
     * not.
     */
    dock_order     : i16 = -1,
    last_used_date : ImGuiPackedDate,
    collapsed      : bool,
    is_child       : bool,
    /** Set when loaded from .ini data (to enable merging/loading .ini data into an already running context) */
    want_apply : bool,
    /** Set to invalidate/delete the settings entry */
    want_delete : bool,
}

/**
 * ImGuiWindowSettings::GetName: the name stored after the settings, zero-terminated, by create_new_window_settings.
 *
 * @param window_settings Settings in g.settings_windows, as only there is a name after them.
 * @return The name, in the settings' chunk, good until g.settings_windows next changes.
 */
window_settings_get_name :: fn(window_settings : ptr[mut ImGuiWindowSettings]) -> string {
    // Upstream reads to the zero after (this + 1); the chunk's size, before it, bounds the read here
    chunk_size :: cast[ptr[i32]](cast[rawptr](cast[usize](window_settings) - CHUNK_STREAM_HDR_SZ))^
    room :: cast[usize](max(chunk_size, 0))
    used :: CHUNK_STREAM_HDR_SZ + size_of(ImGuiWindowSettings)
    name_at :: cast[ptr[u8]](cast[rawptr](cast[usize](window_settings) + size_of(ImGuiWindowSettings)))
    return text_before_zero(view_of(name_at, if room > used { room - used } else { 0 }))
}

ImGuiSettingsCleanupArgs :: struct {
    /**
     * Set to restrict cleanup to a given .ini type, e.g. == ImHashStr("Window"), ImHashStr("Table"). Otherwise every
     * types supporting Cleanup will be affected.
     */
    type_hash_filter : ImGuiID,
    /** Enable to discard entries older than XX months. */
    discard_older_than_months : i32,
    /** Enable to discard entries missing a date. */
    discard_when_missing_date : bool,
    /** Enable to discard all entries = same as calling clear_ini_settings except it may be filtered. */
    discard_all : bool,
    /** Enable to write current session_date to all supporting entries. // Let us know in #9460 if you use this. */
    set_current_session_date_to_all : bool,
    /**
     * Enable to write current session_date to all supporting entries missing a date. // Let us know in #9460 if you use
     * this.
     */
    set_current_session_date_when_missing_date : bool,
    /** [Internal] */
    discard_older_than_date : i32,
}

ImGuiSettingsHandler :: struct {
    /** Short description stored in .ini file. Disallowed characters: '[' ']' */
    type_name : string,
    /** == ImHashStr(type_name) */
    type_hash : ImGuiID,
    /** Clear all settings data */
    clear_all_fn : (fn(ctx : ptr[mut ImGuiContext], handler : ptr[mut ImGuiSettingsHandler]))?,
    /** Read: Called before reading (in registration order) */
    read_init_fn : (fn(ctx : ptr[mut ImGuiContext], handler : ptr[mut ImGuiSettingsHandler]))?,
    /** Read: Called when entering into a new ini entry e.g. "[Window][Name]" */
    read_open_fn : (fn(ctx : ptr[mut ImGuiContext], handler : ptr[mut ImGuiSettingsHandler], name : string) -> rawptr)?,
    /** Read: Called for every line of text within an ini entry */
    read_line_fn : (fn(
        ctx : ptr[mut ImGuiContext],
        handler : ptr[mut ImGuiSettingsHandler],
        entry : rawptr,
        line : string
    ))?,
    /** Read: Called after reading (in registration order) */
    apply_all_fn : (fn(ctx : ptr[mut ImGuiContext], handler : ptr[mut ImGuiSettingsHandler]))?,
    /** Write: Output every entries into 'out_buf' */
    write_all_fn : (fn(
        ctx : ptr[mut ImGuiContext],
        handler : ptr[mut ImGuiSettingsHandler],
        out_buf : ptr[mut ImGuiTextBuffer]
    ))?,
    /** Cleanup/patch settings */
    cleanup_fn : (fn(
        ctx : ptr[mut ImGuiContext],
        handler : ptr[mut ImGuiSettingsHandler],
        args : ptr[mut ImGuiSettingsCleanupArgs]
    ))?,
    user_data : rawptr,
}

// [SECTION] Localization support

/*
 * This is experimental and not officially supported, it'll probably fall short of features, if/when it does we may
 * backtrack.
 */
ImGuiLocKey :: enum #backed_by(u32) {
    VersionStr,
    TableSizeOne,
    TableSizeAllFit,
    TableSizeAllDefault,
    TableReset,
    TableResetOrder,
    TableResetVisibility,
    TableResetSizing,
    WindowingMainMenuBar,
    WindowingPopup,
    WindowingUntitled,
    OpenLink_s,
    CopyLink,
    DockingHideTabBar,
    DockingHoldShiftToDock,
    DockingDragToUndockOrMoveNode,
}
ImGuiLocKey_COUNT :: 16

ImGuiLocEntry :: struct {
    key : ImGuiLocKey,
    text : string,
}

// [SECTION] Error handling, State recovery support

/**
 * IM_ASSERT_USER_ERROR: a recoverable user error. When expr is false it's logged by error_log, which also says whether
 * to assert, as io.config_error_recovery_enable_assert asks.
 *
 * Upstream's IM_ASSERT_USER_ERROR_RET and IM_ASSERT_USER_ERROR_RETV are this and a return at the call site:
 * `if !im_assert_user_error(g, expr, msg) { return void }`.
 *
 * @param expr What's expected to hold.
 * @param msg What the user did wrong, as the log and the assertion say it.
 * @return expr.
 */
im_assert_user_error :: fn(g : ptr[mut ImGuiContext], expr : bool, msg : string, location := #caller_location) -> bool {
    if !expr {
        if error_log(g, msg) {
            runtime.assert(expr, msg, location)
        }
    }
    return expr
}

/** Function signature for g.error_callback */
ImGuiErrorCallback :: alias fn(ctx : ptr[mut ImGuiContext], user_data : rawptr, msg : string)

// [SECTION] Metrics, Debug Tools

// See IMGUI_DEBUG_LOG() and IMGUI_DEBUG_LOG_XXX() macros.
ImGuiDebugLogFlags_None : ImGuiDebugLogFlags : 0
/** Error submitted by IM_ASSERT_USER_ERROR() */
ImGuiDebugLogFlags_EventError        : ImGuiDebugLogFlags : 1 << 0
ImGuiDebugLogFlags_EventActiveId     : ImGuiDebugLogFlags : 1 << 1
ImGuiDebugLogFlags_EventFocus        : ImGuiDebugLogFlags : 1 << 2
ImGuiDebugLogFlags_EventPopup        : ImGuiDebugLogFlags : 1 << 3
ImGuiDebugLogFlags_EventNav          : ImGuiDebugLogFlags : 1 << 4
ImGuiDebugLogFlags_EventClipper      : ImGuiDebugLogFlags : 1 << 5
ImGuiDebugLogFlags_EventSelection    : ImGuiDebugLogFlags : 1 << 6
ImGuiDebugLogFlags_EventIO           : ImGuiDebugLogFlags : 1 << 7
ImGuiDebugLogFlags_EventFont         : ImGuiDebugLogFlags : 1 << 8
ImGuiDebugLogFlags_EventInputRouting : ImGuiDebugLogFlags : 1 << 9
ImGuiDebugLogFlags_EventDocking      : ImGuiDebugLogFlags : 1 << 10
ImGuiDebugLogFlags_EventViewport     : ImGuiDebugLogFlags : 1 << 11
ImGuiDebugLogFlags_EventTable        : ImGuiDebugLogFlags : 1 << 12
ImGuiDebugLogFlags_EventMask_        : ImGuiDebugLogFlags : ImGuiDebugLogFlags_EventError
    | ImGuiDebugLogFlags_EventActiveId
    | ImGuiDebugLogFlags_EventFocus
    | ImGuiDebugLogFlags_EventPopup
    | ImGuiDebugLogFlags_EventNav
    | ImGuiDebugLogFlags_EventClipper
    | ImGuiDebugLogFlags_EventSelection
    | ImGuiDebugLogFlags_EventTable
    | ImGuiDebugLogFlags_EventIO
    | ImGuiDebugLogFlags_EventFont
    | ImGuiDebugLogFlags_EventInputRouting
    | ImGuiDebugLogFlags_EventDocking
    | ImGuiDebugLogFlags_EventViewport
/** Also send output to TTY */
ImGuiDebugLogFlags_OutputToTTY : ImGuiDebugLogFlags : 1 << 20
/** Also send output to Debugger Console [Windows only] */
ImGuiDebugLogFlags_OutputToDebugger : ImGuiDebugLogFlags : 1 << 21
/** Also send output to Dear ImGui Test Engine */
ImGuiDebugLogFlags_OutputToTestEngine : ImGuiDebugLogFlags : 1 << 22

ImGuiDebugAllocEntry :: struct {
    frame_count : i32,
    alloc_count : i16,
    free_count : i16,
}

ImGuiDebugAllocInfo :: struct {
    /** Number of call to mem_alloc. */
    total_alloc_count : i32,
    total_free_count : i32,
    /** Current index in buffer */
    last_entries_idx : i16,
    /** Track last 6 frames that had allocations */
    last_entries_buf : ImGuiDebugAllocEntry[6],
}

ImGuiMetricsConfig :: struct {
    show_debug_log                 : bool,
    show_id_stack_tool             : bool,
    show_windows_rects             : bool,
    show_windows_begin_order       : bool,
    show_tables_rects              : bool,
    show_draw_cmd_mesh             : bool = true,
    show_draw_cmd_bounding_boxes   : bool = true,
    show_text_encoding_viewer      : bool,
    show_texture_used_rect         : bool,
    show_docking_nodes             : bool,
    show_windows_rects_type        : i32  = -1,
    show_tables_rects_type         : i32  = -1,
    highlight_monitor_idx          : i32  = -1,
    highlight_viewport_id          : ImGuiID,
    settings_discard_months        : i32  = 6,
    settings_highlight_old_entries : bool,
    show_font_preview              : bool = true,
}

/**
 * ShowMetricsWindow's function statics, upstream's: g.metrics_window_statics. The port's own (README, Upstream's
 * Statics).
 */
ImGuiMetricsWindowStatics :: struct {
    /** Upstream: static char buf[64], the UTF-8 encoding viewer's text, zero-terminated. */
    text_encoding_buf : u8[64],
    /**
     * Upstream: static ImVector<ImGuiViewportP*> viewports, the viewports sorted for "Inferred Z order"; from the
     * context's allocator, freed with the context.
     */
    viewports : ptr[mut ImGuiViewportP][..],
    /** Upstream: static bool root_nodes_only = true, the Docking node's "List root nodes". */
    root_nodes_only : bool = true,
}

ImGuiStackLevelInfo :: struct {
    id : ImGuiID,
    /** >= 1: Sub-query in progress */
    query_frame_count : i8,
    /** Sub-query obtained result from debug_hook_id_info */
    query_success : bool,
    /** ImGuiDataType */
    data_type : i8 = -1,
    /** -1 or offset into parent's ResultsPathsBuf */
    desc_offset : i32 = -1,
}

ImGuiDebugItemPathQuery :: struct {
    /** ID to query details for. */
    main_id : ImGuiID,
    /** Used to disambiguate the case when ID == 0 and e.g. some code calls PushOverrideID(0). */
    active : bool,
    /** All sub-queries are finished (some may have failed). */
    complete : bool,
    /** -1: query stack + init Results, >= 0: filling individual stack level. */
    step             : i8,
    results          : ImGuiStackLevelInfo[..],
    results_desc_buf : ImGuiTextBuffer,
    result_path_buf  : ImGuiTextBuffer,
}

// State for ID Stack tool queries
ImGuiIDStackTool :: struct {
    opt_hex_encode_non_ascii_chars  : bool = true,
    opt_copy_to_clipboard_on_ctrl_c : bool,
    last_active_frame               : i32  = -1,
    copy_to_clipboard_last_time     : f32  = -FLT_MAX,
}

// [SECTION] Generic context hooks

ImGuiContextHookCallback :: alias fn(ctx : ptr[mut ImGuiContext], hook : ptr[mut ImGuiContextHook])

ImGuiContextHookType :: enum #backed_by(u32) {
    NewFramePre,
    NewFramePost,
    EndFramePre,
    EndFramePost,
    RenderPre,
    RenderPost,
    Shutdown,
    PendingRemoval_,
}

ImGuiContextHook :: struct {
    /** A unique ID assigned by add_context_hook */
    hook_id   : ImGuiID,
    type_     : ImGuiContextHookType,
    owner     : ImGuiID,
    callback  : ImGuiContextHookCallback?,
    user_data : rawptr,
}

ImGuiDemoMarkerCallback :: alias fn(file : string, line : i32, section : string)

// [SECTION] ImGuiContext (main Dear ImGui context)

/*
 * Upstream's constructor picks ConfigNavWindowingKeyNext/Prev from io.ConfigMacOSXBehaviors, which it has just set to
 * defined(__APPLE__): the target's OS picks them here.
 */
#if OS == .Mac {
    ImGuiContext_ConfigNavWindowingKeyNextDefault :: ImGuiMod_Super | cast[ImGuiKeyChord](ImGuiKey.Tab)
    ImGuiContext_ConfigNavWindowingKeyPrevDefault :: ImGuiMod_Super | ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.Tab)
}
#else {
    ImGuiContext_ConfigNavWindowingKeyNextDefault :: ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.Tab)
    ImGuiContext_ConfigNavWindowingKeyPrevDefault :: ImGuiMod_Ctrl | ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.Tab)
}

/** ImGuiContext.mixed_value_label's default, a constant since a string literal can't be an optional's default. */
ImGuiContext_MixedValueLabelDefault : string? : "-"

ImGuiContext :: struct {
    initialized : bool,
    /** Set by new_frame, cleared by end_frame */
    within_frame_scope : bool,
    /** Set by new_frame, cleared by end_frame when the implicit debug window has been pushed */
    within_frame_scope_with_implicit_window : bool,
    /**
     * Will call test engine hooks: ImGuiTestEngineHook_ItemAdd(), ImGuiTestEngineHook_ItemInfo(),
     * ImGuiTestEngineHook_Log()
     */
    test_engine_hook_items     : bool,
    frame_count                : i32,
    frame_count_ended          : i32 = -1,
    frame_count_platform_ended : i32 = -1,
    frame_count_rendered       : i32 = -1,
    time                       : f64,
    /** Storage for a context name (to facilitate debugging multi-context setups) */
    context_name : u8[16],
    io           : ImGuiIO,
    platform_io  : ImGuiPlatformIO,
    style        : ImGuiStyle,
    /** = g.io.config_flags at the time of new_frame */
    config_flags_curr_frame : ImGuiConfigFlags,
    config_flags_last_frame : ImGuiConfigFlags,
    /** List of font atlases used by the context (generally only contains g.io.fonts aka the main font atlas) */
    font_atlases : ptr[mut ImFontAtlas][..],
    /** Currently bound font. (== font_stack.back().Font) */
    font : ptr[mut ImFont]?,
    /** Currently bound font at currently bound size. (== Font->GetFontBaked(font_size)) */
    font_baked : ptr[mut ImFontBaked]?,
    /**
     * Currently bound font size == line height (== font_size_base + externals scales applied in the
     * update_current_font_size function).
     */
    font_size : f32,
    /** Font size before scaling == style.font_size_base == value passed to push_font when specified. */
    font_size_base : f32,
    /** == font_baked.size / font_size. Scale factor over baked size. Rarely used nowadays, very often == 1.0f. */
    font_baked_scale : f32,
    /** Current font density. Used by all calls to get_font_baked. */
    current_pixel_density : f32 = 1.0,
    /** Current window/viewport dpi_scale == current_viewport.dpi_scale */
    current_dpi_scale : f32,
    /*
     * Upstream holds an ImDrawListSharedData by value; here it's on the heap, made and freed with the context, since
     * draw lists keep a pointer to it, and one into a `g` parameter can't be stored.
     */
    draw_list_shared_data : ptr[mut ImDrawListSharedData],
    /** Set within end_child */
    within_end_child_id : ImGuiID,
    /** Set within end_popup */
    within_end_popup_id : ImGuiID,
    /** Test engine user data */
    test_engine : rawptr,
    /**
     * Upstream: the extern ImGuiTestEngineHook_* functions a test engine links in. Hemera has no mutable globals, so a
     * test engine sets its own here; a hook left null isn't called.
     */
    test_engine_hooks : ImGuiTestEngineHooks,
    /** Input events which will be trickled/written into IO structure. */
    input_events_queue : ImGuiInputEvent[..],
    /**
     * Past input events processed in new_frame. This is to allow domain-specific application to access e.g mouse/pen
     * trail.
     */
    input_events_trail : ImGuiInputEvent[..],
    input_events_next_mouse_source : ImGuiMouseSource = .Mouse,
    input_events_next_event_id : u32 = 1,
    /** Windows, sorted in display order, back to front */
    windows : ptr[mut ImGuiWindow][..],
    /** Root windows, sorted in focus order, back to front. */
    windows_focus_order : ptr[mut ImGuiWindow][..],
    /** Temporary buffer used in end_frame to reorder windows so parents are kept before their child */
    windows_temp_sort_buffer : ptr[mut ImGuiWindow][..],
    current_window_stack : ImGuiWindowStackData[..],
    /** Map window's ImGuiID to ImGuiWindow* */
    windows_by_id : ImGuiStorage,
    /** Number of unique windows submitted by frame */
    windows_active_count : i32,
    /**
     * Padding around resizable windows for which hovering on counts as hovering the window ==
     * ImMax(style.touch_extra_padding, style.window_border_hover_padding). This isn't so multi-dpi friendly.
     */
    windows_border_hover_padding : f32,
    /** Set to break in begin call. */
    debug_break_in_window : ImGuiID,
    /** Window being drawn into */
    current_window : ptr[mut ImGuiWindow]?,
    /** Window the mouse is hovering. Will typically catch mouse inputs. */
    hovered_window : ptr[mut ImGuiWindow]?,
    /** Hovered window ignoring moving_window. Only set if moving_window is set. */
    hovered_window_under_moving_window : ptr[mut ImGuiWindow]?,
    /**
     * Window the mouse is hovering. Filled even with _NoMouse. This is currently useful for multi-context compositors.
     */
    hovered_window_before_clear : ptr[mut ImGuiWindow]?,
    /**
     * Track the window we clicked on (in order to preserve focus). The actual window that is moved is generally
     * moving_window.root_window_dock_tree.
     */
    moving_window : ptr[mut ImGuiWindow]?,
    /**
     * Track the window we started mouse-wheeling on. Until a timer elapse or mouse has moved, generally keep scrolling
     * the same window even if during the course of scrolling the mouse ends up hovering a child window.
     */
    wheeling_window : ptr[mut ImGuiWindow]?,
    wheeling_window_ref_mouse_pos : ImVec2,
    /** This may be set one frame before wheeling_window is != NULL */
    wheeling_window_start_frame     : i32 = -1,
    wheeling_window_scrolled_frame  : i32 = -1,
    wheeling_window_release_timer   : f32,
    wheeling_window_wheel_remainder : ImVec2,
    wheeling_axis_avg               : ImVec2,
    /**
     * Value replacement when displaying a mixed value. Default to "-" (Unreal uses "Multiple values", Unity uses
     * "---"). May be interpreted as a format: must not contain single %. Set to NULL to display original value.
     */
    mixed_value_label : string? = ImGuiContext_MixedValueLabelDefault,
    /** Set when we detect multiple items with the same identifier */
    debug_draw_id_conflicts_id : ImGuiID,
    /**
     * Will call core hooks: debug_hook_id_info from GetID functions, used by ID Stack Tool [next hovered_id/active_id
     * to not pull in an extra cache-line]
     */
    debug_hook_id_info_id : ImGuiID,
    /** Hovered widget, filled during the frame */
    hovered_id : ImGuiID,
    hovered_id_previous_frame : ImGuiID,
    /** Count numbers of items using the same ID as last frame's hovered id */
    hovered_id_previous_frame_item_count : i32,
    /** Measure contiguous hovering time */
    hovered_id_timer : f32,
    /** Measure contiguous hovering time where the item has not been active */
    hovered_id_not_active_timer : f32,
    hovered_id_allow_overlap : bool,
    /**
     * At least one widget passed the rect test, but has been discarded by disabled flag or popup inhibit. May be true
     * even if hovered_id == 0.
     */
    hovered_id_is_disabled : bool,
    /** Disable item_add clipping, essentially a memory-locality friendly copy of log_enabled */
    item_unclip_by_log : bool,
    any_id_has_been_edited_this_frame : bool,
    /** Active widget */
    active_id : ImGuiID,
    /** Active widget has been seen this frame (we can't use a bool as the active_id may change within the frame) */
    active_id_is_alive : ImGuiID,
    active_id_timer : f32,
    /** Set at the time of activation for one frame */
    active_id_is_just_activated : bool,
    /** Active ID was selected at the time of activating */
    active_id_was_selected : bool,
    /** Active ID was sole selection at the time of activating */
    active_id_was_sole_selected : bool,
    /** Active widget allows another widget to steal active id (generally for overlapping widgets, but not always) */
    active_id_allow_overlap : bool,
    /** Disable losing active id if the active id window gets unfocused. */
    active_id_no_clear_on_focus_loss : bool,
    /**
     * Track whether the active id led to a press (this is to allow changing between PressOnClick and PressOnRelease
     * without pressing twice). Used by range_select branch.
     */
    active_id_has_been_pressed_before : bool,
    /** Was the value associated to the widget Edited over the course of the Active state. */
    active_id_has_been_edited_before     : bool,
    active_id_has_been_edited_this_frame : bool,
    active_id_from_shortcut              : bool,
    active_id_mouse_button               : i8 = -1,
    /**
     * When clicking a disabled item we set active_id=window.move_id to avoid interference with widget code. Actual item
     * ID is stored here.
     */
    active_id_disabled_id : ImGuiID,
    /** Clicked offset from upper-left corner, if applicable (currently only set by ButtonBehavior) */
    active_id_click_offset : ImVec2 = f32.[-1, -1],
    /** Activating source: ImGuiInputSource.Mouse OR ImGuiInputSource.Keyboard OR ImGuiInputSource.Gamepad */
    active_id_source         : ImGuiInputSource,
    active_id_window         : ptr[mut ImGuiWindow]?,
    active_id_previous_frame : ImGuiID,
    deactivated_item_data    : ImGuiDeactivatedItemData,
    /** Backup of initial value at the time of activation. ONLY SET BY SPECIFIC WIDGETS: DragXXX and SliderXXX. */
    active_id_value_on_activation : ImGuiDataTypeStorage,
    /** Store the last non-zero active_id, useful for animation. */
    last_active_id : ImGuiID,
    /** Store the last non-zero active_id timer since the beginning of activation, useful for animation. */
    last_active_id_timer : f32,
    last_active_id_was_selected : bool,
    last_active_id_was_sole_selected : bool,
    /** Record the last time key mods changed (affect repeat delay when using shortcut logic) */
    last_key_mods_change_time : f64 = -1.0,
    /** Record the last time key mods changed away from being 0 (affect repeat delay when using shortcut logic) */
    last_key_mods_change_from_none_time : f64 = -1.0,
    /** Record the last time a keyboard key (ignore mouse/gamepad ones) was pressed. */
    last_keyboard_key_press_time : f64 = -1.0,
    /** Lookup to tell if a key can emit char input, see is_key_chord_potentially_char_input. sizeof() = 20 bytes */
    keys_may_be_char_input : ImBitArrayForNamedKeys,
    keys_owner_data : ImGuiKeyOwnerData[ImGuiKey_NamedKey_COUNT],
    keys_routing_table : ImGuiKeyRoutingTable,
    /** Active widget will want to read those nav move requests (e.g. can activate a button and move away from it) */
    active_id_using_nav_dir_mask : u32,
    /**
     * Active widget will want to read all keyboard keys inputs. (this is a shortcut for not taking ownership of 100+
     * keys, frequently used by drag operations)
     */
    active_id_using_all_keyboard_keys : bool,
    /** Set to break in set_shortcut_routing/shortcut calls. */
    debug_break_in_shortcut_routing : ImGuiKeyChord,
    /**
     * Value for currently appending items == g.focus_scope_stack.back(). Not to be mistaken with g.nav_focus_scope_id.
     */
    current_focus_scope_id : ImGuiID,
    /** Value for currently appending items == g.item_flags_stack.back() */
    current_item_flags : ImGuiItemFlags,
    /**
     * Storage for debug_locate_item_on_hover feature: this is read by item_add so we keep it in a hot/cached location
     */
    debug_locate_id : ImGuiID,
    /** Storage for SetNextItem** functions */
    next_item_data : ImGuiNextItemData,
    /** Storage for last submitted item (setup by ItemAdd) */
    last_item_data : ImGuiLastItemData,
    /** Storage for SetNextWindow** functions */
    next_window_data : ImGuiNextWindowData,
    debug_show_group_rects : bool,
    /** Request full GC */
    gc_compact_all : bool,
    /**
     * (Keep close to color_stack to share cache line). Upstream's constructor sets it to ImGuiCol_COUNT (nothing
     * flashing), which can't be an enum field's default: whoever makes the context must set it.
     */
    debug_flash_style_color_idx : ImGuiCol,
    /** Stack for push_style_color/pop_style_color - inherited by begin */
    color_stack : ImGuiColorMod[..],
    /** Stack for push_style_var/pop_style_var - inherited by begin */
    style_var_stack : ImGuiStyleMod[..],
    /** Stack for push_font/pop_font - inherited by begin */
    font_stack : ImFontStackData[..],
    /** Stack for push_focus_scope/pop_focus_scope - inherited by begin_child, pushed into by begin */
    focus_scope_stack : ImGuiFocusScopeData[..],
    /** Stack for push_item_flag/pop_item_flag - inherited by begin */
    item_flags_stack : ImGuiItemFlags[..],
    /** Stack for begin_group/end_group - not inherited by begin */
    group_stack : ImGuiGroupData[..],
    /** Which popups are open (persistent) */
    open_popup_stack : ImGuiPopupData[..],
    /** Which level of begin_popup we are in (reset every frame) */
    begin_popup_stack : ImGuiPopupData[..],
    /** Stack for tree_node */
    tree_node_stack : ImGuiTreeNodeStackData[..],
    /**
     * Active viewports (always 1+, and generally 1 unless multi-viewports are enabled). Each viewport holds its copy of
     * ImDrawData.
     */
    viewports : ptr[mut ImGuiViewportP][..],
    /** We track changes of viewport (happening in Begin) so we can call Platform_OnChangedViewport() */
    current_viewport : ptr[mut ImGuiViewportP]?,
    mouse_viewport : ptr[mut ImGuiViewportP]?,
    /**
     * Last known viewport that was hovered by mouse (even if we are not hovering any viewport any more) + honoring the
     * _NoInputs flag.
     */
    mouse_last_hovered_viewport : ptr[mut ImGuiViewportP]?,
    platform_last_focused_viewport_id : ImGuiID,
    /** Virtual monitor used as fallback if backend doesn't provide monitor information. */
    fallback_monitor : ImGuiPlatformMonitor,
    /** Bounding box of all platform monitors */
    platform_monitors_full_work_rect : ImRect,
    /** Unique sequential creation counter (mostly for testing/debugging) */
    viewport_created_count : i32,
    /** Unique sequential creation counter (mostly for testing/debugging) */
    platform_windows_created_count : i32,
    /** Every time the front-most window changes, we stamp its viewport with an incrementing counter */
    viewport_focused_stamp_count : i32,
    /** Nav focus cursor/rectangle is visible? We hide it after a mouse click. We show it after a nav move. */
    nav_cursor_visible : bool,
    /** Disable mouse hovering highlight. Highlight navigation focused item instead of mouse hovered item. */
    nav_highlight_item_under_nav : bool,
    /** When set we will update mouse position if io.config_nav_move_set_mouse_pos is set (not enabled by default) */
    nav_mouse_pos_dirty : bool,
    /** Nav widget has been seen this frame ~~ nav_rect_rel is valid */
    nav_id_is_alive : bool,
    /** Focused item for navigation */
    nav_id : ImGuiID,
    /** Focused window for navigation. Could be called 'FocusedWindow' */
    nav_window : ptr[mut ImGuiWindow]?,
    /**
     * Focused focus scope (e.g. selection code often wants to "clear other items" when landing on an item of the same
     * scope)
     */
    nav_focus_scope_id : ImGuiID,
    /** Focused layer (main scrolling layer, or menu/title bar layer) */
    nav_layer : ImGuiNavLayer,
    nav_id_item_flags : ImGuiItemFlags,
    /**
     * ~~ (g.active_id == 0) && (IsKeyPressed(ImGuiKey.Space) || IsKeyDown(ImGuiKey.Enter) ||
     * IsKeyPressed(ImGuiKey_NavGamepadActivate)) ? nav_id : 0, also set when calling activate_item_by_id
     */
    nav_activate_id : ImGuiID,
    /**
     * ~~ IsKeyDown(ImGuiKey.Space) || IsKeyDown(ImGuiKey.Enter) || IsKeyDown(ImGuiKey_NavGamepadActivate) ? nav_id : 0
     */
    nav_activate_down_id : ImGuiID,
    /**
     * ~~ IsKeyPressed(ImGuiKey.Space) || IsKeyPressed(ImGuiKey.Enter) || IsKeyPressed(ImGuiKey_NavGamepadActivate) ?
     * nav_id : 0 (no repeat)
     */
    nav_activate_pressed_id : ImGuiID,
    nav_activate_flags : ImGuiActivateFlags,
    /**
     * Reversed copy focus scope stack for nav_id (should contains nav_focus_scope_id). This essentially follow the
     * window.parent_window_for_focus_route chain.
     */
    nav_focus_route                 : ImGuiFocusScopeData[..],
    nav_highlight_activated_id      : ImGuiID,
    nav_highlight_activated_timer   : f32,
    nav_open_context_menu_item_id   : ImGuiID,
    nav_open_context_menu_window_id : ImGuiID,
    /** Set by activate_item_by_id, queued until next frame. */
    nav_next_activate_id : ImGuiID,
    nav_next_activate_flags : ImGuiActivateFlags,
    /** Keyboard or Gamepad mode? THIS CAN ONLY BE ImGuiInputSource.Keyboard or ImGuiInputSource.Gamepad */
    nav_input_source : ImGuiInputSource = .Keyboard,
    /**
     * Last valid data passed to SetNextItemSelectionUser(), or -1. For current window. Not reset when focusing an item
     * that doesn't have selection data.
     */
    nav_last_valid_selection_user_data : ImGuiSelectionUserData = ImGuiSelectionUserData_Invalid,
    nav_cursor_hide_frames : i8,
    /** ~~ NavMoveRequest || nav_init_request this is to perform early out in item_add */
    nav_any_request : bool,
    /** Init request for appearing window to select first item */
    nav_init_request : bool,
    nav_init_request_from_move : bool,
    /** Init request result (first item of the window, or one for which set_item_default_focus was called) */
    nav_init_result : ImGuiNavItemData,
    /** Move request submitted, will process result on next new_frame */
    nav_move_submitted : bool,
    /** Move request submitted, still scoring incoming items */
    nav_move_scoring_items         : bool,
    nav_move_forward_to_next_frame : bool,
    nav_move_flags                 : ImGuiNavMoveFlags,
    nav_move_scroll_flags          : ImGuiScrollFlags,
    nav_move_key_mods              : ImGuiKeyChord,
    /** Direction of the move request (left/right/up/down) */
    nav_move_dir : ImGuiDir = .None,
    nav_move_dir_for_debug : ImGuiDir = .None,
    /** FIXME-NAV: Describe the purpose of this better. Might want to rename? */
    nav_move_clip_dir : ImGuiDir = .None,
    /**
     * Rectangle used for scoring, in screen space. Based of window.nav_rect_rel[], modified for directional navigation
     * scoring.
     */
    nav_scoring_rect : ImRect,
    /**
     * Some nav operations (such as PageUp/PageDown) enforce a region which clipper will attempt to always keep
     * submitted. Unset/invalid if inverted.
     */
    nav_scoring_no_clip_rect : ImRect,
    /** Metrics for debugging */
    nav_scoring_debug_count : i32,
    /** Generally -1 or +1, 0 when tabbing without a nav id */
    nav_tabbing_dir : i32,
    /** >0 when counting items for tabbing */
    nav_tabbing_counter : i32,
    /** Best move request candidate within nav_window */
    nav_move_result_local : ImGuiNavItemData,
    /**
     * Best move request candidate within nav_window that are mostly visible (when using
     * ImGuiNavMoveFlags_AlsoScoreVisibleSet flag)
     */
    nav_move_result_local_visible : ImGuiNavItemData,
    /**
     * Best move request candidate within nav_window's flattened hierarchy (when using ImGuiWindowFlags_NavFlattened
     * flag)
     */
    nav_move_result_other : ImGuiNavItemData,
    /** First tabbing request candidate within nav_window and flattened hierarchy */
    nav_tabbing_result_first : ImGuiNavItemData,
    /** Just navigated from this focus scope id (result of a successfully MoveRequest). */
    nav_just_moved_from_focus_scope_id : ImGuiID,
    /** Just navigated to this id (result of a successfully MoveRequest). */
    nav_just_moved_to_id : ImGuiID,
    /** Just navigated to this focus scope id (result of a successfully MoveRequest). */
    nav_just_moved_to_focus_scope_id : ImGuiID,
    nav_just_moved_to_key_mods : ImGuiKeyChord,
    /** Copy of ImGuiNavMoveFlags_IsTabbing. Maybe we should store whole flags. */
    nav_just_moved_to_is_tabbing : bool,
    /** Copy of ImGuiNavMoveFlags_IsTabbing. Maybe we should store whole flags. */
    nav_just_moved_to_is_init : bool,
    /**
     * Copy of move result's item_flags & ImGuiItemFlags_HasSelectionUserData). Maybe we should just store
     * ImGuiNavItemData.
     */
    nav_just_moved_to_has_selection_data : bool,
    /** = true. Enable tabbing (Tab, Shift+Tab). PLEASE LET ME KNOW IF YOU USE THIS. */
    config_nav_enable_tabbing : bool = true,
    /**
     * = true. Enable Ctrl+Tab by holding ImGuiKey.GamepadFaceLeft (== ImGuiKey_NavGamepadMenu). When false, the button
     * may still be used to toggle Menu layer.
     */
    config_nav_windowing_with_gamepad : bool = true,
    /**
     * = ImGuiMod_Ctrl | ImGuiKey.Tab (or ImGuiMod_Super | ImGuiKey.Tab on OS X). Set to 0 to disable. For
     * reconfiguration (see #4828)
     */
    config_nav_windowing_key_next : ImGuiKeyChord = ImGuiContext_ConfigNavWindowingKeyNextDefault,
    /** = ImGuiMod_Ctrl | ImGuiMod_Shift | ImGuiKey.Tab (or ImGuiMod_Super | ImGuiMod_Shift | ImGuiKey.Tab on OS X) */
    config_nav_windowing_key_prev : ImGuiKeyChord = ImGuiContext_ConfigNavWindowingKeyPrevDefault,
    /**
     * Target window when doing Ctrl+Tab (or Pad Menu + FocusPrev/Next), this window is temporarily displayed top-most!
     */
    nav_windowing_target : ptr[mut ImGuiWindow]?,
    /**
     * Record of last valid nav_windowing_target until dim_bg_ratio and nav_windowing_highlight_alpha becomes 0.0f, so
     * the fade-out can stay on it.
     */
    nav_windowing_target_anim : ptr[mut ImGuiWindow]?,
    /** Internal window actually listing the Ctrl+Tab contents */
    nav_windowing_list_window     : ptr[mut ImGuiWindow]?,
    nav_windowing_timer           : f32,
    nav_windowing_highlight_alpha : f32,
    nav_windowing_input_source    : ImGuiInputSource,
    /**
     * Set while Alt or GamepadMenu is held, may be cleared by other operations, and processed when releasing the key.
     */
    nav_windowing_toggle_layer : bool,
    /** Keyboard/gamepad key used when toggling to menu layer. */
    nav_windowing_toggle_key : ImGuiKey,
    nav_windowing_accum_delta_pos : ImVec2,
    nav_windowing_accum_delta_size : ImVec2,
    /** 0.0..1.0 animation when fading in a dimming background (for modal window and Ctrl+Tab list) */
    dim_bg_ratio : f32,
    drag_drop_active : bool,
    /** Set when within a BeginDragDropXXX/EndDragDropXXX block for a drag source. */
    drag_drop_within_source : bool,
    /** Set when within a BeginDragDropXXX/EndDragDropXXX block for a drag target. */
    drag_drop_within_target      : bool,
    drag_drop_source_flags       : ImGuiDragDropFlags,
    drag_drop_source_frame_count : i32 = -1,
    drag_drop_mouse_button       : i32 = -1,
    drag_drop_payload            : ImGuiPayload,
    /** Store rectangle of current target candidate (we favor small targets when overlapping) */
    drag_drop_target_rect : ImRect,
    /** Store clip_rect at the time of item's drawing */
    drag_drop_target_clip_rect     : ImRect,
    drag_drop_target_id            : ImGuiID,
    drag_drop_target_full_viewport : ImGuiID,
    drag_drop_accept_flags_curr    : ImGuiDragDropFlags,
    drag_drop_accept_flags_prev    : ImGuiDragDropFlags,
    /** Target item surface (we resolve overlapping targets by prioritizing the smaller surface) */
    drag_drop_accept_id_curr_rect_surface : f32,
    /** Target item id (set at the time of accepting the payload) */
    drag_drop_accept_id_curr : ImGuiID,
    /** Target item id from previous frame (we need to store this to allow for overlapping drag and drop targets) */
    drag_drop_accept_id_prev : ImGuiID,
    /** Last time a target expressed a desire to accept the source */
    drag_drop_accept_frame_count : i32 = -1,
    /** Set when holding a payload just made button_behavior return a press. */
    drag_drop_hold_just_pressed_id : ImGuiID,
    /** We don't expose the ImVector<> directly, ImGuiPayload only holds pointer+size */
    drag_drop_payload_buf_heap : u8[..],
    /** Local buffer for small payloads */
    drag_drop_payload_buf_local : u8[16],
    clipper_temp_data_stacked   : i32,
    clipper_temp_data           : ImGuiListClipperData[..],
    current_table               : ptr[mut ImGuiTable]?,
    /** Set to break in begin_table call. */
    debug_break_in_table : ImGuiID,
    /**
     * Temporary table data size (because we leave previous instances undestructed, we generally don't use
     * tables_temp_data.size)
     */
    tables_temp_data_stacked : i32,
    /** Temporary table data (buffers reused/shared across instances, support nesting) */
    tables_temp_data : ImGuiTableTempData[..],
    /** Persistent table data */
    tables : ImPool[ImGuiTable],
    /** Last used timestamp of each tables (SOA, for efficient GC) */
    tables_last_time_active         : f32[..],
    draw_channels_temp_merge_buffer : ImDrawChannel[..],
    current_tab_bar                 : ptr[mut ImGuiTabBar]?,
    tab_bars                        : ImPool[ImGuiTabBar],
    current_tab_bar_stack           : ImGuiPtrOrIndex[..],
    shrink_width_buffer             : ImGuiShrinkWidthItem[..],
    /** Basic tab_bar flags for dock nodes. PLEASE LET ME KNOW IF YOU ARE USING THIS. (#9596, #8800, #3421) */
    config_docking_tab_bar_flags : ImGuiTabBarFlags = ImGuiTabBarFlags_SaveSettings
        | ImGuiTabBarFlags_DockNode
        | ImGuiTabBarFlags_Reorderable
        | ImGuiTabBarFlags_AutoSelectNewTabs
        | ImGuiTabBarFlags_FittingPolicyMixed
        | ImGuiTabBarFlags_DrawSelectedOverline,
    box_select_state : ImGuiBoxSelectState,
    current_multi_select : ptr[mut ImGuiMultiSelectTempData]?,
    /**
     * Temporary multi-select data size (because we leave previous instances undestructed, we generally don't use
     * multi_select_temp_data.size)
     */
    multi_select_temp_data_stacked     : i32,
    multi_select_temp_data             : ImGuiMultiSelectTempData[..],
    multi_select_storage               : ImPool[ImGuiMultiSelectState],
    hover_item_delay_id                : ImGuiID,
    hover_item_delay_id_previous_frame : ImGuiID,
    /** Currently used by is_item_hovered */
    hover_item_delay_timer : f32,
    /** Currently used by is_item_hovered: grace time before g.TooltipHoverTimer gets cleared. */
    hover_item_delay_clear_timer : f32,
    /** Mouse has once been stationary on this item. Only reset after departing the item. */
    hover_item_unlocked_stationary_id : ImGuiID,
    /** Mouse has once been stationary on this window. Only reset after departing the window. */
    hover_window_unlocked_stationary_id : ImGuiID,
    mouse_cursor : ImGuiMouseCursor = .Arrow,
    /** Time the mouse has been stationary (with some loose heuristic) */
    mouse_stationary_timer : f32,
    mouse_last_valid_pos : ImVec2,
    input_text_state : ImGuiInputTextState,
    /** Temporary storage */
    input_text_line_index                 : ImGuiTextIndex,
    input_text_deactivated_state          : ImGuiInputTextDeactivatedState,
    input_text_password_font_backup_baked : ImFontBaked,
    input_text_password_font_backup_flags : ImFontFlags,
    /** ID of InputText to reactivate on next frame (for io.config_input_text_enter_keep_active behavior) */
    input_text_reactivate_id : ImGuiID,
    /** Temporary text input when using Ctrl+Click on a slider, etc. */
    temp_input_id : ImGuiID,
    /** 0 for all data types */
    data_type_zero_value : ImGuiDataTypeStorage,
    begin_menu_depth : i32,
    begin_combo_depth : i32,
    /** Set temporarily while inside of the parent-most ColorEdit4/ColorPicker4 (because they call each others). */
    color_edit_current_id : ImGuiID,
    /** ID we are saving/restoring HS for */
    color_edit_saved_id : ImGuiID,
    /** Backup of last Hue associated to LastColor, so we can restore Hue in lossy RGB<>HSV round trips */
    color_edit_saved_hue : f32,
    /** Backup of last Saturation associated to LastColor, so we can restore Saturation in lossy RGB<>HSV round trips */
    color_edit_saved_sat : f32,
    /** RGB value with alpha set to 0. */
    color_edit_saved_color : u32,
    /** Initial/reference color at the time of opening the color picker. */
    color_picker_ref : ImVec4,
    combo_preview_data : ImGuiComboPreviewData,
    /** Expected handle rect, switch to relative edit if moving */
    window_resize_handle_expected_rect : ImRect,
    window_resize_relative_mode : bool,
    /** 0: scroll to clicked location, -1/+1: prev/next page. */
    scrollbar_seek_mode : i16,
    /** When scrolling to mouse location: distance between mouse and center of grab box, normalized in parent space. */
    scrollbar_click_delta_to_grab_center : f32,
    slider_grab_click_offset : f32,
    /** Accumulated slider delta when using navigation controls. */
    slider_current_accum : f32,
    /** Has the accumulated slider delta changed since last time we tried to apply it? */
    slider_current_accum_dirty : bool,
    drag_current_accum_dirty : bool,
    /** Accumulator for dragging modification. Always high-precision, not rounded by end-user precision settings */
    drag_current_accum : f32,
    /** If speed == 0.0f, uses (max-min) * drag_speed_default_ratio */
    drag_speed_default_ratio : f32 = 1.0 / 100.0,
    /** Backup for style.alpha for begin_disabled */
    disabled_alpha_backup : f32,
    disabled_stack_size : i16,
    tooltip_override_count : i16,
    /** Window of last tooltip submitted during the frame */
    tooltip_previous_window : ptr[mut ImGuiWindow]?,
    /** If no custom clipboard handler is defined */
    clipboard_handler_data : u8[..],
    /** A list of menu IDs that were rendered at least once */
    menus_id_submitted_this_frame : ImGuiID[..],
    /** State for get_typing_select_request */
    typing_select_state : ImGuiTypingSelectState,
    /**
     * Data updated by current frame. Will be applied at end of the frame. For some backends, this is required to have
     * want_visible=true in order to receive text message.
     */
    platform_ime_data : ImGuiPlatformImeData,
    /** Previous frame data. When changed we call the platform_io.Platform_SetImeDataFn() handler. */
    platform_ime_data_prev : ImGuiPlatformImeData = ImGuiPlatformImeData.{input_pos = f32.[-1, -1]},
    /**
     * List of textures created/managed by user or third-party extension. Automatically appended into
     * platform_io.textures[].
     */
    user_textures : ptr[mut ImTextureData][..],
    dock_context : ImGuiDockContext,
    dock_node_window_menu_handler : (fn(
        ctx : ptr[mut ImGuiContext],
        node : ptr[mut ImGuiDockNode],
        tab_bar : ptr[mut ImGuiTabBar]
    ))?,
    /** Packed copy of platform_io.Platform_SessionDate, when valid. */
    session_date : ImGuiPackedDate,
    settings_loaded : bool,
    /** Save .ini Settings to memory when time reaches zero */
    settings_dirty_timer : f32,
    /** In memory .ini settings */
    settings_ini_data : ImGuiTextBuffer,
    /** List of .ini settings handlers */
    settings_handlers : ImGuiSettingsHandler[..],
    /** ImGuiWindow .ini settings entries */
    settings_windows : ImChunkStream[ImGuiWindowSettings],
    /** ImGuiTable .ini settings entries */
    settings_tables : ImChunkStream[ImGuiTableSettings],
    /** Hooks for extensions (e.g. test engine) */
    hooks : ImGuiContextHook[..],
    /** Next available hook_id */
    hook_id_next : ImGuiID,
    demo_marker_callback : ImGuiDemoMarkerCallback?,
    localization_table : Optional[string][ImGuiLocKey_COUNT],
    /** Currently capturing */
    log_enabled : bool,
    log_line_first_item : bool,
    /** Capture flags/type */
    log_flags : ImGuiLogFlags,
    log_window : ptr[mut ImGuiWindow]?,
    /** If != NULL log to stdout/ file */
    log_file : ImFileHandle?,
    /**
     * Accumulation buffer when log to clipboard. This is pointer so our GImGui static constructor doesn't call heap
     * allocators.
     */
    log_buffer : ImGuiTextBuffer,
    /** See comment in log_set_next_text_decoration: doesn't copy underlying data, use carefully! */
    log_next_prefix     : string,
    log_next_suffix     : string,
    log_line_pos_y      : f32 = FLT_MAX,
    log_depth_ref       : i32,
    log_depth_to_expand : i32 = 2,
    /** Default/stored value for LogDepthMaxExpand if not specified in the LogXXX function call. */
    log_depth_to_expand_default : i32 = 2,
    /** = NULL. May be exposed in public API eventually. */
    error_callback : ImGuiErrorCallback?,
    /** = NULL */
    error_callback_user_data : rawptr,
    error_tooltip_locked_pos : ImVec2,
    error_first : bool = true,
    /** [Internal] Number of errors submitted this frame. */
    error_count_current_frame : i32,
    /** [Internal] */
    stack_sizes_in_new_frame : ImGuiErrorRecoveryState,
    /** [Internal] */
    stack_sizes_in_begin_for_current_window : ptr[mut ImGuiErrorRecoveryState]?,
    /** Locked count (preserved when holding Ctrl) */
    debug_draw_id_conflicts_count : i32,
    debug_log_flags               : ImGuiDebugLogFlags = ImGuiDebugLogFlags_EventError | ImGuiDebugLogFlags_OutputToTTY,
    debug_log_buf                 : ImGuiTextBuffer,
    debug_log_index               : ImGuiTextIndex,
    debug_log_skipped_errors      : i32,
    debug_log_auto_disable_flags  : ImGuiDebugLogFlags,
    debug_log_auto_disable_frames : u8,
    /**
     * For debug_locate_item_on_hover. This is used together with debug_locate_id which is in a hot/cached spot above.
     */
    debug_locate_frames : u8,
    /** Debug break in item_add call for g.debug_locate_id. */
    debug_break_in_locate_id : bool,
    /** = ImGuiKey.Pause */
    debug_break_key_chord : ImGuiKeyChord = cast[ImGuiKeyChord](ImGuiKey.Pause),
    /** Cycle between 0..9 then wrap around. */
    debug_begin_return_value_cull_depth : i8 = -1,
    /** Item picker is active (started with debug_start_item_picker) */
    debug_item_picker_active : bool,
    debug_item_picker_mouse_button : u8,
    /** Will call IM_DEBUG_BREAK() when encountering this ID */
    debug_item_picker_break_id     : ImGuiID,
    debug_flash_style_color_time   : f32,
    debug_flash_style_color_backup : ImVec4,
    debug_metrics_config           : ImGuiMetricsConfig,
    debug_item_path_query          : ImGuiDebugItemPathQuery,
    debug_id_stack_tool            : ImGuiIDStackTool,
    debug_alloc_info               : ImGuiDebugAllocInfo,
    /** Hovered dock node. */
    debug_hovered_dock_node : ptr[mut ImGuiDockNode]?,
    /** Calculate estimate of framerate for user over the last 60 frames.. */
    framerate_sec_per_frame       : f32[60],
    framerate_sec_per_frame_idx   : i32,
    framerate_sec_per_frame_count : i32,
    framerate_sec_per_frame_accum : f32,
    /**
     * Explicit capture override via set_next_frame_want_capture_mouse/set_next_frame_want_capture_keyboard. Default to
     * -1.
     */
    want_capture_mouse_next_frame : i32 = -1,
    /** " */
    want_capture_keyboard_next_frame : i32 = -1,
    /**
     * Copied in end_frame from g.platform_ime_data.want_text_input. Needs to be set for some backends (SDL3) to emit
     * character inputs.
     */
    want_text_input_next_frame : i32 = -1,
    /** Temporary text buffer */
    temp_buffer : u8[..],
    temp_keychord_name : u8[64],
    /** ShowMetricsWindow's function statics. The port's own (README, Upstream's Statics). */
    metrics_window_statics : ImGuiMetricsWindowStatics,
}

// [SECTION] ImGuiWindowTempData, ImGuiWindow

IMGUI_WINDOW_HARD_MIN_SIZE : f32 : 4.0

/*
 * Transient per-window data, reset at the beginning of the frame. This used to be called ImGuiDrawContext, hence the DC
 * variable name in ImGuiWindow. (That's theory, in practice the delimitation between ImGuiWindow and
 * ImGuiWindowTempData is quite tenuous and could be reconsidered..) (This doesn't need a constructor because we
 * zero-clear it as part of ImGuiWindow and all frame-temporary data are setup on Begin)
 */
ImGuiWindowTempData :: struct {
    /** Current emitting position, in absolute coordinates. */
    cursor_pos : ImVec2,
    cursor_pos_prev_line : ImVec2,
    /** Initial position after begin, generally ~ window position + window_padding. */
    cursor_start_pos : ImVec2,
    /**
     * Used to implicitly calculate content_size at the beginning of next frame, for scrolling range and auto-resize.
     * Always growing during the frame.
     */
    cursor_max_pos : ImVec2,
    /**
     * Used to implicitly calculate content_size_ideal at the beginning of next frame, for auto-resize only. Always
     * growing during the frame.
     */
    ideal_max_pos : ImVec2,
    curr_line_size : ImVec2,
    prev_line_size : ImVec2,
    /**
     * Baseline offset (0.0f by default on a new line, generally == style.frame_padding.y when a framed item has been
     * added).
     */
    curr_line_text_base_offset : f32,
    prev_line_text_base_offset : f32,
    is_same_line               : bool,
    is_set_pos                 : bool,
    /** Indentation / start position from left of window (increased by TreePush/TreePop, etc.) */
    indent : ImVec1,
    /**
     * Offset to the current column (if ColumnsCurrent > 0). FIXME: This and the above should be a stack to allow use
     * cases like Tree.column->Tree. Need revamp columns API.
     */
    columns_offset : ImVec1,
    group_offset : ImVec1,
    /**
     * Record the loss of precision of cursor_start_pos due to really large scrolling amount. This is used by clipper to
     * compensate and fix the most common use case of large scroll area.
     */
    cursor_start_pos_lossyness : ImVec2,
    /** Current layer, 0..31 (we currently only use 0..1) */
    nav_layer_current : ImGuiNavLayer,
    /** Which layers have been written to (result from previous frame) */
    nav_layers_active_mask : i16,
    /** Which layers have been written to (accumulator for current frame) */
    nav_layers_active_mask_next : i16,
    /**
     * Set when current work location may be scrolled horizontally when moving left / right. This is generally always
     * true UNLESS within a column.
     */
    nav_is_scroll_pushable_x : bool,
    nav_hide_highlight_one_frame : bool,
    /** Set per window when scrolling can be used (== scroll_max.y > 0.0f) */
    nav_window_has_scroll_y : bool,
    /** FIXME: Remove this */
    menu_bar_appending : bool,
    /**
     * menu_bar_offset.x is sort of equivalent of a per-layer cursor_pos.x, saved/restored as we switch to the menu bar.
     * The only situation when menu_bar_offset.y is > 0 if when (SafeAreaPadding.y > frame_padding.y), often used on
     * TVs.
     */
    menu_bar_offset : ImVec2,
    /** Simplified columns storage for menu items measurement */
    menu_columns : ImGuiMenuColumns,
    /** Current tree depth. */
    tree_depth : i32,
    /**
     * Store whether given depth has ImGuiTreeNodeStackData data. Could be turned into a ImU64 if necessary. Sync any
     * changes with TREE_NODE_MAX_DEPTH/TREE_NODE_GET_DEPTH_MASK!
     */
    tree_has_stack_data_depth_mask : u32,
    /**
     * Store whether we should keep recording Y2. Cleared when passing clip max. Equivalent
     * tree_has_stack_data_depth_mask value should always be set.
     */
    tree_records_clipped_nodes_y2_mask : u32,
    child_windows : ptr[mut ImGuiWindow][..],
    /** Current persistent per-window storage (store e.g. tree node open/close state) */
    state_storage : ptr[mut ImGuiStorage]?,
    /** Current columns set */
    current_columns : ptr[mut ImGuiOldColumns]?,
    /** Current table index (into g.tables) */
    current_table_idx : i32,
    layout_type : ImGuiLayoutType,
    /** Layout type of parent window at the time of begin */
    parent_layout_type         : ImGuiLayoutType,
    modal_dim_bg_color         : u32,
    window_item_status_flags   : ImGuiItemStatusFlags,
    child_item_status_flags    : ImGuiItemStatusFlags,
    dock_tab_item_status_flags : ImGuiItemStatusFlags,
    dock_tab_item_rect         : ImRect,
    /** Current item width (>0.0: width in pixels, <0.0: align xx pixels to the right of window). */
    item_width : f32,
    item_width_default : f32,
    /** Current text wrap pos. */
    text_wrap_pos : f32,
    /** Store item widths to restore (attention: .back() is not == item_width) */
    item_width_stack : f32[..],
    /** Store text wrap pos to restore (attention: .back() is not == text_wrap_pos) */
    text_wrap_pos_stack : f32[..],
}

// Storage for one window
ImGuiWindow :: struct {
    /** Parent UI context (needs to be set explicitly by parent), copied from g.io.ctx. */
    ctx : ptr[mut ImGuiContext],
    /** Window name, owned by the window. */
    name : mut u8[],
    /** == ImHashStr(Name) */
    id : ImGuiID,
    /** See enum ImGuiWindowFlags_ */
    flags : ImGuiWindowFlags,
    /** See enum ImGuiWindowFlags_ */
    flags_previous_frame : ImGuiWindowFlags,
    /** Set when window is a child window. See enum ImGuiChildFlags_ */
    child_flags : ImGuiChildFlags,
    /** Advanced users only. Set with set_next_window_class */
    window_class : ImGuiWindowClass,
    /** Always set in begin. Inactive windows may have a NULL value here if their viewport was discarded. */
    viewport : ptr[mut ImGuiViewportP]?,
    /** We back up the viewport id (since the viewport may disappear or never be created if the window is inactive) */
    viewport_id : ImGuiID,
    /**
     * We back up the viewport position (since the viewport may disappear or never be created if the window is inactive)
     */
    viewport_pos : ImVec2 = f32.[FLT_MAX, FLT_MAX],
    /**
     * Reset to -1 every frame (index is guaranteed to be valid between NewFrame..EndFrame), only used in the Appearing
     * frame of a tooltip/popup to enforce clamping to a given monitor
     */
    viewport_allow_platform_monitor_extend : i32 = -1,
    /** Position (always rounded-up to nearest pixel) */
    pos : ImVec2,
    /** Current size (==size_full or collapsed title bar size) */
    size : ImVec2,
    /** Size when non collapsed */
    size_full : ImVec2,
    /**
     * Size of contents/scrollable client area (calculated from the extents reach of the cursor) from previous frame.
     * Does not include window decoration or window padding.
     */
    content_size : ImVec2,
    content_size_ideal : ImVec2,
    /** Size of contents/scrollable client area explicitly request by the user via set_next_window_content_size. */
    content_size_explicit : ImVec2,
    /** Window padding at the time of begin. */
    window_padding : ImVec2,
    /**
     * Window rounding at the time of begin. May be clamped lower to avoid rendering artifacts with title bar, menu
     * bar etc.
     */
    window_rounding : f32,
    /** Window border size at the time of begin. */
    window_border_size : f32,
    /**
     * Note that those used to be function before 2024/05/28. If you have old code calling TitleBarHeight() you can
     * change it to title_bar_height.
     */
    title_bar_height : f32,
    /**
     * Note that those used to be function before 2024/05/28. If you have old code calling TitleBarHeight() you can
     * change it to title_bar_height.
     */
    menu_bar_height : f32,
    /**
     * Left/Up offsets. Sum of non-scrolling outer decorations (X1 generally == 0.0f. Y1 generally = title_bar_height +
     * menu_bar_height). Locked during begin.
     */
    deco_outer_size_x1 : f32,
    /**
     * Left/Up offsets. Sum of non-scrolling outer decorations (X1 generally == 0.0f. Y1 generally = title_bar_height +
     * menu_bar_height). Locked during begin.
     */
    deco_outer_size_y1 : f32,
    /** Right/Down offsets (X2 generally == scrollbar_size.x, Y2 == scrollbar_sizes.y). */
    deco_outer_size_x2 : f32,
    /** Right/Down offsets (X2 generally == scrollbar_size.x, Y2 == scrollbar_sizes.y). */
    deco_outer_size_y2 : f32,
    /**
     * Applied AFTER/OVER inner_rect. Specialized for Tables as they use specialized form of clipping and frozen
     * rows/columns are inside inner_rect (and not part of regular decoration sizes).
     */
    deco_inner_size_x1 : f32,
    /**
     * Applied AFTER/OVER inner_rect. Specialized for Tables as they use specialized form of clipping and frozen
     * rows/columns are inside inner_rect (and not part of regular decoration sizes).
     */
    deco_inner_size_y1 : f32,
    /** Size of buffer storing Name. May be larger than strlen(Name)! */
    name_buf_len : i32,
    /** == window->GetID("#MOVE") */
    move_id : ImGuiID,
    /** == window->GetID("#TAB") */
    tab_id : ImGuiID,
    /** ID of corresponding item in parent window (for navigation to return from child window to parent window) */
    child_id : ImGuiID,
    /** ID in the popup stack when this window is used as a popup/menu (because we use generic Name/ID for recycling) */
    popup_id : ImGuiID,
    scroll : ImVec2,
    scroll_max : ImVec2,
    /**
     * target scroll position. stored as cursor position with scrolling canceled out, so the highest point is always
     * 0.0f. (FLT_MAX for no change)
     */
    scroll_target : ImVec2 = f32.[FLT_MAX, FLT_MAX],
    /** 0.0f = scroll so that target position is at top, 0.5f = scroll so that target position is centered */
    scroll_target_center_ratio : ImVec2 = f32.[0.5, 0.5],
    /** 0.0f = no snapping, >0.0f snapping threshold */
    scroll_target_edge_snap_dist : ImVec2,
    /**
     * Size taken by each scrollbars on their smaller axis. Pay attention! scrollbar_sizes.x == width of the vertical
     * scrollbar, scrollbar_sizes.y = height of the horizontal scrollbar.
     */
    scrollbar_sizes : ImVec2,
    /** Are scrollbars visible? */
    scrollbar_x : bool,
    /** Are scrollbars visible? */
    scrollbar_y : bool,
    /** Was scrollbar_x previously auto-stabilized? */
    scrollbar_x_stabilize_enabled : bool,
    /** Used to stabilize scrollbar visibility in case of feedback loops */
    scrollbar_x_stabilize_toggled_history : u8,
    viewport_owned : bool,
    /** Set to true on begin, unless Collapsed */
    active : bool,
    was_active : bool,
    /** Set to true when any widget access the current window */
    write_accessed : bool,
    /** Set when collapsing window to become only title-bar */
    collapsed : bool,
    want_collapse_toggle : bool,
    /** Set when items can safely be all clipped (e.g. window not visible or collapsed) */
    skip_items : bool,
    /** [EXPERIMENTAL] Reuse previous frame drawn contents, begin returns false. */
    skip_refresh : bool,
    /** Set during the frame where the window is appearing (or re-appearing) */
    appearing : bool,
    /** Do not display (== hidden_frames*** > 0) */
    hidden : bool,
    /** Set on the "Debug##Default" window. */
    is_fallback_window : bool,
    /** Set when passed _ChildWindow, left to false by begin_docked */
    is_explicit_child : bool,
    /** Set when the window has a close button (p_open != NULL) */
    has_close_button : bool,
    resizing_this_frame : bool,
    /** Current border/grip being hovered for resize (-1: none, 0-3: borders, 4-7: corner grips) */
    resize_handle_hovered : i8,
    /** Current border/grip being held for resize (-1: none, 0-3: borders, 4-7: corner grips) */
    resize_handle_held : i8,
    /** Number of begin during the current frame (generally 0 or 1, 1+ if appending via multiple Begin/End pairs) */
    begin_count : i16,
    /** Number of begin during the previous frame */
    begin_count_previous_frame : i16,
    /** begin order within immediate parent window, if we are a child window. Otherwise 0. */
    begin_order_within_parent : i16,
    /** begin order within entire imgui context. This is mostly used for debugging submission order related issues. */
    begin_order_within_context : i16,
    /** Order within windows_focus_order[], altered when windows are focused. */
    focus_order             : i16,
    auto_pos_last_direction : ImGuiDir = .None,
    auto_fit_frames_x       : i8       = -1,
    auto_fit_frames_y       : i8       = -1,
    auto_fit_only_grows     : bool,
    /** Hide the window for N frames */
    hidden_frames_can_skip_items : i8,
    /** Hide the window for N frames while allowing items to be submitted so we can measure their size */
    hidden_frames_cannot_skip_items : i8,
    /** Hide the window until frame N at render time only */
    hidden_frames_for_render_only : i8,
    /** Disable window interactions for N frames */
    disable_inputs_frames : i8,
    /**
     * Configure behavior of click+dragging on window bg/void or over items. Default sets by
     * io.config_windows_move_from_title_bar_only. If you use this please report in #3379.
     */
    bg_click_flags : ImGuiWindowBgClickFlags,
    /** store acceptable condition flags for set_next_window_pos use. */
    set_window_pos_allow_flags : ImGuiCond,
    /** store acceptable condition flags for set_next_window_size use. */
    set_window_size_allow_flags : ImGuiCond,
    /** store acceptable condition flags for set_next_window_collapsed use. */
    set_window_collapsed_allow_flags : ImGuiCond,
    /** store acceptable condition flags for SetNextWindowDock() use. */
    set_window_dock_allow_flags : ImGuiCond,
    /**
     * store window position when using a non-zero Pivot (position set needs to be processed when we know the window
     * size)
     */
    set_window_pos_val : ImVec2 = f32.[FLT_MAX, FLT_MAX],
    /**
     * store window pivot for positioning. ImVec2(0, 0) when positioning from top-left corner; ImVec2(0.5f, 0.5f) for
     * centering; ImVec2(1, 1) for bottom right.
     */
    set_window_pos_pivot : ImVec2 = f32.[FLT_MAX, FLT_MAX],
    /**
     * ID stack. ID are hashes seeded with the value at the top of the stack. (In theory this should be in the temp_data
     * structure)
     */
    id_stack : ImGuiID[..],
    /**
     * Temporary per-window data, reset at the beginning of the frame. This used to be called ImGuiDrawContext, hence
     * the "DC" variable name.
     */
    dc : ImGuiWindowTempData,
    /** == window.rect() just after setup in begin. == window.rect() for root window. */
    outer_rect_clipped : ImRect,
    /** Inner rectangle (omit title bar, menu bar, scroll bar) */
    inner_rect : ImRect,
    /** == inner_rect shrunk by window_padding*0.5f on each side, clipped within viewport or parent clip rect. */
    inner_clip_rect : ImRect,
    /**
     * Initially covers the whole scrolling region. Reduced by containers e.g columns/tables when active. Shrunk by
     * window_padding*1.0f on each side. This is meant to replace content_region_rect over time (from 1.71+ onward).
     */
    work_rect : ImRect,
    /**
     * Backup of work_rect before entering a container such as columns/tables. Used by e.g. SpanAllColumns functions to
     * easily access. Stacked containers are responsible for maintaining this. // FIXME-WORKRECT: Could be a stack?
     */
    parent_work_rect : ImRect,
    /**
     * Current clipping/scissoring rectangle, evolve as we are using push_clip_rect, etc. ==
     * draw_list->clip_rect_stack.back().
     */
    clip_rect : ImRect,
    /**
     * FIXME: This is currently confusing/misleading. It is essentially work_rect but not handling of scrolling. We
     * currently rely on it as right/bottom aligned sizing operation need some size to rely on.
     */
    content_region_rect : ImRect,
    /** Define an optional rectangular hole where mouse will pass-through the window. */
    hit_test_hole_size : ImVec2ih,
    hit_test_hole_offset : ImVec2ih,
    /** Last frame number the window was Active. */
    last_frame_active : i32 = -1,
    /** Last frame number the window was made Focused. */
    last_frame_just_focused : i32 = -1,
    /** Last timestamp the window was Active (using float as we don't need high precision there) */
    last_time_active : f32 = -1.0,
    state_storage : ImGuiStorage,
    columns_storage : ImGuiOldColumns[..],
    /** User scale multiplier per-window, via SetWindowFontScale() */
    font_window_scale : f32 = 1.0,
    font_window_scale_parents : f32 = 1.0,
    /**
     * This is a copy of window->CalcFontSize() at the time of begin, trying to phase out CalcFontSize() especially as
     * it may be called on non-current window.
     */
    font_ref_size : f32,
    /** Offset into settings_windows[] (offsets are always valid as we only grow the array from the back) */
    settings_offset : i32 = -1,
    /**
     * == &draw_list_inst (for backward compatibility reason with code using imgui_internal.h we keep this a pointer)
     */
    draw_list : ptr[mut ImDrawList],
    draw_list_inst : ImDrawList,
    /** If we are a child _or_ popup _or_ docked window, this is pointing to our parent. Otherwise NULL. */
    parent_window : ptr[mut ImGuiWindow]?,
    parent_window_in_begin_stack : ptr[mut ImGuiWindow]?,
    /** Point to ourself or first ancestor that is not a child window. Doesn't cross through popups/dock nodes. */
    root_window : ptr[mut ImGuiWindow]?,
    /** Point to ourself or first ancestor that is not a child window. Cross through popups parent<>child. */
    root_window_popup_tree : ptr[mut ImGuiWindow]?,
    /** Point to ourself or first ancestor that is not a child window. Cross through dock nodes. */
    root_window_dock_tree : ptr[mut ImGuiWindow]?,
    /** Point to ourself or first ancestor which will display TitleBgActive color when this window is active. */
    root_window_for_title_bar_highlight : ptr[mut ImGuiWindow]?,
    /** Point to ourself or first ancestor which doesn't have the NavFlattened flag. */
    root_window_for_nav : ptr[mut ImGuiWindow]?,
    /**
     * Set to manual link a window to its logical parent so that shortcut chain are honored (e.g. Tool linked to
     * Document)
     */
    parent_window_for_focus_route : ptr[mut ImGuiWindow]?,
    /**
     * When going to the menu bar, we remember the child window we came from. (This could probably be made implicit if
     * we kept g.windows sorted by last focused including child window.)
     */
    nav_last_child_nav_window : ptr[mut ImGuiWindow]?,
    /** Last known nav_id for this window, per layer (0/1) */
    nav_last_ids : ImGuiID[ImGuiNavLayer_COUNT],
    /** Reference rectangle, in window relative space */
    nav_rect_rel : ImRect[ImGuiNavLayer_COUNT],
    /** Preferred X/Y position updated when moving on a given axis, reset to FLT_MAX. */
    nav_preferred_scoring_pos_rel : ImVec2[ImGuiNavLayer_COUNT] = ImVec2.[
        f32.[FLT_MAX, FLT_MAX],
        f32.[FLT_MAX, FLT_MAX]
    ],
    /** Focus Scope ID at the time of begin */
    nav_root_focus_scope_id : ImGuiID,
    /** Backup of last idx/vtx count, so when waking up the window we can preallocate and avoid iterative alloc/copy */
    memory_draw_list_idx_capacity : i32,
    memory_draw_list_vtx_capacity : i32,
    /** Set when window extraneous data have been garbage collected */
    memory_compacted : bool,
    /**
     * When docking artifacts are actually visible. When this is set, dock_node is guaranteed to be != NULL. ~~
     * (dock_node != NULL) && (dock_node.windows.size > 1).
     */
    dock_is_active : bool,
    dock_node_is_visible : bool,
    /** Is our window visible this frame? ~~ is the corresponding tab selected? */
    dock_tab_is_visible : bool,
    dock_tab_want_close : bool,
    /**
     * Order of the last time the window was visible within its dock_node. This is used to reorder windows that are
     * reappearing on the same frame. The same value may be shared by windows that were active and windows that were
     * not.
     */
    dock_order : i16 = -1,
    dock_style : ImGuiWindowDockStyle,
    /**
     * Which node are we docked into. Important: Prefer testing dock_is_active in many cases as this will still be set
     * when the dock node is hidden.
     */
    dock_node : ptr[mut ImGuiDockNode]?,
    /** Which node are we owning (for parent windows) */
    dock_node_as_host : ptr[mut ImGuiDockNode]?,
    /**
     * Backup of last valid dock_node.id, so single windows remember their dock node id even when they are not bound any
     * more
     */
    dock_id : ImGuiID,
}

// We don't use g.FontSize because the window may be != g.CurrentWindow.
/** ImGuiWindow::Rect: a window's outer rectangle: its title bar alone when collapsed. */
window_rect :: fn(window : ptr[ImGuiWindow]) -> ImRect {
    return ImRect.{window.pos, window.pos + window.size}
}

/** ImGuiWindow::TitleBarRect: the title bar, across the window's top, title_bar_height tall. */
window_title_bar_rect :: fn(window : ptr[ImGuiWindow]) -> ImRect {
    return ImRect.{window.pos, f32.[window.pos.x + window.size_full.x, window.pos.y + window.title_bar_height]}
}

/** ImGuiWindow::MenuBarRect: the menu bar, under the title bar, menu_bar_height tall. */
window_menu_bar_rect :: fn(window : ptr[ImGuiWindow]) -> ImRect {
    y1 :: window.pos.y + window.title_bar_height
    return ImRect.{f32.[window.pos.x, y1], f32.[window.pos.x + window.size_full.x, y1 + window.menu_bar_height]}
}

// [SECTION] Tab bar, Tab item support

// Extend ImGuiTabBarFlags_
/** Part of a dock node [we don't use this in the master branch but it facilitate branch syncing to keep this around] */
ImGuiTabBarFlags_DockNode : ImGuiTabBarFlags : 1 << 20
ImGuiTabBarFlags_IsFocused : ImGuiTabBarFlags : 1 << 21
/**
 * FIXME: Settings are handled by the docking system, this only request the tab bar to mark settings dirty when
 * reordering tabs
 */
ImGuiTabBarFlags_SaveSettings : ImGuiTabBarFlags : 1 << 22

// Extend ImGuiTabItemFlags_
ImGuiTabItemFlags_SectionMask_ : ImGuiTabItemFlags : ImGuiTabItemFlags_Leading | ImGuiTabItemFlags_Trailing
/**
 * Track whether p_open was set or not (we'll need this info on the next frame to recompute content_width during layout)
 */
ImGuiTabItemFlags_NoCloseButton : ImGuiTabItemFlags : 1 << 20
/** Used by TabItemButton, change the tab item behavior to mimic a button */
ImGuiTabItemFlags_Button : ImGuiTabItemFlags : 1 << 21
/** To reserve space e.g. with ImGuiTabItemFlags_Leading */
ImGuiTabItemFlags_Invisible : ImGuiTabItemFlags : 1 << 22
/** [Docking] Trailing tabs with the _Unsorted flag will be sorted based on the dock_order of their Window. */
ImGuiTabItemFlags_Unsorted : ImGuiTabItemFlags : 1 << 23

// Storage for one active tab item (sizeof() 48 bytes)
ImGuiTabItem :: struct {
    id : ImGuiID,
    flags : ImGuiTabItemFlags,
    /** When TabItem is part of a dock_node's tab_bar, we hold on to a window. */
    window : ptr[mut ImGuiWindow]?,
    /** TabItem visibility (not contents visibility) */
    last_frame_visible : i32 = -1,
    /** This allows us to infer an ordered list of the last activated tabs with little maintenance */
    last_frame_selected : i32 = -1,
    /** Position relative to beginning of tab bar */
    offset : f32,
    /** Width currently displayed */
    width : f32,
    /**
     * Width of label + padding, stored during begin_tab_item call (misnamed as "Content" would normally imply width of
     * label only)
     */
    content_width : f32,
    /** Width optionally requested by caller, -1.0f is unused */
    requested_width : f32 = -1.0,
    /** When Window==NULL, offset to name within parent ImGuiTabBar::TabsNames */
    name_offset : i32 = -1,
    /** begin_tab_item order, used to re-order tabs after toggling ImGuiTabBarFlags_Reorderable */
    begin_order : i16 = -1,
    /**
     * Index only used during tab_bar_layout. Tabs gets reordered so 'tabs[n].index_during_layout == n' but may mismatch
     * during additions.
     */
    index_during_layout : i16 = -1,
    /** Marked as closed by set_tab_item_closed */
    want_close : bool,
    contents_is_visible : bool,
}

// Storage for a tab bar (sizeof() 160 bytes)
ImGuiTabBar :: struct {
    window : ptr[mut ImGuiWindow]?,
    tabs : ImGuiTabItem[..],
    flags : ImGuiTabBarFlags,
    /** Zero for tab-bars used by docking */
    id : ImGuiID,
    /** Selected tab/window */
    selected_tab_id : ImGuiID,
    /** Next selected tab/window. Will also trigger a scrolling animation */
    next_selected_tab_id : ImGuiID,
    next_scroll_to_tab_id : ImGuiID,
    /** Can occasionally be != selected_tab_id (e.g. when previewing contents for Ctrl+Tab preview) */
    visible_tab_contents_id : ImGuiID,
    curr_frame_visible      : i32 = -1,
    prev_frame_visible      : i32 = -1,
    bar_rect                : ImRect,
    /** Backup of previous width. When width change we enforce keep horizontal scroll on focused tab. */
    bar_rect_prev_width : f32,
    curr_tabs_contents_height : f32,
    /** Record the height of contents submitted below the tab bar */
    prev_tabs_contents_height : f32,
    /** Actual width of all tabs (locked during layout) */
    width_all_tabs : f32,
    /** Ideal width if all tabs were visible and not clipped */
    width_all_tabs_ideal                : f32,
    scrolling_anim                      : f32,
    scrolling_target                    : f32,
    scrolling_target_dist_to_visibility : f32,
    scrolling_speed                     : f32,
    scrolling_rect_min_x                : f32,
    scrolling_rect_max_x                : f32,
    separator_min_x                     : f32,
    separator_max_x                     : f32,
    reorder_request_tab_id              : ImGuiID,
    reorder_request_offset              : i16,
    begin_count                         : i8,
    want_layout                         : bool,
    visible_tab_was_submitted           : bool,
    last_tab_item_contents_appearing    : bool,
    /** Set to true when a new tab item or button has been added to the tab bar during last frame */
    tabs_added_new : bool,
    scroll_button_enabled : bool,
    /** Number of tabs submitted this frame. */
    tabs_active_count : i16,
    /** Index of last begin_tab_item tab for use by end_tab_item */
    last_tab_item_idx : i16 = -1,
    item_spacing_y : f32,
    /** style.frame_padding locked at the time of begin_tab_bar */
    frame_padding : ImVec2,
    backup_cursor_pos : ImVec2,
    /** For non-docking tab bar we re-append names in a contiguous buffer. */
    tabs_names : ImGuiTextBuffer,
}

// [SECTION] Table support + internal API

/** Special sentinel code which cannot be used as a regular color. */
IM_COL32_DISABLE :: im_col32(0, 0, 0, 1)

/**
 * Arbitrary "safety" maximum, may be lifted in the future if needed. Must fit in ImGuiTableColumnIdx/
 * ImGuiTableDrawChannelIdx.
 */
IMGUI_TABLE_MAX_COLUMNS :: 512

/*
 * [Internal] sizeof() ~ 120
 * We use the terminology "Enabled" to refer to a column that is not Hidden by user/api.
 * We use the terminology "Clipped" to refer to a column that is out of sight because of scrolling/clipping.
 * This is in contrast with some user-facing APIs such as IsItemVisible() / IsRectVisible() which use "Visible" to mean
 * "not clipped".
 */
ImGuiTableColumn :: struct {
    /** Flags after some patching (not directly same as provided by user). See ImGuiTableColumnFlags_ */
    flags : ImGuiTableColumnFlags,
    /**
     * Final/actual width visible == (max_x - min_x), locked in table_update_layout. May be > width_request to honor
     * minimum width, may be < width_request to honor shrinking columns down in tight space.
     */
    width_given : f32,
    /** Absolute positions */
    min_x : f32,
    max_x : f32,
    /**
     * Master width absolute value when !(Flags & _WidthStretch). When Stretch this is derived every frame from
     * stretch_weight in table_update_layout
     */
    width_request : f32 = -1.0,
    /** Automatic width */
    width_auto : f32,
    /** Maximum width (FIXME: overwritten by each instance) */
    width_max : f32,
    /** Master width weight when (Flags & _WidthStretch). Often around ~1.0f initially. */
    stretch_weight : f32 = -1.0,
    /** Value passed to table_setup_column. For Width it is a content width (_without padding_). */
    init_stretch_weight_or_width : f32,
    /** Clipping rectangle for the column */
    clip_rect : ImRect,
    /** Hash of column name (ignoring top of ID stack), used for .ini persistence when available. */
    id : ImGuiID,
    /** (Optional) User data value passed to table_setup_column */
    user_data : ImGuiID,
    /** Contents region min ~(min_x + cell_padding_x + cell_spacing_x1) == cursor start position when entering column */
    work_min_x : f32,
    /** Contents region max ~(max_x - cell_padding_x - cell_spacing_x2) */
    work_max_x : f32,
    /** Current item width for the column, preserved across rows */
    item_width : f32,
    /** Contents maximum position for frozen rows (apart from headers), from which we can infer content width. */
    content_max_x_frozen : f32,
    content_max_x_unfrozen : f32,
    /**
     * Contents maximum position for headers rows (regardless of freezing). table_header automatically softclip itself
     * + report ideal desired size, to avoid creating extraneous draw calls
     */
    content_max_x_headers_used : f32,
    content_max_x_headers_ideal : f32,
    /** Offset into parent columns_names[] */
    name_offset : i16 = -1,
    /** Index within Table's IndexToDisplayOrder[] (column may be reordered by users) */
    display_order : ImGuiTableColumnIdx = -1,
    /** Index within enabled/visible set (<= IndexToDisplayOrder) */
    index_within_enabled_set : ImGuiTableColumnIdx = -1,
    /** Index of prev enabled/visible column within Columns[], -1 if first enabled/visible column */
    prev_enabled_column : ImGuiTableColumnIdx = -1,
    /** Index of next enabled/visible column within Columns[], -1 if last enabled/visible column */
    next_enabled_column : ImGuiTableColumnIdx = -1,
    /**
     * Index of this column within sort specs, -1 if not sorting on this column, 0 for single-sort, may be >0 on
     * multi-sort
     */
    sort_order : ImGuiTableColumnIdx = -1,
    /** Index within draw_splitter.channels[]; upstream's constructor sets it to (ImU8)-1, so 255 */
    draw_channel_current : ImGuiTableDrawChannelIdx = 255,
    /** Draw channels for frozen rows (often headers) */
    draw_channel_frozen : ImGuiTableDrawChannelIdx = 255,
    /** Draw channels for unfrozen rows */
    draw_channel_unfrozen : ImGuiTableDrawChannelIdx = 255,
    /** is_user_enabled && (Flags & ImGuiTableColumnFlags_Disabled) == 0 */
    is_enabled : bool,
    /** Is the column not marked Hidden by the user? (unrelated to being off view, e.g. clipped by scrolling). */
    is_user_enabled : bool,
    is_user_enabled_next_frame : bool,
    /** Is actually in view (e.g. overlapping the host window clipping rectangle, not scrolled). */
    is_visible_x : bool,
    is_visible_y : bool,
    /**
     * Return value for table_set_column_index / table_next_column: whether we request user to output contents or not.
     */
    is_request_output : bool,
    /** Do we want item submissions to this column to be completely ignored (no layout will happen). */
    is_skip_items          : bool,
    is_preserve_width_auto : bool,
    is_just_created        : bool = true,
    is_loaded_settings     : bool,
    is_need_reconcile_src  : bool,
    is_need_reconcile_dst  : bool,
    /** ImGuiNavLayer in 1 byte */
    nav_layer_current : i8,
    /** Queue of 4 values for the next 4 frames to request auto-fit */
    auto_fit_queue : u8,
    /** Queue of 4 values for the next 4 frames to disable Clipped/SkipItem */
    cannot_skip_items_queue : u8,
    /** ImGuiSortDirection.Ascending or ImGuiSortDirection.Descending */
    sort_direction : u8 = ImGuiSortDirection.None,
    /** Number of available sort directions (0 to 3) */
    sort_directions_avail_count : u8,
    /** Mask of available sort directions (1-bit each) */
    sort_directions_avail_mask : u8,
    /** Ordered list of available sort directions (2-bits each, total 8-bits) */
    sort_directions_avail_list : u8,
}

/*
 * Passed to TableSetupColumn()
 * sizeof() ~ 24+120 bytes
 */
ImGuiTableReconcileColumnData :: struct {
    id                   : ImGuiID,
    name_offset          : i16,
    flags                : ImGuiTableColumnFlags,
    init_width_or_weight : f32,
    user_data            : ImGuiID,
    /** Index in the current table. */
    column_new_idx : ImGuiTableColumnIdx,
    /** Index in the previous frame table. */
    column_old_idx : ImGuiTableColumnIdx,
    /**
     * Full backup of the column. Could be avoided by storing 1 of them and applying reconcile in the right order. Not
     * worth bothering.
     */
    column_old_data : ImGuiTableColumn,
}

/*
 * Transient cell data stored per row.
 * sizeof() ~ 6 bytes
 */
ImGuiTableCellData :: struct {
    /** Actual color */
    bg_color : u32,
    /** Column number */
    column : ImGuiTableColumnIdx,
}

/*
 * Parameters for TableAngledHeadersRowEx()
 * This may end up being refactored for more general purpose.
 * sizeof() ~ 12 bytes
 */
ImGuiTableHeaderData :: struct {
    /** Column index */
    index      : ImGuiTableColumnIdx,
    text_color : u32,
    bg_color0  : u32,
    bg_color1  : u32,
}

/*
 * Per-instance data that needs preserving across frames (seemingly most others do not need to be preserved aside from
 * debug needs. Does that means they could be moved to ImGuiTableTempData?) sizeof() ~ 24 bytes
 */
ImGuiTableInstanceData :: struct {
    table_instance_id : ImGuiID,
    /** Outer height from last frame */
    last_outer_height : f32,
    /**
     * Height of first consecutive header rows from last frame (FIXME: this is used assuming consecutive headers are in
     * same frozen set)
     */
    last_top_headers_row_height : f32,
    /** Height of frozen section from last frame */
    last_frozen_height : f32,
    /** Index of row which was hovered last frame. */
    hovered_row_last : i32 = -1,
    /** Index of row hovered this frame, set after encountering it. */
    hovered_row_next : i32 = -1,
}

// sizeof() ~ 592 bytes + heap allocs described in TableBeginInitMemory()
ImGuiTable :: struct {
    id : ImGuiID,
    flags : ImGuiTableFlags,
    /**
     * Single allocation to hold Columns[], display_order_to_index[], and row_cell_data[]; empty before
     * table_begin_init_memory. Upstream: void*; a view here, so it's freed with its size (table_free_raw_data).
     */
    raw_data : mut u8[],
    /** Transient data while table is active. Point within g.CurrentTableStack[] */
    temp_data : ptr[mut ImGuiTableTempData]?,
    /** Point within raw_data[] */
    columns : mut ImGuiTableColumn[],
    /** Point within raw_data[]. Store display order of columns (when not reordered, the values are 0...Count-1) */
    display_order_to_index : mut ImGuiTableColumnIdx[],
    /** Point within raw_data[]. Store cells background requests for current row. */
    row_cell_data : mut ImGuiTableCellData[],
    /** Column display_order -> is_enabled map */
    enabled_mask_by_display_order : ImBitArrayPtr,
    /**
     * Column Index -> is_enabled map (== not hidden by user/api) in a format adequate for iterating column without
     * touching cold data
     */
    enabled_mask_by_index : ImBitArrayPtr,
    /** Column Index -> is_visible_x|is_visible_y map (== not hidden by user/api && not hidden by scrolling/cliprect) */
    visible_mask_by_index : ImBitArrayPtr,
    /** Which data were loaded from the .ini file (e.g. when order is not altered we won't save order) */
    settings_loaded_flags : ImGuiTableFlags,
    /** Offset in g.settings_tables */
    settings_offset : i32,
    last_frame_active : i32 = -1,
    /** Number of columns declared in begin_table */
    columns_count : i32,
    current_row : i32,
    current_column : i32,
    /**
     * Count of begin_table calls with same ID in the same frame (generally 0). This is a little bit similar to
     * begin_count for a window, but multiple tables with the same ID are multiple tables, they are just synced.
     */
    instance_current : i16,
    /** Mark which instance (generally 0) of the same ID is being interacted with */
    instance_interacted : i16,
    row_pos_y1 : f32,
    row_pos_y2 : f32,
    /** Height submitted to table_next_row */
    row_min_height : f32,
    /** Top and bottom padding. Reloaded during row change. */
    row_cell_padding_y : f32,
    row_text_baseline : f32,
    row_indent_offset_x : f32,
    /** Current row flags, see ImGuiTableRowFlags_ */
    row_flags : ImGuiTableRowFlags,
    last_row_flags : ImGuiTableRowFlags,
    /**
     * Counter for alternating background colors (can be fast-forwarded by e.g clipper), not same as current_row because
     * header rows typically don't increase this.
     */
    row_bg_color_counter : i32,
    /** Background color override for current row. */
    row_bg_color        : u32[2],
    border_color_strong : u32,
    border_color_light  : u32,
    border_x1           : f32,
    border_x2           : f32,
    border_size         : f32,
    host_indent_x       : f32,
    min_column_width    : f32,
    outer_padding_x     : f32,
    /** Padding from each borders. Locked in begin_table/Layout. */
    cell_padding_x : f32,
    /** Spacing between non-bordered cells. Locked in begin_table/Layout. */
    cell_spacing_x1 : f32,
    cell_spacing_x2 : f32,
    /** User value passed to begin_table, see comments at the top of begin_table for details. */
    inner_width : f32,
    /** Sum of current column width */
    columns_given_width : f32,
    /**
     * Sum of ideal column width in order nothing to be clipped, used for auto-fitting and content width submission in
     * outer window
     */
    columns_auto_fit_width : f32,
    /** Sum of weight of all enabled stretching columns */
    columns_stretch_sum_weights : f32,
    resized_column_next_width : f32,
    /**
     * Lock minimum contents width while resizing down in order to not create feedback loops. But we allow growing the
     * table.
     */
    resize_lock_min_contents_x2 : f32,
    /** Reference scale to be able to rescale columns on font/dpi changes. */
    ref_scale : f32,
    /** Set by table_angled_headers_row, used in table_update_layout */
    angled_headers_height : f32,
    /** Set by table_angled_headers_row, used in table_update_layout */
    angled_headers_slope : f32,
    /**
     * Note: for non-scrolling table, outer_rect.max.y is often FLT_MAX until end_table, unless a height has been
     * specified in begin_table.
     */
    outer_rect : ImRect,
    /** inner_rect but without decoration. As with outer_rect, for non-scrolling tables, inner_rect.max.y is " */
    inner_rect : ImRect,
    work_rect : ImRect,
    inner_clip_rect : ImRect,
    /**
     * We use this to cpu-clip cell background color fill, evolve during the frame as we cross frozen rows boundaries
     */
    bg_clip_rect : ImRect,
    /**
     * Actual ImDrawCmd clip rect for BG0/1 channel. This tends to be == outer_window.clip_rect at begin_table because
     * output in BG0/BG1 is cpu-clipped
     */
    bg0_clip_rect_for_draw_cmd : ImRect,
    /**
     * Actual ImDrawCmd clip rect for BG2 channel. This tends to be a correct, tight-fit, because output to BG2 are done
     * by widgets relying on regular clip_rect.
     */
    bg2_clip_rect_for_draw_cmd : ImRect,
    /**
     * This is used to check if we can eventually merge our columns draw calls into the current draw call of the current
     * window.
     */
    host_clip_rect : ImRect,
    /** Backup of inner_window.clip_rect during PushTableBackground()/PopTableBackground() */
    host_backup_inner_clip_rect : ImRect,
    /** Parent window for the table */
    outer_window : ptr[mut ImGuiWindow]?,
    /** Window holding the table data (== outer_window or a child window) */
    inner_window : ptr[mut ImGuiWindow]?,
    /** Contiguous buffer holding columns names */
    columns_names : ImGuiTextBuffer,
    /**
     * Shortcut to temp_data.draw_splitter while in table. Isolate draw commands per columns to avoid switching clip
     * rect constantly
     */
    draw_splitter : ptr[mut ImDrawListSplitter]?,
    instance_data_first : ImGuiTableInstanceData,
    /** FIXME-OPT: Using a small-vector pattern would be good. */
    instance_data_extra : ImGuiTableInstanceData[..],
    /** Public facing sorts specs, this is what we return in table_get_sort_specs */
    sort_specs : ImGuiTableSortSpecs,
    /** FIXME-OPT: Using a small-vector pattern would be good. */
    sort_specs_multi : ImGuiTableColumnSortSpecs[..],
    sort_specs_single : ImGuiTableColumnSortSpecs,
    sort_specs_count : ImGuiTableColumnIdx,
    /** Number of enabled columns (<= columns_count) */
    columns_enabled_count : ImGuiTableColumnIdx,
    /** Number of enabled columns using fixed width (<= columns_count) */
    columns_enabled_fixed_count : ImGuiTableColumnIdx,
    /** Count calls to table_setup_column */
    decl_columns_count : ImGuiTableColumnIdx,
    /** Count columns with angled headers */
    angled_headers_count : ImGuiTableColumnIdx,
    /**
     * Index of column whose visible region is being hovered. Important: == columns_count when hovering empty region
     * after the right-most column!
     */
    hovered_column_body : ImGuiTableColumnIdx,
    /** Index of column whose right-border is being hovered (for resizing). */
    hovered_column_border : ImGuiTableColumnIdx,
    /** Index of column which should be highlighted. */
    highlight_column_header : ImGuiTableColumnIdx,
    /** Index of single column requesting auto-fit. */
    auto_fit_single_column : ImGuiTableColumnIdx,
    /** Index of column being resized. Reset when instance_current==0. */
    resized_column : ImGuiTableColumnIdx,
    /** Index of column being resized from previous frame. */
    last_resized_column : ImGuiTableColumnIdx,
    /** Index of column header being held. */
    held_header_column : ImGuiTableColumnIdx,
    /** Index of column header being held from previous frame. */
    last_held_header_column : ImGuiTableColumnIdx,
    /** Index of column being reordered. (not cleared) */
    reorder_column : ImGuiTableColumnIdx,
    /** Requested display order of column being reordered. */
    reorder_column_dst_order : ImGuiTableColumnIdx,
    /** Index of left-most non-hidden column. */
    left_most_enabled_column : ImGuiTableColumnIdx,
    /** Index of right-most non-hidden column. */
    right_most_enabled_column : ImGuiTableColumnIdx,
    /** Index of left-most stretched column. */
    left_most_stretched_column : ImGuiTableColumnIdx,
    /** Index of right-most stretched column. */
    right_most_stretched_column : ImGuiTableColumnIdx,
    /** Column right-clicked on, of -1 if opening context menu from a neutral/empty spot */
    context_popup_column : ImGuiTableColumnIdx,
    /** Requested frozen rows count */
    freeze_rows_request : ImGuiTableColumnIdx,
    /** Actual frozen row count (== freeze_rows_request, or == 0 when no scrolling offset) */
    freeze_rows_count : ImGuiTableColumnIdx,
    /** Requested frozen columns count */
    freeze_columns_request : ImGuiTableColumnIdx,
    /** Actual frozen columns count (== freeze_columns_request, or == 0 when no scrolling offset) */
    freeze_columns_count : ImGuiTableColumnIdx,
    /** Index of current row_cell_data[] entry in current row */
    row_cell_data_current : ImGuiTableColumnIdx,
    /** Redirect non-visible columns here. */
    dummy_draw_channel : ImGuiTableDrawChannelIdx,
    /**
     * For selectable and other widgets drawing across columns after the freezing line. Index within
     * draw_splitter.channels[]
     */
    bg2_draw_channel_current : ImGuiTableDrawChannelIdx,
    bg2_draw_channel_unfrozen : ImGuiTableDrawChannelIdx,
    /** ImGuiNavLayer at the time of begin_table. */
    nav_layer : i8,
    /** Set by table_update_layout which is called when beginning the first row. */
    is_layout_locked : bool,
    /** Set when inside table_begin_row/table_end_row. */
    is_inside_row       : bool,
    is_new_table        : bool,
    is_initializing     : bool,
    is_reconcile_mode   : bool,
    is_sort_specs_dirty : bool,
    /** Set when the first row had the ImGuiTableRowFlags_Headers flag. */
    is_using_headers : bool,
    /** Set when default context menu is open (also see: context_popup_column, instance_interacted). */
    is_context_popup_open : bool,
    /** Disable default context menu. You may submit your own using table_begin_context_menu_popup/end_popup */
    disable_default_context_menu : bool,
    is_settings_request_load : bool,
    /** Set when table settings have changed and needs to be reported into ImGuiTableSettings data. */
    is_settings_dirty : bool,
    /** Set when display order is unchanged from default (display_order contains 0...Count-1) */
    is_default_display_order : bool,
    /** Set when enabled/visibility is unchanged from default */
    is_default_visibility : bool,
    /** Set to queue a call to table_reset_settings in begin_table */
    is_reset_all_request           : bool,
    is_reset_display_order_request : bool,
    is_reset_visibility_request    : bool,
    is_reset_sizes_request         : bool,
    /** Set when we got past the frozen row. */
    is_unfrozen_rows : bool,
    /** Set if user didn't explicitly set a sizing policy in begin_table */
    is_default_sizing_policy : bool,
    is_active_id_alive_before_table : bool,
    is_active_id_in_table : bool,
    /** Whether ANY instance of this table had a vertical scrollbar during the current frame. */
    has_scrollbar_y_curr : bool,
    /** Whether ANY instance of this table had a vertical scrollbar during the previous. */
    has_scrollbar_y_prev : bool,
    /** Per-layout state; could be moved to ImGuiTableTempData. */
    has_unmeasured_stretch_width : bool,
    /** Includes fallback weights for unmeasured columns. Could be moved to ImGuiTableTempData. */
    has_stretch_weight_auto : bool,
    memory_compacted : bool,
    /**
     * Backup of inner_window->SkipItem at the end of begin_table, because we will overwrite inner_window->SkipItem on a
     * per-column basis
     */
    host_skip_items : bool,
}

/**
 * ~ImGuiTable: frees what a table holds, before its pool lets it go; the table is left empty, as a new one is, and
 * freeing it again does nothing.
 */
free_table :: fn(table : ptr[mut ImGuiTable]) {
    table_free_raw_data(table.raw_data)
    table.raw_data = table.raw_data[0..<0]
    table.columns = table.columns[0..<0]
    table.display_order_to_index = table.display_order_to_index[0..<0]
    table.row_cell_data = table.row_cell_data[0..<0]
    table.enabled_mask_by_display_order = table.enabled_mask_by_display_order[0..<0]
    table.enabled_mask_by_index = table.enabled_mask_by_index[0..<0]
    table.visible_mask_by_index = table.visible_mask_by_index[0..<0]
    array_free(&table.columns_names.buf)
    array_free(&table.instance_data_extra)
    array_free(&table.sort_specs_multi)
}

/**
 * Upstream's IM_ALLOC of a table's RawData, zeroed as upstream's memset after it does: size bytes, aligned for any of
 * the spans table_begin_init_memory cuts from it. The port's own; table_free_raw_data gives it back.
 */
table_alloc_raw_data :: fn(size : i32) -> mut u8[] {
    raw, error :: new_array_aligned(u8, cast[usize](max(size, 0)), TABLE_RAW_DATA_ALIGNMENT)
    assert(error == null, "ImGui: out of memory for a table's columns")
    for &byte in raw {
        byte^ = 0
    }
    return raw
}

/** Upstream's IM_FREE of a table's RawData, as table_alloc_raw_data gave it; an empty one is left alone. */
table_free_raw_data :: fn(raw_data : mut u8[]) {
    free_array_aligned(raw_data, TABLE_RAW_DATA_ALIGNMENT)
}

/** The alignment of a table's RawData, which upstream's IM_ALLOC gives as malloc's. */
TABLE_RAW_DATA_ALIGNMENT : usize : 16

/*
 * Transient data that are only needed between BeginTable() and EndTable(). Those buffers are shared (1 per level of
 * stacked tables).
 * - Accessing those requires chasing an extra pointer so for very frequently used data we leave them in the main table
 *   structure.
 * - We also leave out of this structure data that tend to be particularly useful for debugging/metrics.
 * FIXME-TABLE: more transient data could be stored in a stacked ImGuiTableTempData: e.g. SortSpecs.
 * sizeof() ~ 176 bytes.
 */
ImGuiTableTempData :: struct {
    /** Shortcut to g.tables[table_index]->outer_window.id. */
    window_id : ImGuiID,
    /** Index in g.tables.buf[] pool */
    table_index : i32,
    /** Last timestamp this structure was used */
    last_time_active : f32 = -1.0,
    /** Used in end_table */
    angled_headers_extra_width : f32,
    border_outer_sizes : ImRect,
    /** Used in table_angled_headers_row // FIXME: Single instance is enough? */
    angled_headers_requests : ImGuiTableHeaderData[..],
    /** Used in table_setup_column, table_update_layout. Cleared every frame. */
    reconcile_columns_requests : ImGuiTableReconcileColumnData[..],
    /** Used in begin_table -> table_update_layout when resizing. */
    old_columns_raw_data : mut u8[],
    old_columns_data : mut ImGuiTableColumn[],
    /** outer_size.x passed to begin_table */
    user_outer_size : ImVec2,
    draw_splitter : ImDrawListSplitter,
    /** Backup of inner_window.work_rect at the end of begin_table */
    host_backup_work_rect : ImRect,
    /** Backup of inner_window.parent_work_rect at the end of begin_table */
    host_backup_parent_work_rect : ImRect,
    /** Backup of inner_window.dc.prev_line_size at the end of begin_table */
    host_backup_prev_line_size : ImVec2,
    /** Backup of inner_window.dc.curr_line_size at the end of begin_table */
    host_backup_curr_line_size : ImVec2,
    /** Backup of inner_window.dc.cursor_max_pos at the end of begin_table */
    host_backup_cursor_max_pos : ImVec2,
    /** Backup of outer_window.dc.columns_offset at the end of begin_table */
    host_backup_columns_offset : ImVec1,
    /** Backup of outer_window.dc.item_width at the end of begin_table */
    host_backup_item_width : f32,
    /** Backup of outer_window.dc.item_width_stack.size at the end of begin_table */
    host_backup_item_width_stack_size : i32,
    /** Backup of inner_window.dc.layout_type at the end of begin_table */
    host_backup_layout_type : ImGuiLayoutType,
}

// sizeof() ~ 16
ImGuiTableColumnSettings :: struct {
    width_or_weight : f32,
    id              : ImGuiID,
    index           : ImGuiTableColumnIdx = -1,
    display_order   : ImGuiTableColumnIdx = -1,
    sort_order      : ImGuiTableColumnIdx = -1,
    sort_direction  : u8                  = ImGuiSortDirection.None,
    /** "Visible" in .ini file */
    is_enabled : i8 = -1,
    is_stretch : u8,
    /** Using during loading to mark finding a matching column. */
    is_loaded : bool,
}

// This is designed to be stored in a single ImChunkStream (1 header followed by N ImGuiTableColumnSettings, etc.)
ImGuiTableSettings :: struct {
    /** Set to 0 to invalidate/delete the setting */
    id : ImGuiID,
    /**
     * Indicate data we want to save using the Resizable/Reorderable/Sortable/Hideable flags (could be using its own
     * flags..)
     */
    save_flags : ImGuiTableFlags,
    /** Reference scale to be able to rescale columns on font/dpi changes. */
    ref_scale : f32,
    columns_count : ImGuiTableColumnIdx,
    /**
     * Maximum number of columns this settings instance can store, we can recycle a settings instance with lower number
     * of columns but not higher
     */
    columns_count_max : ImGuiTableColumnIdx,
    last_used_date : ImGuiPackedDate,
    /** Set when loaded from .ini data (to enable merging/loading .ini data into an already running context) */
    want_apply : bool,
}

/**
 * GetColumnSettings: the column settings stored after the settings in their chunk of g.settings_tables.
 *
 * @param table_settings Settings in g.settings_tables, as table_settings_create made them.
 * @return Its columns_count_max column settings, in that chunk: good until g.settings_tables next grows or is
 *     compacted. Upstream returns a pointer to the first.
 */
table_settings_get_column_settings :: fn(
    table_settings : ptr[mut ImGuiTableSettings]
) -> mut ImGuiTableColumnSettings[] {
    count :: cast[usize](max(table_settings.columns_count_max, 0))
    first :: cast[ptr[mut ImGuiTableColumnSettings]](cast[mut rawptr](cast[usize](table_settings)
        + size_of(ImGuiTableSettings)))
    return view_of(first, count)
}

// Tables: Internals
get_current_table :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiTable]? {
    return g.current_table
}

/**
 * TableGetInstanceData: the data a table keeps for an instance (a begin_table of the same ID in the same frame).
 *
 * @param instance_no 0 for the first, up to the table's instance_current; never null.
 */
table_get_instance_data :: fn(table : ptr[mut ImGuiTable], instance_no : i32) -> ptr[mut ImGuiTableInstanceData] {
    if instance_no == 0 {
        return &table.instance_data_first
    }
    at :: cast[usize](instance_no - 1)
    assert(instance_no > 0 && at < table.instance_data_extra.count, "ImGui: no such table instance")
    // Bounds: the assert's at < count, which the checks don't carry from a cast of instance_no - 1
    if at >= table.instance_data_extra.count {
        intrinsics.trap()
    }
    return &table.instance_data_extra[at]
}

/** TableGetInstanceID: the ID of a table's instance, the table's own ID for instance 0. */
table_get_instance_id :: fn(table : ptr[mut ImGuiTable], instance_no : i32) -> ImGuiID {
    return table_get_instance_data(table, instance_no).table_instance_id
}

/**
 * table->Columns[column_n], where upstream indexes it trusting column_n is one of the table's columns: its not being
 * one is a fault in the caller. The port's own.
 */
table_column :: fn(table : ptr[ImGuiTable], column_n : i32) -> ptr[mut ImGuiTableColumn] {
    at :: cast[usize](column_n)
    assert(column_n >= 0 && at < table.columns.count, "ImGui: no such table column")
    // Bounds: the assert's at < count, which the checks don't carry from a cast
    if at >= table.columns.count {
        intrinsics.trap()
    }
    return &table.columns[at]
}

/**
 * table->DisplayOrderToIndex[order_n]: the index of the column shown at order_n, which has to be one of the table's
 * display orders. The port's own.
 */
table_display_order_to_index :: fn(table : ptr[ImGuiTable], order_n : i32) -> i32 {
    at :: cast[usize](order_n)
    assert(order_n >= 0 && at < table.display_order_to_index.count, "ImGui: no such table display order")
    // Bounds: the assert's at < count, which the checks don't carry from a cast
    if at >= table.display_order_to_index.count {
        intrinsics.trap()
    }
    return cast[i32](table.display_order_to_index[at])
}

/**
 * table->DisplayOrderToIndex[order_n] = column_n, where upstream trusts order_n is one of the table's display orders:
 * its not being one is a fault in the caller. The port's own.
 */
table_set_display_order_to_index :: fn(table : ptr[ImGuiTable], order_n : i32, column_n : i32) {
    at :: cast[usize](order_n)
    assert(order_n >= 0 && at < table.display_order_to_index.count, "ImGui: no such table display order")
    // Bounds: the assert's at < count, which the checks don't carry from a cast
    if at >= table.display_order_to_index.count {
        intrinsics.trap()
    }
    table.display_order_to_index[at] = cast[ImGuiTableColumnIdx](column_n)
}

/**
 * table->Columns.index_from_ptr(column): the index of one of the table's columns, as a pointer to it gives it. The
 * port's own. Upstream subtracts the pointers; Hemera can't subtract pointers without casting them to integers, so
 * this looks for the column, in time linear in the column's index.
 *
 * @param column One of table.columns; asserts otherwise.
 */
table_column_index :: fn(table : ptr[ImGuiTable], column : ptr[ImGuiTableColumn]) -> i32 {
    for i in 0..<table.columns.count {
        if cast[rawptr](&table.columns[i]) == cast[rawptr](column) {
            return cast[i32](i)
        }
    }
    assert(false, "ImGui: a column not of the table")
    return -1
}

/**
 * table->TempData, where upstream trusts it's set, as it is between begin_table and end_table: its being null is a
 * fault in the caller. The port's own.
 */
table_temp_data_must :: fn(table : ptr[ImGuiTable]) -> ptr[mut ImGuiTableTempData] {
    return table.temp_data or_else compute[ptr[mut ImGuiTableTempData]] {
            assert(false, "ImGui: a table's temporary data used outside begin_table and end_table")
            intrinsics.trap()
        }
}

/**
 * table->DrawSplitter, where upstream trusts it's set, as it is from the table's first begin_table on: its being null
 * is a fault in the caller. The port's own.
 */
table_draw_splitter_must :: fn(table : ptr[ImGuiTable]) -> ptr[mut ImDrawListSplitter] {
    return table.draw_splitter or_else compute[ptr[mut ImDrawListSplitter]] {
            assert(false, "ImGui: a table's draw splitter used before its first begin_table")
            intrinsics.trap()
        }
}

// [SECTION] ImGui internal API

get_scale :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.style.main_scale
}

/** GetCurrentWindowRead: the window Begun last and not yet Ended; null outside Begin and End. */
get_current_window_read :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow]? {
    return g.current_window
}

/**
 * GetCurrentWindow. Upstream reads g.CurrentWindow and trusts it's set, as it is between Begin and End; an optional
 * says so here, and outside them is a fault in the caller.
 */
get_current_window :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow] {
    window :: g.current_window or_else compute[ptr[mut ImGuiWindow]] {
            assert(false, "ImGui: an item outside Begin and End")
            intrinsics.trap()
        }
    window.write_accessed = true
    return window
}

/**
 * g.CurrentWindow, where upstream reads it directly or through GetCurrentWindowRead() and trusts it's set, as it is
 * between Begin and End: unlike get_current_window, it leaves write_accessed alone, which IsItemHovered and EndFrame
 * read to tell whether anything was submitted since Begin. Its being null is a fault in the caller.
 */
current_window_must :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow] {
    return g.current_window or_else compute[ptr[mut ImGuiWindow]] {
            assert(false, "ImGui: an item outside Begin and End")
            intrinsics.trap()
        }
}

set_window_parent_window_for_focus_route :: fn(
    window : ptr[mut ImGuiWindow],
    parent_window #escaping : ptr[mut ImGuiWindow]?
) {
    window.parent_window_for_focus_route = parent_window
}

window_rect_abs_to_rel :: fn(window : ptr[mut ImGuiWindow], r : ImRect) -> ImRect {
    off :: window.dc.cursor_start_pos
    return ImRect.{f32.[r.min.x - off.x, r.min.y - off.y], f32.[r.max.x - off.x, r.max.y - off.y]}
}

window_rect_rel_to_abs :: fn(window : ptr[mut ImGuiWindow], r : ImRect) -> ImRect {
    off :: window.dc.cursor_start_pos
    return ImRect.{f32.[r.min.x + off.x, r.min.y + off.y], f32.[r.max.x + off.x, r.max.y + off.y]}
}

window_pos_abs_to_rel :: fn(window : ptr[mut ImGuiWindow], p : ImVec2) -> ImVec2 {
    off :: window.dc.cursor_start_pos
    return f32.[p.x - off.x, p.y - off.y]
}

window_pos_rel_to_abs :: fn(window : ptr[mut ImGuiWindow], p : ImVec2) -> ImVec2 {
    off :: window.dc.cursor_start_pos
    return f32.[p.x + off.x, p.y + off.y]
}

get_pixel_density :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    return g.current_pixel_density
}

get_rounded_font_size :: fn(size : f32) -> f32 {
    return im_round(size)
}

get_foreground_draw_list_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ptr[mut ImDrawList] {
    // Upstream passes window->Viewport, which a window has from its first Begin on
    return get_viewport_bg_fg_draw_list(g, window_must_viewport(window), 1, "##Foreground")
        or_else compute[ptr[mut ImDrawList]] {
            assert(false, "ImGui: no foreground draw list")
            intrinsics.trap()
        }
}

/** ImGui::LocalizeGetMsg: the text registered for key, or "*Missing Text*" when there's none. */
localize_get_msg :: fn(g : ptr[mut ImGuiContext], key : ImGuiLocKey) -> string {
    msg :: g.localization_table[cast[usize](key)]
    return msg or_else "*Missing Text*"
}

// #ifndef IMGUI_DISABLE_OBSOLETE_FUNCTIONS
scroll_to_bring_rect_into_view :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], rect : ImRect) {
    scroll_to_rect(g, window, rect, ImGuiScrollFlags_KeepVisibleEdgeY)
}

// Basic Accessors
get_item_status_flags :: fn(g : ptr[mut ImGuiContext]) -> ImGuiItemStatusFlags {
    return g.last_item_data.status_flags
}

get_active_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    return g.active_id
}

get_focus_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    return g.nav_id
}

item_size_rect :: fn(g : ptr[mut ImGuiContext], bb : ImRect, text_baseline_y : f32 = -1.0) {
    // FIXME: This is a misleading API since we expect CursorPos to be bb.Min.
    item_size(g, rect_get_size(&bb), text_baseline_y)
}

/*
 * Inputs
 * FIXME: Eventually we should aim to move e.g. IsActiveIdUsingKey() into IsKeyXXX functions.
 */
is_named_key :: fn(key : ImGuiKey) -> bool {
    return cast[u32](key) >= ImGuiKey_NamedKey_BEGIN && cast[u32](key) < ImGuiKey_NamedKey_END
}

is_named_key_or_mod :: fn(key : ImGuiKey) -> bool {
    k :: cast[u32](key)
    return (k >= ImGuiKey_NamedKey_BEGIN && k < ImGuiKey_NamedKey_END)
        || k == cast[u32](ImGuiMod_Ctrl)
        || k == cast[u32](ImGuiMod_Shift)
        || k == cast[u32](ImGuiMod_Alt)
        || k == cast[u32](ImGuiMod_Super)
}

is_legacy_key :: fn(key : ImGuiKey) -> bool {
    return cast[u32](key) >= ImGuiKey_LegacyNativeKey_BEGIN && cast[u32](key) < ImGuiKey_LegacyNativeKey_END
}

is_keyboard_key :: fn(key : ImGuiKey) -> bool {
    return cast[u32](key) >= ImGuiKey_Keyboard_BEGIN && cast[u32](key) < cast[u32](ImGuiKey_Keyboard_END)
}

is_gamepad_key :: fn(key : ImGuiKey) -> bool {
    return cast[u32](key) >= cast[u32](ImGuiKey_Gamepad_BEGIN) && cast[u32](key) < ImGuiKey_Gamepad_END
}

is_mouse_key :: fn(key : ImGuiKey) -> bool {
    return cast[u32](key) >= cast[u32](ImGuiKey_Mouse_BEGIN) && cast[u32](key) < ImGuiKey_Mouse_END
}

is_alias_key :: fn(key : ImGuiKey) -> bool {
    return cast[u32](key) >= cast[u32](ImGuiKey_Aliases_BEGIN) && cast[u32](key) < ImGuiKey_Aliases_END
}

is_lr_mod_key :: fn(key : ImGuiKey) -> bool {
    return cast[u32](key) >= cast[u32](ImGuiKey.LeftCtrl) && cast[u32](key) <= cast[u32](ImGuiKey.RightSuper)
}

/** ConvertSingleModFlagToKey: a single ImGuiMod_ flag, passed as a key, to the key that holds its state. */
convert_single_mod_flag_to_key :: fn(key : ImGuiKey) -> ImGuiKey {
    k :: cast[u32](key)
    if k == cast[u32](ImGuiMod_Ctrl) {
        return .ReservedForModCtrl
    }
    if k == cast[u32](ImGuiMod_Shift) {
        return .ReservedForModShift
    }
    if k == cast[u32](ImGuiMod_Alt) {
        return .ReservedForModAlt
    }
    if k == cast[u32](ImGuiMod_Super) {
        return .ReservedForModSuper
    }
    return key
}

mouse_button_to_key :: fn(button : ImGuiMouseButton) -> ImGuiKey {
    assert(cast[u32](button) < ImGuiMouseButton_COUNT, "ImGui: a mouse button past ImGuiMouseButton_COUNT")
    return cast[ImGuiKey](cast[u32](ImGuiKey.MouseLeft) + cast[u32](button))
}

is_active_id_using_nav_dir :: fn(g : ptr[mut ImGuiContext], dir : ImGuiDir) -> bool {
    return (g.active_id_using_nav_dir_mask & (cast[u32](1) << cast[u32](dir))) != 0
}

get_key_owner_data :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> ptr[mut ImGuiKeyOwnerData] {
    named :: if (cast[u32](key) & cast[u32](ImGuiMod_Mask_)) != 0 { convert_single_mod_flag_to_key(key) } else { key }
    index :: cast[u32](named) - ImGuiKey_NamedKey_BEGIN
    assert(index < ImGuiKey_NamedKey_COUNT, "ImGui: a key that isn't a named key")
    return &g.keys_owner_data[index]
}

/** DockNodeGetRootNode: the root of the node's tree, the node itself when it has no parent. */
dock_node_get_root_node :: fn(node : ptr[mut ImGuiDockNode]) -> ptr[mut ImGuiDockNode] {
    it := node
    loop {
        it = it.parent_node or_break
    }
    return it
}

/** DockNodeIsInHierarchyOf: whether parent is the node or one of its ancestors; false for a null node. */
dock_node_is_in_hierarchy_of :: fn(node : ptr[mut ImGuiDockNode]?, parent : ptr[mut ImGuiDockNode]) -> bool {
    it := node
    loop {
        current :: it or_break
        if current == parent {
            return true
        }
        it = current.parent_node
    }
    return false
}

/** DockNodeGetDepth: how many ancestors the node has, 0 for a root. */
dock_node_get_depth :: fn(node : ptr[ImGuiDockNode]) -> i32 {
    depth : i32 = 0
    it := node.parent_node
    loop {
        parent :: it or_break
        it = parent.parent_node
        depth += 1
    }
    return depth
}

/** DockNodeGetWindowMenuButtonId: the ID of the node's window menu button, "#COLLAPSE" seeded with its ID. */
dock_node_get_window_menu_button_id :: fn(node : ptr[ImGuiDockNode]) -> ImGuiID {
    return im_hash_str("#COLLAPSE", node.id)
}

/** GetWindowDockNode: the dock node of the current window (which has to be set), null when it isn't docked. */
get_window_dock_node :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiDockNode]? {
    return current_window_must(g).dock_node
}

/** DockBuilderGetCentralNode: the central node of the tree a node of this ID is in; null with no such node. */
dock_builder_get_central_node :: fn(g : ptr[mut ImGuiContext], node_id : ImGuiID) -> ptr[mut ImGuiDockNode]? {
    node :: dock_builder_get_node(g, node_id) or_return null
    return dock_node_get_root_node(node).central_node
}

// Focus scope we are outputting into, set by push_focus_scope()
get_current_focus_scope :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    return g.current_focus_scope_id
}

/** GetBoxSelectState: g.box_select_state when the box-select of this ID (not 0) is active; null otherwise. */
get_box_select_state :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiBoxSelectState]? {
    return if id != 0 && g.box_select_state.id == id && g.box_select_state.is_active {
        &g.box_select_state
    }
    else {
        null
    }
}

/** GetMultiSelectState: the persistent state of the multi-select scope of this ID; null when there's none. */
get_multi_select_state :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiMultiSelectState]? {
    return pool_get_by_key(&g.multi_select_storage, id)
}

// Tab Bars
/** GetCurrentTabBar: the tab bar between begin_tab_bar and end_tab_bar; null outside one. */
get_current_tab_bar :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiTabBar]? {
    return g.current_tab_bar
}

/**
 * TabBarGetTabOrder: where a tab is in its tab bar, its visible order, counted from 0.
 *
 * @param tab One of the tab bar's tabs, as upstream's Tabs.index_from_ptr asserts.
 */
tab_bar_get_tab_order :: fn(tab_bar : ptr[mut ImGuiTabBar], tab : ptr[mut ImGuiTabItem]) -> i32 {
    data :: cast[usize](runtime.resizable(&tab_bar.tabs).data)
    at :: cast[usize](tab)
    assert(
        at >= data && at < data + tab_bar.tabs.count * size_of(ImGuiTabItem),
        "ImGui: tab_bar_get_tab_order of a tab not the tab bar's"
    )
    return cast[i32]((at - data) / size_of(ImGuiTabItem))
}

/** TempInputIsActive: whether id's temporary text input (a drag or slider typed into) is active or just deactivated. */
temp_input_is_active :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> bool {
    return (g.temp_input_id == id && g.active_id == id) || (g.input_text_deactivated_state.id == id)
}

/** GetInputTextState: the input text state, if id has it (is active, or was last). */
get_input_text_state :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiInputTextState]? {
    return if id != 0 && g.input_text_state.id == id { &g.input_text_state } else { null }
}

/*
 * This may be useful to apply workaround that a based on distinguish whenever an item is active as a text input
 * field.
 */
is_item_active_as_input_text :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return g.active_id != 0 && g.active_id == g.last_item_data.id && g.input_text_state.id == g.last_item_data.id
}

/** SetNextItemColorMarker: the next item's color marker, which drags and sliders draw; col is ImU32 RGBA. */
set_next_item_color_marker :: fn(g : ptr[mut ImGuiContext], col : u32) {
    g.next_item_data.has_flags |= ImGuiNextItemDataFlags_HasColorMarker
    g.next_item_data.color_marker = col
}

/** Whether an optional window is a window. */
is_window :: fn(maybe : ptr[mut ImGuiWindow]?, window : ptr[mut ImGuiWindow]) -> bool {
    match maybe {
        case Some(it) => {
            return it == window
        }
        case None => {
            return false
        }
    }
}

// [SECTION] ImFontLoader

/*
 * Hooks and storage for a given font backend.
 * This structure is likely to evolve as we add support for incremental atlas updates.
 * Conceptually this could be public, but API is still going to be evolve.
 */
ImFontLoader :: struct {
    name             : string,
    loader_init      : (fn(atlas : ptr[mut ImFontAtlas]) -> bool)?,
    loader_shutdown  : (fn(atlas : ptr[mut ImFontAtlas]))?,
    font_src_init    : (fn(atlas : ptr[mut ImFontAtlas], src : ptr[mut ImFontConfig]) -> bool)?,
    font_src_destroy : (fn(atlas : ptr[mut ImFontAtlas], src : ptr[mut ImFontConfig]))?,
    /** Required */
    font_src_get_glyph_index_from_codepoint : (fn(
        atlas : ptr[mut ImFontAtlas],
        src : ptr[mut ImFontConfig],
        codepoint : u32
    ) -> i32)?,
    font_src_contains_glyph                 : (fn(
        atlas : ptr[mut ImFontAtlas],
        src : ptr[mut ImFontConfig],
        glyph_index : i32
    ) -> bool)?,
    font_baked_init                         : (fn(
        atlas : ptr[mut ImFontAtlas],
        src : ptr[mut ImFontConfig],
        baked : ptr[mut ImFontBaked],
        loader_data_for_baked_src : rawptr
    ) -> bool)?,
    font_baked_destroy                      : (fn(
        atlas : ptr[mut ImFontAtlas],
        src : ptr[mut ImFontConfig],
        baked : ptr[mut ImFontBaked],
        loader_data_for_baked_src : rawptr
    ))?,
    /** Required */
    font_baked_load_glyph : (fn(
        atlas : ptr[mut ImFontAtlas],
        src : ptr[mut ImFontConfig],
        baked : ptr[mut ImFontBaked],
        loader_data_for_baked_src : rawptr,
        glyph_index : i32,
        out_glyph : ptr[mut ImFontGlyph]?,
        out_advance_x : ptr[mut f32]?
    ) -> bool)?,
    /**
     * Size of backend data, Per Baked * Per Source. Buffers are managed by core to avoid excessive allocations.
     * FIXME: At this point the two other types of buffers may be managed by core to be consistent?
     */
    font_baked_src_loader_data_size : usize,
}

// [SECTION] ImFontAtlas internal API

IMGUI_FONT_SIZE_MAX : f32 : (512.0)

IMGUI_FONT_SIZE_THRESHOLD_FOR_LOADADVANCEXONLYMODE : f32 : (128.0)

/** 20-bits signed: index to access builder.rects_index[]. */
ImFontAtlasRectId_IndexMask_ :: (0x0007FFFF)

/** 10-bits: entry generation, so each ID is unique and get can safely detected old identifiers. */
ImFontAtlasRectId_GenerationMask_ :: (0x3FF00000)

ImFontAtlasRectId_GenerationShift_ :: (20)

im_font_atlas_rect_id_get_index :: fn(id : ImFontAtlasRectId) -> i32 {
    return id & ImFontAtlasRectId_IndexMask_
}

im_font_atlas_rect_id_get_generation :: fn(id : ImFontAtlasRectId) -> u32 {
    return cast[u32](id & ImFontAtlasRectId_GenerationMask_) >> ImFontAtlasRectId_GenerationShift_
}

im_font_atlas_rect_id_make :: fn(index_idx : i32, gen_idx : i32) -> ImFontAtlasRectId {
    assert(
        index_idx >= 0
            && index_idx <= ImFontAtlasRectId_IndexMask_
            && gen_idx <= (ImFontAtlasRectId_GenerationMask_ >> ImFontAtlasRectId_GenerationShift_),
        "ImFontAtlasRectId_Make: the index or the generation is out of range"
    )
    return index_idx | (gen_idx << ImFontAtlasRectId_GenerationShift_)
}

/*
 * Packed rectangle lookup entry (we need an indirection to allow removing/reordering rectangles)
 * Users are returned ImFontAtlasRectId values which are meant to be persistent.
 * We handle this with an indirection. While Rects[] may be in theory shuffled, compacted etc., RectsIndex[] cannot, as
 * it is keyed by ImFontAtlasRectId. RectsIndex[] is used both as an index into Rects[] and an index into itself. This
 * is basically a free-list. See ImFontAtlasBuildAllocRectIndexEntry() code. Having this also makes it easier to e.g.
 * sort rectangles during repack.
 */
ImFontAtlasRectEntry :: struct {
    /**
     * When Used: ImFontAtlasRectId -> into Rects[]. When unused: index to next unused rects_index[] slot to consume
     * free-list.
     */
    target_index : i32,
    /** Increased each time the entry is reused for a new rectangle; 10 bits, upstream's bitfield, 1 to 1023. */
    generation : u32,
    is_used : u32,
}

/*
 * Data available to potential texture post-processing functions
 * Scoped: it's made on the stack around pointers its maker was given, and passed down by pointer.
 */
ImFontAtlasPostProcessData :: struct #scoped {
    font_atlas : ptr[mut ImFontAtlas]?,
    font       : ptr[mut ImFont]?,
    font_src   : ptr[mut ImFontConfig]?,
    font_baked : ptr[mut ImFontBaked]?,
    glyph      : ptr[mut ImFontGlyph]?,
    /** Upstream: void*; the block's pixels, from its top left to the end of what holds them, pitch bytes a row. */
    pixels : mut u8[],
    format : ImTextureFormat,
    pitch  : i32,
    width  : i32,
    height : i32,
}

// Internal storage for incrementally packing and building a ImFontAtlas
ImFontAtlasBuilder :: struct {
    /** Upstream: stbrp_context_opaque, as stbrp_context isn't in upstream's header; stb_rect_pack.hsc's is here. */
    pack_context : stbrp_context,
    pack_nodes : stbrp_node[..],
    rects : ImTextureRect[..],
    /** ImFontAtlasRectId -> index into Rects[] */
    rects_index : ImFontAtlasRectEntry[..],
    /** Misc scratch buffer */
    temp_buffer : u8[..],
    /** First unused entry */
    rects_index_free_list_start : i32 = -1,
    /** Number of packed rectangles. */
    rects_packed_count : i32,
    /** Number of packed pixels. Used when compacting to heuristically find the ideal texture size. */
    rects_packed_surface : i32,
    rects_discarded_count : i32,
    rects_discarded_surface : i32,
    /** Current frame count */
    frame_count : i32 = -1,
    /** Largest rectangle to pack (de-facto used as a "minimum texture size") */
    max_rect_size : ImVec2i,
    /** Bottom-right most used pixels */
    max_rect_bounds : ImVec2i,
    /** Disable resizing texture */
    lock_disable_resize : bool,
    /** Set when missing ImGuiBackendFlags_RendererHasTextures features forces atlas to preload everything. */
    preloaded_all_glyphs_ranges : bool,
    /** -1, or record with 0/1 whereas AddFontDefault() picked bitmap or vector font. */
    loaded_font_default_as_vector : i8 = -1,
    baked_pool : ImStableVector[ImFontBaked, 32],
    /** baked_id --> ImFontBaked* */
    baked_map : ImGuiStorage,
    baked_discarded_count : i32,
    /** White pixel + mouse cursors. Also happen to be fallback in case of packing failure. */
    pack_id_mouse_cursors       : ImFontAtlasRectId = -1,
    pack_id_lines_tex_data      : ImFontAtlasRectId = -1,
    pack_id_line_fract_tex_data : ImFontAtlasRectId = -1,
    pack_id_corners_tex_data    : ImFontAtlasRectId = -1,
    /** UVs for baked anti-aliased lines (u0, u1, v, 1/thickness) */
    tex_uv_lines : ImVec4[IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT],
    /** UVs for baked anti-aliased corners (0= fill, 1> stroke thickness) */
    tex_uv_corners : ImVec4[IM_DRAWLIST_TEX_CORNERS_ROUNDING_MAX * IM_DRAWLIST_TEX_CORNERS_THICKNESS_MAX],
}

// [SECTION] Test Engine specific hooks (imgui_test_engine)

/**
 * ImGuiTestEngineHook_ItemAdd: an item was added, its ID and rectangle as ItemAdd recorded them.
 *
 * @param g The context the item is in.
 * @param id The item's ID, never 0.
 * @param bb Its rectangle, in screen pixels: ItemAdd's navigation rectangle, the item's own unless it gave another.
 * @param item_data What ItemAdd recorded about it, g.last_item_data; null where upstream passes NULL (a window's own
 *     entry, or an item added without ItemAdd). Only for the call.
 */
ImGuiTestEngineHookItemAddFn :: alias fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    bb : ImRect,
    item_data : ptr[ImGuiLastItemData]?
)

/**
 * ImGuiTestEngineHook_ItemInfo: a widget's label and status flags, after it was added.
 *
 * @param g The context the item is in.
 * @param id The item's ID.
 * @param label Its label as the widget was given it, "##" part and all; only for the call, so a hook keeping it copies.
 * @param flags Its status: g.last_item_data's, with ImGuiItemStatusFlags_Openable, _Opened, _Checkable, _Checked and
 *     _Inputable as the widget adds them.
 */
ImGuiTestEngineHookItemInfoFn :: alias fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    label : string,
    flags : ImGuiItemStatusFlags
)

/**
 * ImGuiTestEngineHook_Log: a line for the test's log, from the library's own logging.
 *
 * @param g The context logging.
 * @param text The line, already formatted, without its trailing new line; only for the call.
 */
ImGuiTestEngineHookLogFn :: alias fn(g : ptr[mut ImGuiContext], text : string)

/**
 * ImGuiTestEngine_FindItemDebugLabel: the label a test engine knows an item by, for the debug tools.
 *
 * @param g The context.
 * @param id The item's ID.
 * @return Its label, valid until the next frame; null if the engine hasn't seen it.
 */
ImGuiTestEngineFindItemDebugLabelFn :: alias fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> string?

/**
 * Upstream's extern hooks, which a test engine defines: here function values in the context, which a test engine
 * sets (g.test_engine_hooks) along with g.test_engine_hook_items. Each one left null is skipped.
 */
ImGuiTestEngineHooks :: struct {
    item_add              : ImGuiTestEngineHookItemAddFn?,
    item_info             : ImGuiTestEngineHookItemInfoFn?,
    log                   : ImGuiTestEngineHookLogFn?,
    find_item_debug_label : ImGuiTestEngineFindItemDebugLabelFn?,
}

/** IMGUI_TEST_ENGINE_ITEM_ADD: register an item's bounding box, when g.test_engine_hook_items asks for it. */
imgui_test_engine_item_add :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    bb : ImRect,
    item_data : ptr[ImGuiLastItemData]?
) {
    if g.test_engine_hook_items {
        match g.test_engine_hooks.item_add {
            case Some(hook) => hook(g, id, bb, item_data)
            case None => {}
        }
    }
}

/** IMGUI_TEST_ENGINE_ITEM_INFO: register an item's label and status flags, when g.test_engine_hook_items asks. */
imgui_test_engine_item_info :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    label : string,
    flags : ImGuiItemStatusFlags
) {
    if g.test_engine_hook_items {
        match g.test_engine_hooks.item_info {
            case Some(hook) => hook(g, id, label, flags)
            case None => {}
        }
    }
}

/** IMGUI_TEST_ENGINE_LOG: a custom log entry from user land into the test log; its format is Hemera's. */
imgui_test_engine_log :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    match g.test_engine_hooks.log {
        case Some(hook) => {
            storage : u8[1024]
            text := text_buffer.make(storage)
            text_buffer.append_format(&text, format_string, args)
            hook(g, text_buffer.as_string(&text))
        }
        case None => {}
    }
}

/** ImGuiTestEngine_FindItemDebugLabel: the engine's label for an item, null when there's no engine or it hasn't one. */
imgui_test_engine_find_item_debug_label :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> string? {
    match g.test_engine_hooks.find_item_debug_label {
        case Some(hook) => return hook(g, id)
        case None => return null
    }
}
