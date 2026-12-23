/*
 * 128-bit integers divided and converted to and from floats, which no processor has instructions for
 * (base/runtime/wide.hsc), and written as text. The rows are what Python's exact integers give.
 */

package wide_integers

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"

/** A u128 of its halves. */
wide :: fn(high : u64, low : u64) -> u128 {
    return cast[u128](high) << 64 | low
}

/** A division: of the bits as unsigned numbers, and as signed ones. */
Division :: struct {
    a               : u128,
    b               : u128,
    quotient        : u128,
    left            : u128,
    signed_quotient : u128,
    signed_left     : u128,
}

row :: fn(a : u128, b : u128, quotient : u128, left : u128, signed_quotient : u128, signed_left : u128) -> Division {
    return Division.{
        a = a,
        b = b,
        quotient = quotient,
        left = left,
        signed_quotient = signed_quotient,
        signed_left = signed_left,
    }
}

divides #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    rows :: Division.[
        row(
            wide(0x0, 0x3),
            wide(0x0, 0x8ac7230489e80000),
            wide(0x0, 0x0),
            wide(0x0, 0x3),
            wide(0x0, 0x0),
            wide(0x0, 0x3)
        ),
        row(
            wide(0x8000000000000000, 0x0),
            wide(0x7fffffffffffffff, 0xffffffffffffffff),
            wide(0x0, 0x1),
            wide(0x0, 0x1),
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0xffffffffffffffff, 0xffffffffffffffff)
        ),
        row(wide(0x0, 0x1), wide(0x0, 0x7), wide(0x0, 0x0), wide(0x0, 0x1), wide(0x0, 0x0), wide(0x0, 0x1)),
        row(wide(0x0, 0x7), wide(0x0, 0x7), wide(0x0, 0x1), wide(0x0, 0x0), wide(0x0, 0x1), wide(0x0, 0x0)),
        row(
            wide(0x0, 0x8000000000000000),
            wide(0x8000000000000000, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x0),
            wide(0x0, 0x8000000000000000)
        ),
        row(
            wide(0x1, 0x1),
            wide(0x0, 0x2),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x1),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x1)
        ),
        row(
            wide(0x8000000000000000, 0x1),
            wide(0xffffffff, 0xffffffffffffffff),
            wide(0x0, 0x80000000),
            wide(0x0, 0x80000001),
            wide(0xffffffffffffffff, 0xffffffff80000000),
            wide(0xffffffffffffffff, 0xffffffff80000001)
        ),
        row(
            wide(0xffffffff, 0x1),
            wide(0x8000000000000000, 0x0),
            wide(0x0, 0x0),
            wide(0xffffffff, 0x1),
            wide(0x0, 0x0),
            wide(0xffffffff, 0x1)
        ),
        row(
            wide(0x0, 0x7),
            wide(0x0, 0x8ac7230489e80000),
            wide(0x0, 0x0),
            wide(0x0, 0x7),
            wide(0x0, 0x0),
            wide(0x0, 0x7)
        ),
        row(
            wide(0x7fffffffffffffff, 0xffffffffffffffff),
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x0, 0x0),
            wide(0x7fffffffffffffff, 0xffffffffffffffff),
            wide(0xc000000000000000, 0x1),
            wide(0x0, 0x1)
        ),
        row(
            wide(0xffffffff, 0xffffffffffffffff),
            wide(0x8000000000000000, 0x1),
            wide(0x0, 0x0),
            wide(0xffffffff, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0xffffffff, 0xffffffffffffffff)
        ),
        row(
            wide(0x0, 0xa),
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0x0, 0x0),
            wide(0x0, 0xa),
            wide(0x0, 0x0),
            wide(0x0, 0xa)
        ),
        row(
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x1, 0x1),
            wide(0x0, 0xfffffffffffffffe),
            wide(0x1, 0x0),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xfffffffffffffffe)
        ),
        row(
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0xffffffff, 0x1),
            wide(0x0, 0x100000001),
            wide(0x0, 0xfffffffefffffffe),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xffffffffffffffff)
        ),
        row(
            wide(0x8000000000000000, 0x1),
            wide(0x0, 0x1),
            wide(0x8000000000000000, 0x1),
            wide(0x0, 0x0),
            wide(0x8000000000000000, 0x1),
            wide(0x0, 0x0)
        ),
        row(
            wide(0x0, 0x100000000),
            wide(0x0, 0xa),
            wide(0x0, 0x19999999),
            wide(0x0, 0x6),
            wide(0x0, 0x19999999),
            wide(0x0, 0x6)
        ),
        row(
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x0, 0x0),
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0xda6259abd2bc9dc2, 0xfb3aeee000000000),
            wide(0x0, 0x0)
        ),
        row(
            wide(0x8000000000000000, 0x1),
            wide(0x100000000, 0x0),
            wide(0x0, 0x80000000),
            wide(0x0, 0x1),
            wide(0xffffffffffffffff, 0xffffffff80000001),
            wide(0xffffffff00000000, 0x1)
        ),
        row(wide(0x0, 0x0), wide(0x0, 0x3), wide(0x0, 0x0), wide(0x0, 0x0), wide(0x0, 0x0), wide(0x0, 0x0)),
        row(
            wide(0x0, 0x8ac7230489e80000),
            wide(0xffffffff, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x8ac7230489e80000),
            wide(0x0, 0x0),
            wide(0x0, 0x8ac7230489e80000)
        ),
        row(
            wide(0x0, 0x7),
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0x0, 0x0),
            wide(0x0, 0x7),
            wide(0x0, 0x0),
            wide(0x0, 0x7)
        ),
        row(
            wide(0x0, 0x2),
            wide(0xffffffff, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0x0, 0x2),
            wide(0x0, 0x0),
            wide(0x0, 0x2)
        ),
        row(
            wide(0xffffffff, 0xffffffffffffffff),
            wide(0x1, 0x0),
            wide(0x0, 0xffffffff),
            wide(0x0, 0xffffffffffffffff),
            wide(0x0, 0xffffffff),
            wide(0x0, 0xffffffffffffffff)
        ),
        row(
            wide(0x1, 0x1),
            wide(0xffffffff, 0xffffffff),
            wide(0x0, 0x0),
            wide(0x1, 0x1),
            wide(0x0, 0x0),
            wide(0x1, 0x1)
        ),
        row(
            wide(0x0, 0x0),
            wide(0x5, 0x6bc75e2d63100000),
            wide(0x0, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0x0)
        ),
        row(wide(0x0, 0x2), wide(0x0, 0x7), wide(0x0, 0x0), wide(0x0, 0x2), wide(0x0, 0x0), wide(0x0, 0x2)),
        row(wide(0x0, 0x3), wide(0x1, 0x1), wide(0x0, 0x0), wide(0x0, 0x3), wide(0x0, 0x0), wide(0x0, 0x3)),
        row(
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0xb4c4b357a5793b85, 0xf675ddc000000000),
            wide(0x0, 0x0)
        ),
        row(
            wide(0xffffffff, 0x1),
            wide(0xffffffff, 0x1),
            wide(0x0, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x1),
            wide(0x0, 0x0)
        ),
        row(
            wide(0x0, 0x2),
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0x0, 0x0),
            wide(0x0, 0x2),
            wide(0x0, 0x0),
            wide(0x0, 0x2)
        ),
        row(wide(0x0, 0x1), wide(0x0, 0x3), wide(0x0, 0x0), wide(0x0, 0x1), wide(0x0, 0x0), wide(0x0, 0x1)),
        row(
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0x0, 0x8ac7230489e80000),
            wide(0x1, 0xd83c94fb6d2ac34a),
            wide(0x0, 0x2ed503946aefffff),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xffffffffffffffff)
        ),
        row(
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0x5, 0x6bc75e2d63100000),
            wide(0x0, 0x2f394219248446ba),
            wide(0x3, 0x6f7fd5afa65fffff),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xffffffffffffffff)
        ),
        row(
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0xffffffff, 0x1),
            wide(0x0, 0x100000001),
            wide(0x0, 0xfffffffefffffffd),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xfffffffffffffffe)
        ),
        row(
            wide(0x0, 0xffffffffffffffff),
            wide(0x1, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0x0, 0xffffffffffffffff)
        ),
        row(
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0x100000000, 0x0),
            wide(0x0, 0x4b3b4ca8),
            wide(0x5a86c47a, 0x98a224000000000),
            wide(0x0, 0x4b3b4ca8),
            wide(0x5a86c47a, 0x98a224000000000)
        ),
        row(
            wide(0x7fffffffffffffff, 0xffffffffffffffff),
            wide(0x0, 0x3),
            wide(0x2aaaaaaaaaaaaaaa, 0xaaaaaaaaaaaaaaaa),
            wide(0x0, 0x1),
            wide(0x2aaaaaaaaaaaaaaa, 0xaaaaaaaaaaaaaaaa),
            wide(0x0, 0x1)
        ),
        row(
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x8ac7230489e80000),
            wide(0x0, 0x0),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x0),
            wide(0x0, 0x8000000000000000)
        ),
        row(
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0x0, 0x3),
            wide(0x1e4e1a06f06bb291, 0xe361993ffffffffe),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xfffffffffffffffe)
        ),
        row(
            wide(0x0, 0x8000000000000000),
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x0, 0x0),
            wide(0x0, 0x8000000000000000),
            wide(0xffffffffffffffff, 0xc000000000000000),
            wide(0x0, 0x0)
        ),
        row(
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0x1, 0x0),
            wide(0x0, 0xffffffffffffffff),
            wide(0x0, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xffffffffffffffff)
        ),
        row(
            wide(0x7fffffffffffffff, 0xffffffffffffffff),
            wide(0xffffffff, 0x1),
            wide(0x0, 0x80000000),
            wide(0x7fffffff, 0xffffffff7fffffff),
            wide(0x0, 0x80000000),
            wide(0x7fffffff, 0xffffffff7fffffff)
        ),
        row(
            wide(0x0, 0x8000000000000000),
            wide(0xffffffff, 0xffffffff),
            wide(0x0, 0x0),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x0),
            wide(0x0, 0x8000000000000000)
        ),
        row(wide(0x0, 0xa), wide(0x0, 0xffffffff), wide(0x0, 0x0), wide(0x0, 0xa), wide(0x0, 0x0), wide(0x0, 0xa)),
        row(
            wide(0x8000000000000000, 0x0),
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0x8000000000000000, 0x0),
            wide(0x8000000000000000, 0x0),
            wide(0x0, 0x0)
        ),
        row(wide(0x0, 0x7), wide(0xffffffff, 0x1), wide(0x0, 0x0), wide(0x0, 0x7), wide(0x0, 0x0), wide(0x0, 0x7)),
        row(
            wide(0x0, 0x1),
            wide(0xffffffff, 0xffffffff),
            wide(0x0, 0x0),
            wide(0x0, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x1)
        ),
        row(wide(0x0, 0xa), wide(0x0, 0x3), wide(0x0, 0x3), wide(0x0, 0x1), wide(0x0, 0x3), wide(0x0, 0x1)),
        row(
            wide(0x0, 0x8ac7230489e80000),
            wide(0x1, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0x8ac7230489e80000),
            wide(0x0, 0x0),
            wide(0x0, 0x8ac7230489e80000)
        ),
        row(
            wide(0x0, 0xa),
            wide(0x8000000000000000, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0xa),
            wide(0x0, 0x0),
            wide(0x0, 0xa)
        ),
        row(
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x0, 0x2),
            wide(0x0, 0x0)
        ),
        row(wide(0x0, 0x0), wide(0xffffffff, 0x1), wide(0x0, 0x0), wide(0x0, 0x0), wide(0x0, 0x0), wide(0x0, 0x0)),
        row(
            wide(0xffffffff, 0x1),
            wide(0x7fffffffffffffff, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0xffffffff, 0x1),
            wide(0x0, 0x0),
            wide(0xffffffff, 0x1)
        ),
        row(
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x0, 0x7),
            wide(0x2492492492492492, 0x4924924924924924),
            wide(0x0, 0x2),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xfffffffffffffffe)
        ),
        row(
            wide(0x0, 0x1),
            wide(0x8000000000000000, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x1)
        ),
        row(
            wide(0x0, 0x1),
            wide(0x8000000000000000, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x1)
        ),
        row(
            wide(0x0, 0x100000000),
            wide(0x0, 0x100000000),
            wide(0x0, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x1),
            wide(0x0, 0x0)
        ),
        row(
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x0, 0x8000000000000000),
            wide(0x1, 0xffffffffffffffff),
            wide(0x0, 0x7ffffffffffffffe),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xfffffffffffffffe)
        ),
        row(wide(0x0, 0x3), wide(0x0, 0x3), wide(0x0, 0x1), wide(0x0, 0x0), wide(0x0, 0x1), wide(0x0, 0x0)),
        row(
            wide(0xffffffff, 0xffffffff),
            wide(0xffffffff, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0xffffffff, 0xffffffff),
            wide(0x0, 0x0),
            wide(0xffffffff, 0xffffffff)
        ),
        row(
            wide(0xffffffff, 0xffffffffffffffff),
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0x0, 0x0),
            wide(0xffffffff, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0xffffffff, 0xffffffffffffffff)
        ),
        row(
            wide(0x0, 0x8ac7230489e80000),
            wide(0x0, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0x0, 0x8ac7230489e80000),
            wide(0x0, 0x0),
            wide(0x0, 0x8ac7230489e80000)
        ),
        row(
            wide(0x0, 0xffffffffffffffff),
            wide(0x0, 0x8ac7230489e80000),
            wide(0x0, 0x1),
            wide(0x0, 0x7538dcfb7617ffff),
            wide(0x0, 0x1),
            wide(0x0, 0x7538dcfb7617ffff)
        ),
        row(
            wide(0x100000000, 0x0),
            wide(0xffffffffffffffff, 0xfffffffffffffffe),
            wide(0x0, 0x0),
            wide(0x100000000, 0x0),
            wide(0xffffffff80000000, 0x0),
            wide(0x0, 0x0)
        ),
        row(
            wide(0x7fffffffffffffff, 0xffffffffffffffff),
            wide(0x7fffffffffffffff, 0xffffffffffffffff),
            wide(0x0, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x1),
            wide(0x0, 0x0)
        ),
        row(
            wide(0x0, 0x0),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0x0),
            wide(0x0, 0x0)
        ),
        row(
            wide(0x0, 0x1),
            wide(0x5, 0x6bc75e2d63100000),
            wide(0x0, 0x0),
            wide(0x0, 0x1),
            wide(0x0, 0x0),
            wide(0x0, 0x1)
        ),
        row(
            wide(0x0, 0xffffffff),
            wide(0x0, 0xffffffffffffffff),
            wide(0x0, 0x0),
            wide(0x0, 0xffffffff),
            wide(0x0, 0x0),
            wide(0x0, 0xffffffff)
        ),
        row(
            wide(0x5, 0x6bc75e2d63100000),
            wide(0x4b3b4ca85a86c47a, 0x98a224000000000),
            wide(0x0, 0x0),
            wide(0x5, 0x6bc75e2d63100000),
            wide(0x0, 0x0),
            wide(0x5, 0x6bc75e2d63100000)
        ),
        row(
            wide(0xffffffff, 0x1),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x1fffffffe),
            wide(0x0, 0x1),
            wide(0x0, 0x1fffffffe),
            wide(0x0, 0x1)
        ),
        row(
            wide(0x2ff9391c4bfd, 0xcb5e41f4ae5d6477),
            wide(0x0, 0x55c9ab9),
            wide(0x8f287, 0xf9e2c7fbedbfca5a),
            wide(0x0, 0x4b2056d),
            wide(0x8f287, 0xf9e2c7fbedbfca5a),
            wide(0x0, 0x4b2056d)
        ),
        row(
            wide(0x2ce5347b23c7a75a, 0x3624ec2ed2129764),
            wide(0x3c2a31ef, 0xd5f81dbb5ab34a68),
            wide(0x0, 0xbf075565),
            wide(0x165a59b7, 0xd096bcbbe0c9b45c),
            wide(0x0, 0xbf075565),
            wide(0x165a59b7, 0xd096bcbbe0c9b45c)
        ),
        row(
            wide(0x2d240c, 0x9d1f33f5ee37deaf),
            wide(0x18336d7, 0x62c060bccbc9602b),
            wide(0x0, 0x0),
            wide(0x2d240c, 0x9d1f33f5ee37deaf),
            wide(0x0, 0x0),
            wide(0x2d240c, 0x9d1f33f5ee37deaf)
        ),
        row(
            wide(0x0, 0x6b90457d5),
            wide(0xcdf3ebb, 0x4bc0edcaa5dc1968),
            wide(0x0, 0x0),
            wide(0x0, 0x6b90457d5),
            wide(0x0, 0x0),
            wide(0x0, 0x6b90457d5)
        ),
        row(
            wide(0x423d5cba5936, 0xda00e4c6f6144e37),
            wide(0x0, 0x25e),
            wide(0x1bfb819328, 0x38f78d792594bbb1),
            wide(0x0, 0x139),
            wide(0x1bfb819328, 0x38f78d792594bbb1),
            wide(0x0, 0x139)
        ),
        row(
            wide(0x0, 0x2e3797bd7b20aa),
            wide(0x2097f87cf, 0x18d4e90d103336b2),
            wide(0x0, 0x0),
            wide(0x0, 0x2e3797bd7b20aa),
            wide(0x0, 0x0),
            wide(0x0, 0x2e3797bd7b20aa)
        ),
        row(
            wide(0x0, 0x321233d0fabe),
            wide(0x0, 0x3eb),
            wide(0x0, 0xcc7a516f7),
            wide(0x0, 0x101),
            wide(0x0, 0xcc7a516f7),
            wide(0x0, 0x101)
        ),
        row(
            wide(0x1ccfc5938730b, 0xc2a6200ba94781dd),
            wide(0x3bd0e3c86ae4, 0x4cf09ecc785e2583),
            wide(0x0, 0x7),
            wide(0x2a461ebd86cd, 0xa811c8745eb47b48),
            wide(0x0, 0x7),
            wide(0x2a461ebd86cd, 0xa811c8745eb47b48)
        ),
        row(
            wide(0x662763ef221, 0x772fd30f52c1114e),
            wide(0x0, 0x29d0a2798aab4),
            wide(0x0, 0x27168405728b076),
            wide(0x0, 0x1964a44e6a256),
            wide(0x0, 0x27168405728b076),
            wide(0x0, 0x1964a44e6a256)
        ),
        row(
            wide(0x0, 0xbf123989be),
            wide(0x1783ba488, 0xe15e25d3de714f6d),
            wide(0x0, 0x0),
            wide(0x0, 0xbf123989be),
            wide(0x0, 0x0),
            wide(0x0, 0xbf123989be)
        ),
        row(
            wide(0x3, 0x4705c2d91c387b1f),
            wide(0x0, 0x125c0181bfc),
            wide(0x0, 0x2db32c1),
            wide(0x0, 0x106ac002a23),
            wide(0x0, 0x2db32c1),
            wide(0x0, 0x106ac002a23)
        ),
        row(
            wide(0x0, 0xf6cd698087cb802),
            wide(0x0, 0xb0),
            wide(0x0, 0x166fc3c5ddccae),
            wide(0x0, 0x62),
            wide(0x0, 0x166fc3c5ddccae),
            wide(0x0, 0x62)
        ),
        row(
            wide(0x789d3c2, 0xf01cf87e50e9a0fd),
            wide(0x0, 0x2b),
            wide(0x2ce134, 0x294e11af96b809b2),
            wide(0x0, 0x17),
            wide(0x2ce134, 0x294e11af96b809b2),
            wide(0x0, 0x17)
        ),
        row(
            wide(0x4fdb3f2060574, 0xd94ad20178c3694b),
            wide(0x0, 0x648659de),
            wide(0xcb5d7, 0xcee668630897fc5e),
            wide(0x0, 0x5d05e1c7),
            wide(0xcb5d7, 0xcee668630897fc5e),
            wide(0x0, 0x5d05e1c7)
        ),
        row(
            wide(0xaca9c, 0x74315ed24a8592cb),
            wide(0x0, 0x3f971cb8bab34605),
            wide(0x0, 0x2b71a4),
            wide(0x0, 0x30ae11f4caed8297),
            wide(0x0, 0x2b71a4),
            wide(0x0, 0x30ae11f4caed8297)
        ),
        row(
            wide(0x0, 0xcd08958fdc),
            wide(0x0, 0x49),
            wide(0x0, 0x2cf058e3e),
            wide(0x0, 0x2e),
            wide(0x0, 0x2cf058e3e),
            wide(0x0, 0x2e)
        ),
        row(
            wide(0x0, 0x1405221a80e5e7d),
            wide(0x2eb4eb1afa, 0xf93d7730e963674e),
            wide(0x0, 0x0),
            wide(0x0, 0x1405221a80e5e7d),
            wide(0x0, 0x0),
            wide(0x0, 0x1405221a80e5e7d)
        ),
        row(
            wide(0x5c88, 0x77d1450a2f39d55a),
            wide(0x1fc, 0xbb7b239d111ef5da),
            wide(0x0, 0x2e),
            wide(0x11e, 0xc7b0ded11ba9a82e),
            wide(0x0, 0x2e),
            wide(0x11e, 0xc7b0ded11ba9a82e)
        ),
        row(
            wide(0x2cf71a3d9394d6, 0xc69d944e29d18400),
            wide(0x0, 0x2cf9af0c36a31),
            wide(0xf, 0xff14eaddbacd7df1),
            wide(0x0, 0x13df173c39edf),
            wide(0xf, 0xff14eaddbacd7df1),
            wide(0x0, 0x13df173c39edf)
        ),
        row(
            wide(0xcd454d554f, 0xf9b5e3d0b9f6cf07),
            wide(0x5735bbc77dccf4, 0x73fa07800f94f878),
            wide(0x0, 0x0),
            wide(0xcd454d554f, 0xf9b5e3d0b9f6cf07),
            wide(0x0, 0x0),
            wide(0xcd454d554f, 0xf9b5e3d0b9f6cf07)
        ),
        row(
            wide(0x23108845c34, 0xb81bbc02b753913),
            wide(0x2ddbb9e, 0x18043cdaf08360dc),
            wide(0x0, 0xc3be),
            wide(0x209b092, 0xfe01cc0d972bc1cb),
            wide(0x0, 0xc3be),
            wide(0x209b092, 0xfe01cc0d972bc1cb)
        ),
        row(
            wide(0x0, 0x1e55d),
            wide(0x370d40178a4d2c9, 0xef8c68ae1789d0f0),
            wide(0x0, 0x0),
            wide(0x0, 0x1e55d),
            wide(0x0, 0x0),
            wide(0x0, 0x1e55d)
        ),
        row(
            wide(0x0, 0x6756637a4ed4948),
            wide(0xc433e9d0f6540c7, 0xc8138e0865b6b12d),
            wide(0x0, 0x0),
            wide(0x0, 0x6756637a4ed4948),
            wide(0x0, 0x0),
            wide(0x0, 0x6756637a4ed4948)
        ),
        row(
            wide(0x1, 0x6850150dd55b8295),
            wide(0x7002, 0xd24b273a3f762b7),
            wide(0x0, 0x0),
            wide(0x1, 0x6850150dd55b8295),
            wide(0x0, 0x0),
            wide(0x1, 0x6850150dd55b8295)
        ),
        row(
            wide(0x0, 0x3cc),
            wide(0x0, 0x2c86d2dec451d),
            wide(0x0, 0x0),
            wide(0x0, 0x3cc),
            wide(0x0, 0x0),
            wide(0x0, 0x3cc)
        ),
        row(
            wide(0x153bd54928, 0x8803df533024a00f),
            wide(0x2c73, 0x1ba49aceca71cf15),
            wide(0x0, 0x7a4abd),
            wide(0x5bd, 0xc43153e62440ab8e),
            wide(0x0, 0x7a4abd),
            wide(0x5bd, 0xc43153e62440ab8e)
        ),
        row(
            wide(0x0, 0x4d99294e1e),
            wide(0x0, 0x23a6f9ffc9c03),
            wide(0x0, 0x0),
            wide(0x0, 0x4d99294e1e),
            wide(0x0, 0x0),
            wide(0x0, 0x4d99294e1e)
        ),
        row(
            wide(0xd8ab7c8de338, 0x5b8c95fe8a2564da),
            wide(0x121fb0732, 0xa006818d85b6846b),
            wide(0x0, 0xbf47),
            wide(0xc5901ec9, 0x1f1610fb47bad62d),
            wide(0x0, 0xbf47),
            wide(0xc5901ec9, 0x1f1610fb47bad62d)
        ),
        row(
            wide(0x0, 0xe),
            wide(0x721c, 0x72f469d5b0486fb3),
            wide(0x0, 0x0),
            wide(0x0, 0xe),
            wide(0x0, 0x0),
            wide(0x0, 0xe)
        ),
        row(
            wide(0x0, 0x76769b8df16b71),
            wide(0x0, 0x74fccb885),
            wide(0x0, 0x1033ac),
            wide(0x0, 0x9f52f315),
            wide(0x0, 0x1033ac),
            wide(0x0, 0x9f52f315)
        ),
        row(
            wide(0x0, 0x63d3f2),
            wide(0x5, 0x6710a26dd1c6aafa),
            wide(0x0, 0x0),
            wide(0x0, 0x63d3f2),
            wide(0x0, 0x0),
            wide(0x0, 0x63d3f2)
        ),
        row(
            wide(0x0, 0x2213b759c),
            wide(0x0, 0xf176d),
            wide(0x0, 0x2420),
            wide(0x0, 0xd33fc),
            wide(0x0, 0x2420),
            wide(0x0, 0xd33fc)
        ),
        row(
            wide(0x0, 0xacb26f1b279fe6e),
            wide(0xfb4aa928f72, 0x93b5250ff7bfc066),
            wide(0x0, 0x0),
            wide(0x0, 0xacb26f1b279fe6e),
            wide(0x0, 0x0),
            wide(0x0, 0xacb26f1b279fe6e)
        ),
        row(
            wide(0x59, 0x7e1efbc00fbaaf42),
            wide(0x0, 0xb41f47a30c4bc443),
            wide(0x0, 0x7f),
            wide(0x0, 0x229a71dcf6245205),
            wide(0x0, 0x7f),
            wide(0x0, 0x229a71dcf6245205)
        ),
        row(
            wide(0x0, 0x49387cbd286e0),
            wide(0x12666a50, 0x19395360e2b21623),
            wide(0x0, 0x0),
            wide(0x0, 0x49387cbd286e0),
            wide(0x0, 0x0),
            wide(0x0, 0x49387cbd286e0)
        ),
        row(
            wide(0xc09613ecb00, 0x505daeafc4fb2176),
            wide(0x0, 0x1),
            wide(0xc09613ecb00, 0x505daeafc4fb2176),
            wide(0x0, 0x0),
            wide(0xc09613ecb00, 0x505daeafc4fb2176),
            wide(0x0, 0x0)
        ),
        row(
            wide(0x309, 0xf0b8bf1ca772f941),
            wide(0x0, 0x93216f7a),
            wide(0x0, 0x54993e9ced8),
            wide(0x0, 0x177ebe51),
            wide(0x0, 0x54993e9ced8),
            wide(0x0, 0x177ebe51)
        ),
        row(
            wide(0x29f30b004f8fa, 0xd119d98824ba8c83),
            wide(0x0, 0x17),
            wide(0x1d2ea37aa6a6, 0xbb2da548b3af113d),
            wide(0x0, 0x8),
            wide(0x1d2ea37aa6a6, 0xbb2da548b3af113d),
            wide(0x0, 0x8)
        ),
        row(
            wide(0x0, 0x1670),
            wide(0x3389cfe43682, 0x1b46059a4487a69b),
            wide(0x0, 0x0),
            wide(0x0, 0x1670),
            wide(0x0, 0x0),
            wide(0x0, 0x1670)
        ),
        row(
            wide(0x523f482c, 0x2157b4ab8fdab2b6),
            wide(0x219c, 0x232811662b5b5b9b),
            wide(0x0, 0x27275),
            wide(0x1dd8, 0x157beaf45918cedf),
            wide(0x0, 0x27275),
            wide(0x1dd8, 0x157beaf45918cedf)
        ),
        row(
            wide(0x8b690c24917eade, 0x52be237bad078f03),
            wide(0x0, 0x115b4),
            wide(0x8083de32379, 0xf7c8a4328a941704),
            wide(0x0, 0xc33),
            wide(0x8083de32379, 0xf7c8a4328a941704),
            wide(0x0, 0xc33)
        ),
        row(wide(0x0, 0x7), wide(0x0, 0xcf61ff6), wide(0x0, 0x0), wide(0x0, 0x7), wide(0x0, 0x0), wide(0x0, 0x7)),
        row(
            wide(0x0, 0x1d393cb56),
            wide(0xf392f30010a5, 0x42174ce5dc1bbb58),
            wide(0x0, 0x0),
            wide(0x0, 0x1d393cb56),
            wide(0x0, 0x0),
            wide(0x0, 0x1d393cb56)
        ),
        row(
            wide(0x0, 0x7),
            wide(0x15243380dcf1, 0x5cc6fbb220152e14),
            wide(0x0, 0x0),
            wide(0x0, 0x7),
            wide(0x0, 0x0),
            wide(0x0, 0x7)
        ),
        row(
            wide(0x959c835, 0x29cdb60b032fa7c7),
            wide(0x0, 0x3eeba11bcd6),
            wide(0x0, 0x260b6a7838cfb),
            wide(0x0, 0x3d1a50479f5),
            wide(0x0, 0x260b6a7838cfb),
            wide(0x0, 0x3d1a50479f5)
        ),
        row(
            wide(0x0, 0x894c41),
            wide(0x0, 0xb59a16ce558),
            wide(0x0, 0x0),
            wide(0x0, 0x894c41),
            wide(0x0, 0x0),
            wide(0x0, 0x894c41)
        ),
        row(
            wide(0x0, 0x18723b2930),
            wide(0x555f1e428a1c, 0x6df0e952cb766b89),
            wide(0x0, 0x0),
            wide(0x0, 0x18723b2930),
            wide(0x0, 0x0),
            wide(0x0, 0x18723b2930)
        ),
        row(
            wide(0xe9c5, 0xea3ce3497221ea95),
            wide(0x38809a2be92d0b, 0x6f24bfc798a252e3),
            wide(0x0, 0x0),
            wide(0xe9c5, 0xea3ce3497221ea95),
            wide(0x0, 0x0),
            wide(0xe9c5, 0xea3ce3497221ea95)
        ),
        row(
            wide(0x0, 0x188f),
            wide(0x0, 0x1e488588c94),
            wide(0x0, 0x0),
            wide(0x0, 0x188f),
            wide(0x0, 0x0),
            wide(0x0, 0x188f)
        ),
        row(
            wide(0x81ec8d61a831bb1, 0x69d402989478f8),
            wide(0xfa5352279ab, 0xd6445d9af7ccef6),
            wide(0x0, 0x84de),
            wide(0x82c3fe16673, 0xaf7102c00fa227a4),
            wide(0x0, 0x84de),
            wide(0x82c3fe16673, 0xaf7102c00fa227a4)
        ),
        row(
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0x1, 0x3),
            wide(0x0, 0xfffffffffffffffd),
            wide(0x0, 0x8),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xffffffffffffffff)
        ),
        row(
            wide(0xffffffffffffffff, 0xffffffffffffffff),
            wide(0x1, 0xffffffffffffffff),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x7fffffffffffffff),
            wide(0x0, 0x0),
            wide(0xffffffffffffffff, 0xffffffffffffffff)
        ),
        row(
            wide(0x8000000000000000, 0x0),
            wide(0x0, 0xffffffffffffffff),
            wide(0x0, 0x8000000000000000),
            wide(0x0, 0x8000000000000000),
            wide(0xffffffffffffffff, 0x8000000000000000),
            wide(0xffffffffffffffff, 0x8000000000000000)
        )
    ]
    for &each in rows {
        testing.expect(t, each.a / each.b == each.quotient && each.a % each.b == each.left, "unsigned")
        a :: bit_cast[i128](each.a)
        b :: bit_cast[i128](each.b)
        quotient :: bit_cast[i128](each.signed_quotient)
        left :: bit_cast[i128](each.signed_left)
        testing.expect(t, a / b == quotient && a % b == left, "signed")
        floored :: if left != 0 && (left < 0) != (b < 0) { left + b } else { left }
        testing.expect(t, a %% b == floored, "floored")
    }
    return .Ok
}

/** An integer and the bits of the floats nearest it. */
Nearest :: struct {
    number : u128,
    double : u64,
    single : u32,
    half   : u16,
}

nearest :: fn(number : u128, double : u64, single : u32, half : u16) -> Nearest {
    return Nearest.{number = number, double = double, single = single, half = half}
}

converts_to_floats #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    rows :: Nearest.[
        nearest(wide(0x0, 0x0), 0x0, 0x0, 0x0),
        nearest(wide(0x0, 0x1), 0x3ff0000000000000, 0x3f800000, 0x3c00),
        nearest(wide(0x0, 0x2), 0x4000000000000000, 0x40000000, 0x4000),
        nearest(wide(0x0, 0x3), 0x4008000000000000, 0x40400000, 0x4200),
        nearest(wide(0x0, 0x7), 0x401c000000000000, 0x40e00000, 0x4700),
        nearest(wide(0x0, 0xa), 0x4024000000000000, 0x41200000, 0x4900),
        nearest(wide(0x0, 0xffffffff), 0x41efffffffe00000, 0x4f800000, 0x7c00),
        nearest(wide(0x0, 0x100000000), 0x41f0000000000000, 0x4f800000, 0x7c00),
        nearest(wide(0x0, 0x8000000000000000), 0x43e0000000000000, 0x5f000000, 0x7c00),
        nearest(wide(0x0, 0xffffffffffffffff), 0x43f0000000000000, 0x5f800000, 0x7c00),
        nearest(wide(0x1, 0x0), 0x43f0000000000000, 0x5f800000, 0x7c00),
        nearest(wide(0x1, 0x1), 0x43f0000000000000, 0x5f800000, 0x7c00),
        nearest(wide(0x0, 0x8ac7230489e80000), 0x43e158e460913d00, 0x5f0ac723, 0x7c00),
        nearest(wide(0x5, 0x6bc75e2d63100000), 0x4415af1d78b58c40, 0x60ad78ec, 0x7c00),
        nearest(wide(0xffffffff, 0xffffffffffffffff), 0x45f0000000000000, 0x6f800000, 0x7c00),
        nearest(wide(0x100000000, 0x0), 0x45f0000000000000, 0x6f800000, 0x7c00),
        nearest(wide(0x8000000000000000, 0x0), 0x47e0000000000000, 0x7f000000, 0x7c00),
        nearest(wide(0x7fffffffffffffff, 0xffffffffffffffff), 0x47e0000000000000, 0x7f000000, 0x7c00),
        nearest(wide(0xffffffffffffffff, 0xffffffffffffffff), 0x47f0000000000000, 0x7f800000, 0x7c00),
        nearest(wide(0xffffffffffffffff, 0xfffffffffffffffe), 0x47f0000000000000, 0x7f800000, 0x7c00),
        nearest(wide(0x4b3b4ca85a86c47a, 0x98a224000000000), 0x47d2ced32a16a1b1, 0x7e967699, 0x7c00),
        nearest(wide(0x8000000000000000, 0x1), 0x47e0000000000000, 0x7f000000, 0x7c00),
        nearest(wide(0xffffffff, 0xffffffff), 0x45efffffffe00000, 0x6f800000, 0x7c00),
        nearest(wide(0xffffffff, 0x1), 0x45efffffffe00000, 0x6f800000, 0x7c00),
        nearest(wide(0x0, 0x0), 0x0, 0x0, 0x0),
        nearest(wide(0x0, 0x168fd33f7b63fa55), 0x43b68fd33f7b63fa, 0x5db47e9a, 0x7c00),
        nearest(wide(0x1b996de, 0x76d527c164892834), 0x457b996de76d527c, 0x6bdccb6f, 0x7c00),
        nearest(wide(0x0, 0xd25b646ec672e), 0x432a4b6c8dd8ce5c, 0x59525b64, 0x7c00),
        nearest(wide(0x0, 0x8ffb94da0411b), 0x4321ff729b408236, 0x590ffb95, 0x7c00),
        nearest(wide(0xc905c4e, 0xc046c9a3c3baa2d9), 0x45a920b89d808d93, 0x6d4905c5, 0x7c00),
        nearest(wide(0x0, 0x16836a0c5ddcc373), 0x43b6836a0c5ddcc3, 0x5db41b50, 0x7c00),
        nearest(wide(0x0, 0xfb7fea77d071784b), 0x43ef6ffd4efa0e2f, 0x5f7b7fea, 0x7c00),
        nearest(wide(0x0, 0x9e3f), 0x40e3c7e000000000, 0x471e3f00, 0x78f2),
        nearest(wide(0x124820a1249f3275, 0x59636f39669e96c1), 0x47b24820a1249f32, 0x7d924105, 0x7c00),
        nearest(wide(0x0, 0x186bb0d17d780bce), 0x43b86bb0d17d780c, 0x5dc35d87, 0x7c00),
        nearest(wide(0x0, 0x60), 0x4058000000000000, 0x42c00000, 0x5600),
        nearest(wide(0x0, 0x19465a136e7), 0x4279465a136e7000, 0x53ca32d1, 0x7c00),
        nearest(wide(0x66, 0xebbe68dfe6724e9b), 0x4459baef9a37f99d, 0x62cdd77d, 0x7c00),
        nearest(wide(0x3c2db, 0xaed2c4517a26871b), 0x450e16dd7696228c, 0x6870b6ec, 0x7c00),
        nearest(wide(0x0, 0xcce517), 0x41699ca2e0000000, 0x4b4ce517, 0x7c00),
        nearest(wide(0x0, 0x58265605e111c), 0x4316099581784470, 0x58b04cac, 0x7c00),
        nearest(wide(0x0, 0x0), 0x0, 0x0, 0x0),
        nearest(wide(0x0, 0x639bd031f745), 0x42d8e6f40c7dd140, 0x56c737a0, 0x7c00),
        nearest(wide(0x0, 0x14), 0x4034000000000000, 0x41a00000, 0x4d00),
        nearest(wide(0x0, 0x4e), 0x4053800000000000, 0x429c0000, 0x54e0),
        nearest(wide(0x804d, 0x6201972e837aba66), 0x44e009ac4032e5d0, 0x67004d62, 0x7c00),
        nearest(wide(0x198aee5b0cbd8f5, 0xb40e8be18bb00bef), 0x47798aee5b0cbd8f, 0x7bcc5773, 0x7c00),
        nearest(wide(0x94524d0c67505, 0xc9a11a07fb7dbd41), 0x47228a49a18cea0c, 0x7914524d, 0x7c00),
        nearest(wide(0x0, 0x8966), 0x40e12cc000000000, 0x47096600, 0x784b),
        nearest(wide(0x40, 0x60000), 0x4450000000000002, 0x62800000, 0x7c00),
        nearest(wide(0x40, 0x60001), 0x4450000000000002, 0x62800000, 0x7c00),
        nearest(wide(0x40, 0x20000), 0x4450000000000000, 0x62800000, 0x7c00),
        nearest(wide(0x40, 0x1ffff), 0x4450000000000000, 0x62800000, 0x7c00),
        nearest(wide(0x1000000000, 0x1800000000000), 0x4630000000000002, 0x71800000, 0x7c00),
        nearest(wide(0x1000000000, 0x1800000000001), 0x4630000000000002, 0x71800000, 0x7c00),
        nearest(wide(0x1000000000, 0x800000000000), 0x4630000000000000, 0x71800000, 0x7c00),
        nearest(wide(0x1000000000, 0x7fffffffffff), 0x4630000000000000, 0x71800000, 0x7c00),
        nearest(wide(0x8000000000000c00, 0x0), 0x47e0000000000002, 0x7f000000, 0x7c00),
        nearest(wide(0x8000000000000c00, 0x1), 0x47e0000000000002, 0x7f000000, 0x7c00),
        nearest(wide(0x8000000000000400, 0x0), 0x47e0000000000000, 0x7f000000, 0x7c00),
        nearest(wide(0x80000000000003ff, 0xffffffffffffffff), 0x47e0000000000000, 0x7f000000, 0x7c00),
        nearest(wide(0x40, 0xc00000000000), 0x4450000030000000, 0x62800002, 0x7c00),
        nearest(wide(0x40, 0xc00000000001), 0x4450000030000000, 0x62800002, 0x7c00),
        nearest(wide(0x40, 0x400000000000), 0x4450000010000000, 0x62800000, 0x7c00),
        nearest(wide(0x40, 0x3fffffffffff), 0x4450000010000000, 0x62800000, 0x7c00),
        nearest(wide(0x1000003000, 0x0), 0x4630000030000000, 0x71800002, 0x7c00),
        nearest(wide(0x1000003000, 0x1), 0x4630000030000000, 0x71800002, 0x7c00),
        nearest(wide(0x1000001000, 0x0), 0x4630000010000000, 0x71800000, 0x7c00),
        nearest(wide(0x1000000fff, 0xffffffffffffffff), 0x4630000010000000, 0x71800000, 0x7c00),
        nearest(wide(0x8000018000000000, 0x0), 0x47e0000030000000, 0x7f000002, 0x7c00),
        nearest(wide(0x8000018000000000, 0x1), 0x47e0000030000000, 0x7f000002, 0x7c00),
        nearest(wide(0x8000008000000000, 0x0), 0x47e0000010000000, 0x7f000000, 0x7c00),
        nearest(wide(0x8000007fffffffff, 0xffffffffffffffff), 0x47e0000010000000, 0x7f000000, 0x7c00),
        nearest(wide(0xffffff7fffffffff, 0xffffffffffffffff), 0x47effffff0000000, 0x7f7fffff, 0x7c00),
        nearest(wide(0xffffff7fffffffff, 0xffffffffffffffff), 0x47effffff0000000, 0x7f7fffff, 0x7c00),
        nearest(wide(0xffffff8000000000, 0x0), 0x47effffff0000000, 0x7f800000, 0x7c00),
        nearest(wide(0x0, 0xffef), 0x40effde000000000, 0x477fef00, 0x7bff),
        nearest(wide(0x0, 0xfff0), 0x40effe0000000000, 0x477ff000, 0x7c00),
        nearest(wide(0x0, 0xffe0), 0x40effc0000000000, 0x477fe000, 0x7bff),
        nearest(wide(0x0, 0x801), 0x40a0020000000000, 0x45001000, 0x6800),
        nearest(wide(0x0, 0x803), 0x40a0060000000000, 0x45003000, 0x6802)
    ]
    for &each in rows {
        testing.expect_eq(t, bit_cast[u64](cast[f64](each.number)), each.double, "an f64")
        testing.expect_eq(t, bit_cast[u32](cast[f32](each.number)), each.single, "an f32")
        testing.expect_eq(t, bit_cast[u16](cast[f16](each.number)), each.half, "an f16")
        if each.number >> 127 == 0 && each.number != 0 {
            negative :: 0 - bit_cast[i128](each.number)
            testing.expect(t, cast[f64](negative) == -bit_cast[f64](each.double), "an f64 below 0")
            testing.expect(t, cast[f32](negative) == -bit_cast[f32](each.single), "an f32 below 0")
            testing.expect(t, cast[f16](negative) == -bit_cast[f16](each.half), "an f16 below 0")
        }
        // Back: exactly what the f64 is, but for one past the largest
        back :: cast[u128](bit_cast[f64](each.double))
        testing.expect(t, back == ~cast[u128](0) || bit_cast[u64](cast[f64](back)) == each.double, "and back")
    }
    return .Ok
}

saturates #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    most :: ~cast[u128](0)
    signed_most :: bit_cast[i128](most >> 1)
    zero := 0.0
    infinity :: 1.0 / zero
    nan :: zero / zero
    power := 1.0
    for i in 0..<127 {
        power *= 2.0
    }
    testing.expect(t, cast[u128](infinity) == most && cast[u128](power * 2.0) == most, "the most a u128 is")
    testing.expect(t, cast[u128](power) == cast[u128](1) << 127, "2^127")
    testing.expect(t, cast[u128](-1.0 - zero) == 0 && cast[u128](nan) == 0 && cast[u128](0.99 + zero) == 0, "0")
    testing.expect(t, cast[i128](infinity) == signed_most && cast[i128](power) == signed_most, "the most an i128 is")
    testing.expect(t, cast[i128](-infinity) == -signed_most - 1 && cast[i128](-power) == -signed_most - 1, "the least")
    testing.expect(t, cast[i128](nan) == 0, "a NaN")
    testing.expect(t, cast[i128](-2.75 - zero) == -2 && cast[i128](cast[f32](3.5 + zero)) == 3, "toward 0")
    testing.expect(t, cast[u128](cast[f16](1000.0 + zero)) == 1000, "an f16")
    return .Ok
}

/** Text a value's written as. */
expect_text :: fn(t : ptr[mut testing.T], text : string, wanted : string, location := #caller_location) {
    defer strings.free_string(text)
    testing.expect_eq(t, text, wanted, "its text", location)
}

writes_as_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    most := ~cast[u128](0)
    least := bit_cast[i128](cast[u128](1) << 127)
    million := cast[u128](1_000_000)
    ten := cast[u128](10_000_000_000) * 10_000_000_000
    expect_text(t, strings.format("%", most) or_else "", "340282366920938463463374607431768211455")
    expect_text(t, strings.format("%", least) or_else "", "-170141183460469231731687303715884105728")
    expect_text(t, strings.format("% %", million, cast[i128](-5)) or_else "", "1000000 -5")
    expect_text(t, strings.format("%", ten) or_else "", "100000000000000000000")
    expect_text(t, strings.format("%{x}", most) or_else "", "ffffffffffffffffffffffffffffffff")
    expect_text(t, strings.format("%{>24}", ten) or_else "", "   100000000000000000000")
    buffer := runtime.output_buffer(.OUTPUT)
    buffer.capture = true
    runtime.output_value(&buffer, most)
    text :: if buffer.count > 0 && buffer.count < 100 { string_of(&buffer.bytes[0], buffer.count) } else { "" }
    testing.expect_eq(t, text, "340282366920938463463374607431768211455", "what's printed")
    return .Ok
}

LEAST : i128 : -5
MOST  : u128 : ~cast[u128](0)
BIG   : u128 : 0xffff_ffff_ffff_ffff
TENTH : u128 : (cast[u128](1) << 100) / 10
LEFT  : i128 : (cast[i128](1) << 100) % 7
Defaults :: struct {
    a : i128 = -5,
    b : u128 = 0xffff_ffff_ffff_ffff,
    d : i128 = LEAST,
    c : i128 = 0 - 6,
}
with_default :: fn(a : i128 = -5) -> i128 {
    return a
}
top_half :: fn(v : i128) -> i64 {
    return cast[i64](v >> 64)
}
makes_constants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    x := cast[i128](1)
    x = -5
    h := Defaults.{}
    y : i128 = -7
    testing.expect_eq(t, top_half(LEAST), -1, "a constant")
    testing.expect_eq(t, top_half(x), -1, "assigned")
    testing.expect_eq(t, top_half(y), -1, "a variable")
    testing.expect_eq(t, top_half(h.a), -1, "a member's default")
    testing.expect_eq(t, top_half(h.c), -1, "a worked out default")
    testing.expect(t, h.d == -5, "a constant as a default")
    testing.expect_eq(t, top_half(with_default()), -1, "a parameter's default")
    testing.expect_eq(t, top_half(with_default(-9)), -1, "an argument")
    testing.expect(t, x == -5 && x < 0 && x > -6 && x - -5 == 0, "in expressions")
    testing.expect_eq(t, cast[u64](h.b >> 64), 0, "a u64's largest")
    testing.expect_eq(t, cast[u64](BIG >> 64), 0, "a constant u64's largest")
    testing.expect_eq(t, cast[u64](MOST >> 64), 0xffff_ffff_ffff_ffff, "every bit")
    testing.expect(t, TENTH * 10 + 6 == cast[u128](1) << 100, "a constant divided")
    testing.expect(t, LEFT == 2, "a constant's remainder")
    m := y
    testing.expect_eq(t, top_half(-m), 0, "negated")
    return .Ok
}
