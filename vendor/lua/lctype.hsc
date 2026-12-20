package lua

/*
 * lctype.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * 'ctype' functions for Lua
 */

/** Whether all of lctype.c is ported. */
LCTYPE_PORTED :: false

// lctype.h's constants
ALPHABIT  :: 0
DIGITBIT  :: 1
PRINTBIT  :: 2
SPACEBIT  :: 3
XDIGITBIT :: 4

/*
 * lctype.h's macros, to port as functions or constants (README, Names):
 *
 * #define LUA_USE_CTYPE 0  (defined more than once, under #if)
 * #define MASK(B) (1 << (B))
 * #define testprop(c,p) (luai_ctype_[(c)+1] & (p))
 * #define lislalpha(c) testprop(c, MASK(ALPHABIT))  (defined more than once, under #if)
 * #define lislalnum(c) testprop(c, (MASK(ALPHABIT) | MASK(DIGITBIT)))  (defined more than once, under #if)
 * #define lisdigit(c) testprop(c, MASK(DIGITBIT))  (defined more than once, under #if)
 * #define lisspace(c) testprop(c, MASK(SPACEBIT))  (defined more than once, under #if)
 * #define lisprint(c) testprop(c, MASK(PRINTBIT))  (defined more than once, under #if)
 * #define lisxdigit(c) testprop(c, MASK(XDIGITBIT))  (defined more than once, under #if)
 * #define ltolower(c) \
 *   check_exp(('A' <= (c) && (c) <= 'Z') || (c) == ((c) | ('A' ^ 'a')),  \
 *             (c) | ('A' ^ 'a'))  (defined more than once, under #if)
 */

/*
 * Upstream's luai_ctype_, to port as a constant (README, Writing the Code):
 *
 * LUAI_DDEF const lu_byte luai_ctype_[UCHAR_MAX + 2] = {
 *   0x00,  / * EOZ * /
 *   0x00,  0x00,  0x00,  0x00,  0x00,  0x00,  0x00,  0x00,	/ * 0. * /
 *   0x00,  0x08,  0x08,  0x08,  0x08,  0x08,  0x00,  0x00,
 *   0x00,  0x00,  0x00,  0x00,  0x00,  0x00,  0x00,  0x00,	/ * 1. * /
 *   0x00,  0x00,  0x00,  0x00,  0x00,  0x00,  0x00,  0x00,
 *   0x0c,  0x04,  0x04,  0x04,  0x04,  0x04,  0x04,  0x04,	/ * 2. * /
 *   0x04,  0x04,  0x04,  0x04,  0x04,  0x04,  0x04,  0x04,
 *   0x16,  0x16,  0x16,  0x16,  0x16,  0x16,  0x16,  0x16,	/ * 3. * /
 *   0x16,  0x16,  0x04,  0x04,  0x04,  0x04,  0x04,  0x04,
 *   0x04,  0x15,  0x15,  0x15,  0x15,  0x15,  0x15,  0x05,	/ * 4. * /
 *   0x05,  0x05,  0x05,  0x05,  0x05,  0x05,  0x05,  0x05,
 *   0x05,  0x05,  0x05,  0x05,  0x05,  0x05,  0x05,  0x05,	/ * 5. * /
 *   0x05,  0x05,  0x05,  0x04,  0x04,  0x04,  0x04,  0x05,
 *   0x04,  0x15,  0x15,  0x15,  0x15,  0x15,  0x15,  0x05,	/ * 6. * /
 *   0x05,  0x05,  0x05,  0x05,  0x05,  0x05,  0x05,  0x05,
 *   0x05,  0x05,  0x05,  0x05,  0x05,  0x05,  0x05,  0x05,	/ * 7. * /
 *   0x05,  0x05,  0x05,  0x04,  0x04,  0x04,  0x04,  0x00,
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,	/ * 8. * /
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,	/ * 9. * /
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,	/ * a. * /
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,	/ * b. * /
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,
 *   0x00,  0x00,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,	/ * c. * /
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,	/ * d. * /
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,	/ * e. * /
 *   NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,  NONA,
 *   NONA,  NONA,  NONA,  NONA,  NONA,  0x00,  0x00,  0x00,	/ * f. * /
 *   0x00,  0x00,  0x00,  0x00,  0x00,  0x00,  0x00,  0x00
 * };
 */
