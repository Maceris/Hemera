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

/* Everything: positions on Windows, both register files and the stack elsewhere */
double hs_everything(Point p, Double4 d, Long3 l, Vec3 v, Bytes3 b, Int3 i, Double2 e, long long n, float f) {
    return (double)hs_point(p) + hs_double4(d) + (double)hs_long3(l) + hs_vec3(v) + (double)hs_bytes3(b)
        + (double)hs_int3(i) + hs_double2(e) + (double)n + f;
}
