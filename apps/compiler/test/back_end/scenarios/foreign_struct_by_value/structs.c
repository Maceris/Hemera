/*
 * The C side of the foreign_struct_by_value scenario: functions that take and give structs by value, built by a C
 * compiler, so the program checks it passes them as C's own convention does. Each struct is one the platforms' C
 * conventions lower differently: in integer registers, in floating-point ones, as both, through a pointer to a copy,
 * or on the stack. Nothing here uses the C library, so it links into a program that doesn't.
 */

#include <stdbool.h>

typedef struct { int x, y; } Point;
typedef struct { unsigned char a, b, c; } Bytes3;
typedef struct { float x, y; } Vec2;
typedef struct { float x, y, z; } Vec3;
typedef struct { double x, y; } Double2;
typedef struct { double x, y, z, w; } Double4;
typedef struct { long long a; double b; } Mixed;
typedef struct { int a, b, c; } Int3;
typedef struct { long long a, b, c; } Long3;
typedef struct { float f[2]; int i; } Arrayed;
typedef struct { Point p; float w; } Nested;
typedef struct { const char* text; long long count; } Text;
typedef struct { bool on; unsigned char level; short delta; } Flags;
typedef struct { float f; signed char c; } Small;
typedef union { float f; int i; } Either;

long long hs_point(Point p) { return p.x * 1000LL + p.y; }
long long hs_bytes3(Bytes3 b) { return b.a * 10000LL + b.b * 100LL + b.c; }
double hs_vec2(Vec2 v) { return v.x * 10.0 + v.y; }
double hs_vec3(Vec3 v) { return v.x * 100.0 + v.y * 10.0 + v.z; }
double hs_double2(Double2 v) { return v.x * 10.0 + v.y; }
double hs_double4(Double4 v) { return v.x * 1000.0 + v.y * 100.0 + v.z * 10.0 + v.w; }
double hs_mixed(Mixed m) { return (double)m.a * 10.0 + m.b; }
long long hs_int3(Int3 v) { return v.a * 10000LL + v.b * 100LL + v.c; }
long long hs_long3(Long3 v) { return v.a * 10000LL + v.b * 100LL + v.c; }
double hs_arrayed(Arrayed v) { return v.f[0] * 100.0 + v.f[1] * 10.0 + v.i; }
double hs_nested(Nested n) { return n.p.x * 100.0 + n.p.y * 10.0 + n.w; }
long long hs_text(Text t) { return t.text[0] * 1000LL + t.text[t.count - 1] + t.count * 1000000LL; }
long long hs_flags(Flags f) { return (f.on ? 100000LL : 0) + f.level * 1000LL + f.delta; }

Point hs_make_point(int x, int y) { Point p = { x, y }; return p; }
Bytes3 hs_make_bytes3(unsigned char a) { Bytes3 b = { a, (unsigned char)(a + 1), (unsigned char)(a + 2) }; return b; }
Vec2 hs_make_vec2(float x) { Vec2 v = { x, x + 1.0f }; return v; }
Vec3 hs_make_vec3(float x) { Vec3 v = { x, x + 1.0f, x + 2.0f }; return v; }
Double2 hs_make_double2(double x) { Double2 v = { x, x + 1.0 }; return v; }
Double4 hs_make_double4(double x) { Double4 v = { x, x + 1.0, x + 2.0, x + 3.0 }; return v; }
Mixed hs_make_mixed(long long a, double b) { Mixed m = { a, b }; return m; }
Int3 hs_make_int3(int a) { Int3 v = { a, a + 1, a + 2 }; return v; }
Long3 hs_make_long3(long long a) { Long3 v = { a, a + 1, a + 2 }; return v; }
Arrayed hs_make_arrayed(float x, int i) { Arrayed v = { { x, x + 1.0f }, i }; return v; }
Nested hs_make_nested(int x, float w) { Nested n = { { x, x + 1 }, w }; return n; }
Flags hs_make_flags(bool on, unsigned char level, short delta) { Flags f = { on, level, delta }; return f; }

/* A float with an integer, each in a register of its kind on RISC-V, where a union isn't taken apart */
double hs_small(Small s) { return s.f * 10.0 + s.c; }
double hs_either(Either e) { return e.f; }
Small hs_make_small(float f, signed char c) { Small s = { f, c }; return s; }
Either hs_make_either(float f) { Either e = { f }; return e; }

/* The same once the floating-point registers are used up */
double hs_small_spill(Double2 a, Double2 b, Double2 c, Double2 d, Small s, Either e, float f) {
    return hs_double2(a) + hs_double2(b) + hs_double2(c) + hs_double2(d) + hs_small(s) * 100.0 + e.f * 1000.0 + f;
}

/* A struct given back with others taken, through where it's written first, the arguments after */
Long3 hs_add_long3(Long3 a, Long3 b, long long k) { Long3 v = { a.a + b.a + k, a.b + b.b + k, a.c + b.c + k }; return v; }
Vec3 hs_add_vec3(Vec3 a, Vec3 b) { Vec3 v = { a.x + b.x, a.y + b.y, a.z + b.z }; return v; }

/*
 * Past the registers: the integer ones used up before Int3 and Mixed, which then go on the stack, with the integers
 * after them; and the floating-point ones used up by two Double4s, before a Double2 and a double
 */
long long hs_integers_spill(long long a, long long b, long long c, long long d, long long e, long long f, long long g,
    Int3 s, long long h, Mixed m, Point p) {
    return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + hs_int3(s) * 8 + h * 9 + (long long)hs_mixed(m) * 10
        + hs_point(p) * 11;
}

double hs_floats_spill(Double4 a, Double4 b, Double2 c, double d, Vec2 e, float f) {
    return hs_double4(a) + hs_double4(b) * 2.0 + hs_double2(c) * 3.0 + d * 4.0 + hs_vec2(e) * 5.0 + f * 6.0;
}

/*
 * The other way: C calling functions it's given, which take and give the same structs. Each is called with values made
 * here, and what it gives back is checked, or passed on, here
 */
long long hs_call_point(Point (*f)(Point)) { Point p = { 3, 4 }; return hs_point(f(p)); }
long long hs_call_bytes3(Bytes3 (*f)(Bytes3)) { Bytes3 b = { 5, 6, 7 }; return hs_bytes3(f(b)); }
double hs_call_vec2(Vec2 (*f)(Vec2)) { Vec2 v = { 1.5f, 2.5f }; return hs_vec2(f(v)); }
double hs_call_vec3(Vec3 (*f)(Vec3, Vec3)) { Vec3 a = { 1, 2, 3 }, b = { 0.5f, 0.25f, 0.125f }; return hs_vec3(f(a, b)); }
double hs_call_double2(Double2 (*f)(Double2)) { Double2 v = { 1, 2 }; return hs_double2(f(v)); }
double hs_call_double4(Double4 (*f)(Double4, double)) { Double4 v = { 1, 2, 3, 4 }; return hs_double4(f(v, 5)); }
double hs_call_mixed(Mixed (*f)(Mixed)) { Mixed m = { 6, 0.5 }; return hs_mixed(f(m)); }
long long hs_call_int3(Int3 (*f)(Int3)) { Int3 v = { 1, 2, 3 }; return hs_int3(f(v)); }
long long hs_call_long3(Long3 (*f)(Long3, Long3, long long)) {
    Long3 a = { 1, 2, 3 }, b = { 10, 20, 30 };
    return hs_long3(f(a, b, 4));
}
double hs_call_small(Small (*f)(Small, Either)) { Small s = { 1.5f, -3 }; Either e = { 2.0f }; return hs_small(f(s, e)); }
long long hs_call_flags(Flags (*f)(Flags)) { Flags v = { false, 3, -4 }; return hs_flags(f(v)); }

/* Past the registers, as hs_integers_spill and hs_floats_spill take them, the result only a number */
long long hs_call_integers_spill(long long (*f)(long long, long long, long long, long long, long long, long long, long long,
    Int3, long long, Mixed, Point)) {
    Int3 s = { 1, 2, 3 };
    Mixed m = { 3, 0.5 };
    Point p = { 2, 1 };
    return f(1, 2, 3, 4, 5, 6, 7, s, 8, m, p);
}
double hs_call_floats_spill(double (*f)(Double4, Double4, Double2, double, Vec2, float)) {
    Double4 a = { 1, 2, 3, 4 }, b = { 5, 6, 7, 8 };
    Double2 c = { 1, 2 };
    Vec2 e = { 3, 4 };
    return f(a, b, c, 0.5, e, 0.25f);
}

/* Everything: positions on Windows, both register files and the stack elsewhere */
double hs_everything(Point p, Double4 d, Long3 l, Vec3 v, Bytes3 b, Int3 i, Double2 e, long long n, float f) {
    return (double)hs_point(p) + hs_double4(d) + (double)hs_long3(l) + hs_vec3(v) + (double)hs_bytes3(b)
        + (double)hs_int3(i) + hs_double2(e) + (double)n + f;
}

/* Its own functions' addresses, for calls through them */
void* hs_address(int which) {
    switch (which) {
    case 0: return (void*)hs_point;
    case 1: return (void*)hs_make_point;
    case 2: return (void*)hs_make_double4;
    case 3: return (void*)hs_integers_spill;
    case 4: return (void*)hs_floats_spill;
    case 5: return (void*)hs_add_long3;
    case 6: return (void*)hs_everything;
    case 7: return (void*)hs_make_vec2;
    case 8: return (void*)hs_add_vec3;
    default: return 0;
    }
}
