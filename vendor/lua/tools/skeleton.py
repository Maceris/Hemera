"""
Writes the port's skeleton from upstream's C: every function as a stub, every type, every simple constant.

It reads clang's JSON AST of each upstream .c file (made with `clang -std=c99 -DLUA_USE_JUMPTABLE=0 -Xclang
-ast-dump=json -fsyntax-only <file>.c > <ast folder>/<file>.json`), so types, signatures and calls are upstream's after
the preprocessor. For each .c file it writes a .hsc of the same name: the types and simple constants of its header and
of the file itself, upstream's tables and function-like macros as comments to port, and each function with upstream's
comment above it and `not_ported(...)` as its body. Types of lobject.h, lstate.h and llimits.h go in types.hsc.

Which functions can raise is worked out over the call graph: luaD_throw raises; so does a function calling one that
raises, or calling through a function value of a type that can (a lua_CFunction, a hook, a reader...), but not through
lua_Alloc or lua_WarnFunction; luaD_rawrunprotected catches. A function that can raise returns Result[T, Thrown], one
upstream marks noreturn returns Thrown, and one whose address is taken as a lua_CFunction (or another raising function
type) has that type's signature whatever its body does (README, Errors and Yields).

Usage: python -I skeleton.py <upstream src folder> <ast folder> <output folder> [--force]
Existing .hsc files are left alone unless --force is given, so it never overwrites ported work. A report of what it
couldn't decide goes to <output folder>/tools/skeleton_report.txt.
"""
import json
import os
import re
import sys
from collections import defaultdict

CORE = """lapi lcode lctype ldebug ldo ldump lfunc lgc llex lmem lobject lopcodes lparser lstate lstring ltable ltm lundump
lvm lzio lauxlib lbaselib lcorolib ldblib lmathlib loadlib lstrlib ltablib lutf8lib linit""".split()
OS_LIB = ["loslib", "liolib"]

# Which .hsc a header's types and constants go to
HEADER_HOME = {
    "lobject.h": "types", "lstate.h": "types", "llimits.h": "types", "luaconf.h": "luaconf", "lua.h": "lapi",
    "lapi.h": "lapi", "lauxlib.h": "lauxlib", "lualib.h": "linit", "lcode.h": "lcode", "lctype.h": "lctype",
    "ldebug.h": "ldebug", "ldo.h": "ldo", "lfunc.h": "lfunc", "lgc.h": "lgc", "llex.h": "llex", "lmem.h": "lmem",
    "lopcodes.h": "lopcodes", "lopnames.h": "lopcodes", "lparser.h": "lparser", "lstring.h": "lstring",
    "ltable.h": "ltable", "ltm.h": "ltm", "lundump.h": "lundump", "lvm.h": "lvm", "lzio.h": "lzio",
    "ljumptab.h": None,
}

# Function value types that can raise, and the signature a function must have to be one
RAISING_FUNCTION_TYPES = {
    "lua_CFunction": "int (lua_State *)",
    "lua_KFunction": "int (lua_State *, int, lua_KContext)",
    "Pfunc": "void (lua_State *, void *)",
    "lua_Hook": "void (lua_State *, lua_Debug *)",
    "lua_Reader": "const char *(lua_State *, void *, size_t *)",
    "lua_Writer": "int (lua_State *, const void *, size_t, void *)",
}
QUIET_FUNCTION_TYPES = {"lua_Alloc", "lua_WarnFunction"}
# The same, as clang writes a call's callee once the typedef is looked through
QUIET_SIGNATURES = {"void *(void *, void *, size_t, size_t)", "void (void *, const char *, int)"}
CATCHERS = {"luaD_rawrunprotected"}

# Upstream's parameter names for its function types, which clang's type strings leave out (lua.h, ldo.h)
FUNCTION_TYPE_PARAMETERS = {
    "lua_CFunction": ["L"], "lua_KFunction": ["L", "status", "ctx"], "lua_Reader": ["L", "ud", "sz"],
    "lua_Writer": ["L", "p", "sz", "ud"], "lua_Alloc": ["ud", "ptr_", "osize", "nsize"],
    "lua_WarnFunction": ["ud", "msg", "tocont"], "lua_Hook": ["L", "ar"], "Pfunc": ["L", "ud"],
}

HEMERA_KEYWORDS = set("""auto_cast bit_cast break case cast compute continue defer distinct else enum false fn for give if
is_error is_none is_ok is_some loop match mut null or_break or_continue or_else or_return push_context return struct
switch true union using void while with type ptr any string int uint float bool rawptr usize isize""".split())

SCALARS = {
    "void": "void", "int": "i32", "unsigned int": "u32", "unsigned": "u32", "short": "i16", "unsigned short": "u16",
    "char": "u8", "signed char": "i8", "unsigned char": "u8", "long": "i32", "unsigned long": "u32",
    "long long": "i64", "unsigned long long": "u64", "double": "f64", "float": "f32", "size_t": "usize",
    "ptrdiff_t": "int", "_Bool": "bool", "va_list": "any[]", "lua_Integer": "lua_Integer",
}

# C library types upstream uses, until their files are ported over std (README, Types)
C_LIBRARY = {
    "long double": "f64", "FILE": "u8", "struct tm": "u8", "jmp_buf": "u8", "sig_atomic_t": "i32", "time_t": "i64",
}

report = []


def note(text):
    report.append(text)


# -------------------------------------------------------------------------------------------------
# Walking the AST with each node's file

def walk_with_files(root):
    """
    Yields (node, file, depth) for every node in document order, file being where the node's location is. clang
    writes a location's file only when it changes from the last one written, so the walk keeps the last one seen.
    """
    state = {"file": None}

    def take_loc(loc):
        if not isinstance(loc, dict):
            return
        for key in ("spellingLoc", "expansionLoc"):
            if key in loc:
                take_loc(loc[key])
        if "file" in loc:
            state["file"] = loc["file"]

    def visit(node, depth):
        take_loc(node.get("loc"))
        file_here = state["file"]
        rng = node.get("range")
        if isinstance(rng, dict):
            take_loc(rng.get("begin"))
            take_loc(rng.get("end"))
        yield node, file_here, depth
        for child in node.get("inner", []):
            yield from visit(child, depth + 1)

    take_loc(root.get("loc"))
    for child in root.get("inner", []):
        yield from visit(child, 1)


def home_of(where):
    """The output file's stem for a declaration in a header or a .c file, or None for one not ported."""
    if where is None:
        return None
    if where.endswith(".c"):
        return where[:-2]
    return HEADER_HOME.get(where)


def prefix_of(home):
    return "lua." if home in OS_LIB else ""


def base_name(path):
    return os.path.basename(path.replace("\\", "/")) if path else None


# -------------------------------------------------------------------------------------------------
# Collecting

class Function:
    def __init__(self, name, c_file, qual_type, params, variadic, static, line):
        self.name = name
        self.c_file = c_file
        self.qual_type = qual_type
        self.params = params
        self.variadic = variadic
        self.static = static
        self.line = line
        self.calls = set()
        self.indirect = set()
        self.raises = False
        self.reason = ""
        self.forced_type = None


functions = {}  # (c_file, name) -> Function
by_name = defaultdict(list)
records = {}  # record name -> (file, node)
typedefs = {}  # typedef name -> (file, node)
enums = {}  # (file, first member) -> (file, node)
address_taken = defaultdict(set)  # function name -> how it was taken
tables = defaultdict(list)  # c_file -> [(name, line)]


def returns_of(qual_type):
    depth = 0
    for i, ch in enumerate(qual_type):
        if ch == "(" and depth == 0:
            return qual_type[:i].strip()
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
    return qual_type


def signature_of(qual_type):
    return qual_type.replace(" __attribute__((noreturn))", "").strip()


def collect_calls(function, body):
    stack = [body]
    while stack:
        node = stack.pop()
        kind = node.get("kind")
        inner = node.get("inner", [])
        if kind == "CallExpr" and inner:
            callee = inner[0]
            while callee.get("kind") in ("ImplicitCastExpr", "ParenExpr") and callee.get("inner"):
                callee = callee["inner"][0]
            decl = callee.get("referencedDecl", {}) if callee.get("kind") == "DeclRefExpr" else {}
            if decl.get("kind") == "FunctionDecl":
                function.calls.add(decl["name"])
            else:
                function.indirect.add(callee.get("type", {}).get("qualType", "?"))
                # The callee's own subexpressions (a member access, an index) may hold calls too
                stack.extend(callee.get("inner", []))
            stack.extend(inner[1:])
            continue
        if kind == "DeclRefExpr" and node.get("referencedDecl", {}).get("kind") == "FunctionDecl":
            # A function named, not called: its address is taken
            address_taken[node["referencedDecl"]["name"]].add(node.get("type", {}).get("qualType", ""))
        stack.extend(inner)


def collect_address_uses(node):
    """Function names used as values outside function bodies, as in luaL_Reg tables."""
    stack = [node]
    while stack:
        n = stack.pop()
        if n.get("kind") == "DeclRefExpr" and n.get("referencedDecl", {}).get("kind") == "FunctionDecl":
            address_taken[n["referencedDecl"]["name"]].add("table")
        stack.extend(n.get("inner", []))


anonymous = {}  # (c stem, node id) -> (file, node), records and enums with no name of their own
enum_typedef_names = {}  # (file, first member) -> the typedef's name for an enum with none of its own


def referenced_decl_id(node):
    """The id of the record or enum a typedef names, found in its type's description."""
    stack = list(node.get("inner", []))
    while stack:
        n = stack.pop()
        if isinstance(n.get("decl"), dict) and n["decl"].get("id"):
            return n["decl"]["id"]
        stack.extend(n.get("inner", []))
    return None


def collect(ast_path, c_stem):
    data = json.load(open(ast_path, encoding="utf-8"))
    c_file = c_stem + ".c"
    for node, file, depth in walk_with_files(data):
        # Only top-level declarations: their parent is the translation unit
        if depth != 1:
            continue
        where = base_name(file)
        kind = node.get("kind")
        if where is None or not (where.endswith(".h") and where in HEADER_HOME or where == c_file):
            continue
        name = node.get("name")
        if kind == "FunctionDecl":
            body = next((c for c in node.get("inner", []) if c.get("kind") == "CompoundStmt"), None)
            if body is None:
                continue
            params = [(p.get("name", "arg%d" % i), p["type"]) for i, p in enumerate(node.get("inner", []))
                      if p.get("kind") == "ParmVarDecl"]
            if (where, name) in functions:
                continue
            fn = Function(name, where, node["type"]["qualType"], params, node.get("variadic", False),
                          node.get("storageClass") == "static", node.get("loc", {}).get("line"))
            collect_calls(fn, body)
            functions[(where, name)] = fn
            by_name[name].append(fn)
        elif kind == "RecordDecl" and node.get("completeDefinition") and name:
            records.setdefault(name, (where, node))
        elif kind in ("RecordDecl", "EnumDecl") and not name and node.get("id"):
            # typedef struct { ... } Name;: named by the typedef that follows, in this same file
            anonymous[(c_stem, node["id"])] = (where, node)
        if kind == "TypedefDecl":
            typedefs.setdefault(name, (where, node))
            target = referenced_decl_id(node)
            if target and (c_stem, target) in anonymous and name not in records:
                record_where, record_node = anonymous[(c_stem, target)]
                if record_node.get("kind") == "RecordDecl":
                    records[name] = (record_where, record_node)
                else:
                    first = next((c.get("name") for c in record_node.get("inner", [])
                                  if c.get("kind") == "EnumConstantDecl"), "")
                    enum_typedef_names.setdefault((record_where, first), name)
        elif kind == "EnumDecl":
            # Keyed by where it is and its first member: each file that includes the header has its own copy
            first = next((c.get("name") for c in node.get("inner", []) if c.get("kind") == "EnumConstantDecl"), "")
            enums.setdefault((where, first), (where, node))
        elif kind == "VarDecl" and where == c_file:
            collect_address_uses(node)
            tables[where].append((name, node.get("loc", {}).get("line")))


# -------------------------------------------------------------------------------------------------
# Raising

def work_out_raising():
    for fn in functions.values():
        sig = signature_of(fn.qual_type)
        for type_name, wanted in RAISING_FUNCTION_TYPES.items():
            if sig == wanted and fn.name in address_taken:
                fn.forced_type = type_name
        if fn.name == "luaD_throw":
            fn.raises = True
        if fn.name in CATCHERS:
            continue
        for t in fn.indirect:
            bare = t.replace("const ", "").strip()
            if bare in QUIET_FUNCTION_TYPES or t.strip() in QUIET_SIGNATURES:
                continue
            if bare not in RAISING_FUNCTION_TYPES and t.strip() not in RAISING_FUNCTION_TYPES.values():
                note("%s: indirect call through %s counted as raising" % (fn.name, t))
            fn.raises = True
            fn.reason = fn.reason or "calls through %s" % t
        if fn.forced_type:
            fn.raises = True
            fn.reason = fn.reason or "is a %s" % fn.forced_type
    changed = True
    while changed:
        changed = False
        for fn in functions.values():
            if fn.raises or fn.name in CATCHERS:
                continue
            for callee in sorted(fn.calls):
                if any(c.raises and c.name not in CATCHERS for c in by_name.get(callee, [])):
                    fn.raises = True
                    fn.reason = "calls %s" % callee
                    changed = True
                    break


# -------------------------------------------------------------------------------------------------
# Types

struct_names = {}  # "struct X" -> Hemera name
lua_type_names = set()
os_type_names = set()


def hemera_name(name):
    return name + "_" if name in HEMERA_KEYWORDS else name


def map_type(type_info, place, prefix=""):
    """A C type, as clang writes it, in Hemera; place is param, field, pointee or return."""
    qual = type_info["qualType"] if isinstance(type_info, dict) else type_info
    qual = qual.replace("__attribute__((noreturn))", "").strip()
    return map_qual(qual, place, prefix)


def map_qual(qual, place, prefix):
    qual = qual.strip().replace("volatile ", "")
    # A const on the pointer itself (char *const) changes nothing here
    if qual.endswith("*const"):
        qual = qual[:-5].strip()
    # A const before a type that isn't a pointer: the value is copied, so it's dropped
    if qual.startswith("const ") and not qual.endswith("*"):
        qual = qual[6:].strip()
    array = re.match(r"^(.*)\[(\d*)\]$", qual)
    if array:
        element = map_qual(array.group(1), "field", prefix)
        if array.group(2) == "":
            return element + "[]"
        if element.endswith("?"):
            element = "Optional[%s]" % element[:-1]
        return "%s[%s]" % (element, array.group(2))
    if qual.endswith("*") and "(*)" not in qual:
        pointee = qual[:-1].strip()
        if pointee.endswith("*"):
            # A pointer to a pointer (const char **): written through, to the inner pointer's own type
            inner = map_qual(pointee, "pointee", prefix)
            result = "ptr[mut (%s)]" % inner if inner.endswith("[]") else "ptr[mut %s]" % inner
            return result + "?" if place == "field" else result
        pointee_const = pointee.startswith("const ")
        bare = pointee[6:].strip() if pointee_const else pointee
        if bare == "char":
            return "string" if pointee_const else "mut u8[]"
        if bare == "void":
            return "rawptr"
        inner = map_qual(bare, "pointee", prefix)
        result = "ptr[%s]" % inner if pointee_const else "ptr[mut %s]" % inner
        return result + "?" if place == "field" else result
    if "(*)" in qual:
        note("function pointer written out: %s" % qual)
        return "rawptr"
    if qual in C_LIBRARY:
        note("C library type %s written as %s, to replace when its file is ported" % (qual, C_LIBRARY[qual]))
        return C_LIBRARY[qual]
    if qual.startswith("struct ") or qual.startswith("union "):
        tag = qual.split(" ", 1)[1]
        name = struct_names.get(qual, tag)
        return prefix + name if name in lua_type_names else name
    if qual.startswith("enum "):
        return map_qual(qual[5:], place, prefix)
    if qual in SCALARS:
        return SCALARS[qual]
    if qual in os_type_names:
        return qual
    if qual in lua_type_names:
        return prefix + qual
    note("type kept as written: %s" % qual)
    return qual


def result_type(fn, prefix=""):
    ret = returns_of(fn.qual_type)
    if "noreturn" in fn.qual_type:
        return prefix + "Thrown"
    mapped = map_qual(ret, "return", prefix)
    if fn.raises:
        return "Result[%s, %sThrown]" % (mapped, prefix)
    return mapped


# -------------------------------------------------------------------------------------------------
# Upstream's text: comments above functions, tables, macros

sources = {}


def source_lines(src_dir, file):
    if file not in sources:
        with open(os.path.join(src_dir, file), encoding="latin-1") as f:
            sources[file] = f.read().split("\n")
    return sources[file]


def comment_above(src_dir, file, line):
    """Upstream's comment right above a definition (its first line), or None."""
    lines = source_lines(src_dir, file)
    i = line - 2  # the line before the definition, 0-based
    # The return type may be on the line before the name
    if i >= 0 and lines[i].strip() and not lines[i].strip().endswith("*/") and not lines[i].strip().startswith("/*"):
        i -= 1
    if i < 0 or not lines[i].strip().endswith("*/"):
        return None
    end = i
    while i >= 0 and "/*" not in lines[i]:
        i -= 1
    if i < 0:
        return None
    text = "\n".join(lines[i:end + 1])
    return text if "*/" in text else None


def typedef_name_after_enum(src_dir, file, first_member):
    """The name a `typedef enum { first_member, ... } Name;` gives its enum, or "" if it isn't one."""
    lines = source_lines(src_dir, file)
    for i, line in enumerate(lines):
        if re.search(r"\b%s\b" % re.escape(first_member), line) and any(
                "enum" in l for l in lines[max(0, i - 3):i + 1]):
            for later in lines[i:i + 200]:
                m = re.match(r"^\s*}\s*(\w+)\s*;", later)
                if m:
                    return m.group(1)
            return ""
    return ""


def table_text(src_dir, file, line):
    lines = source_lines(src_dir, file)
    i = line - 1
    out = []
    depth = 0
    while i < len(lines):
        out.append(lines[i])
        depth += lines[i].count("{") - lines[i].count("}")
        if ";" in lines[i] and depth <= 0:
            break
        i += 1
    return "\n".join(out)


def macros_of(src_dir, header):
    """[name, params or None, text, conditional] for each #define in a header, first definition kept."""
    lines = source_lines(src_dir, header)
    seen = {}
    i = 0
    while i < len(lines):
        line = lines[i]
        m = re.match(r"^\s*#\s*define\s+([A-Za-z_]\w*)(\([^)]*\))?\s*(.*)$", line)
        if m:
            text = line
            while text.endswith("\\") and i + 1 < len(lines):
                i += 1
                text += "\n" + lines[i]
            name = m.group(1)
            if name in seen:
                seen[name][3] = True
            else:
                body = text.split(name, 1)[1]
                if m.group(2):
                    body = body[len(m.group(2)):]
                seen[name] = [name, m.group(2), body.strip(), False]
        i += 1
    return list(seen.values())


SIMPLE_VALUE = re.compile(r"^\(?\s*-?\s*(0x[0-9a-fA-F]+|\d+)[uUlL]*\s*\)?$")


def constant_of(name, body):
    body = re.sub(r"/\*.*?\*/", "", body).strip()
    if SIMPLE_VALUE.match(body):
        value = re.sub(r"[uUlL]+", "", body.replace("(", "").replace(")", "").replace(" ", ""))
        return "%s :: %s" % (name, value)
    return None


# -------------------------------------------------------------------------------------------------
# Writing

def block_comment(text, indent=""):
    # Hemera's block comments nest, so upstream's own comments inside are defused
    text = text.replace("*/", "* /").replace("/*", "/ *")
    lines = text.split("\n")
    if len(lines) == 1:
        return "%s/* %s */" % (indent, lines[0].strip())
    return "%s/*\n%s\n%s */" % (indent, "\n".join((indent + " * " + l.rstrip()).rstrip() for l in lines), indent)


def upstream_comment(text):
    """Upstream's own /* */ comment, kept as it is but for tabs and nested openings."""
    text = text.replace("\t", "    ")
    head, rest = text.split("/*", 1)
    return head + "/*" + rest.replace("/*", "/ *")


def record_text(name, node, prefix):
    out = []
    is_union = node.get("tagUsed") == "union"
    pending = []
    fields = []
    field_nodes = [c for c in node.get("inner", []) if c.get("kind") == "FieldDecl"]
    for child in node.get("inner", []):
        if child.get("kind") == "RecordDecl":
            if child.get("name") and not child.get("completeDefinition"):
                continue  # a forward declaration, like lua_Debug's struct CallInfo *i_ci
            if child.get("name"):
                # A named struct declared inside another (union Node's struct NodeKey) is a type of its own
                out.append(record_text(child["name"], child, prefix))
            else:
                pending.append(child)
            continue
        if child.get("kind") != "FieldDecl":
            continue
        fname = child.get("name", "")
        qual = child["type"]["qualType"]
        if "unnamed" in qual and pending:
            sub = pending.pop(0)
            sub_name = "%s_%s" % (name, fname)
            out.append(record_text(sub_name, sub, prefix))
            fields.append("    %s : %s," % (hemera_name(fname), sub_name))
            continue
        array = re.match(r"^(.*)\[1\]$", qual)
        if array and child is field_nodes[-1]:
            fields.append("    // Upstream: %s %s[1], the room after the header (README, Types)" % (array.group(1),
                                                                                                    fname))
            continue
        fields.append("    %s : %s," % (hemera_name(fname), map_type(child["type"], "field", prefix)))
    header = "%s :: struct%s {" % (name, " #union" if is_union else "")
    out.append("\n".join([header] + fields + ["}"]))
    return "\n\n".join(out)


def enum_text(name, node):
    members = []
    values = []
    for child in node.get("inner", []):
        if child.get("kind") != "EnumConstantDecl":
            continue
        value = None
        for sub in child.get("inner", []):
            if "value" in sub:
                value = sub["value"]
        members.append(child["name"])
        values.append(value)
    numbers = []
    current = -1
    for v in values:
        current = int(v) if v is not None else current + 1
        numbers.append(current)
    if not name:
        return "\n".join("%s :: %d" % (m, n) for m, n in zip(members, numbers))
    if max(numbers + [0]) >= 256 or min(numbers + [0]) < 0:
        note("enum %s has values outside u8; written as constants" % name)
        return "\n".join("%s :: %d" % (m, n) for m, n in zip(members, numbers))
    sequential = numbers == list(range(len(numbers)))
    lines = ["%s :: enum #backed_by(u8) {" % name]
    for m, n in zip(members, numbers):
        lines.append("    %s," % m if sequential else "    %s = %d," % (m, n))
    lines.append("}")
    return "\n".join(lines)


def typedef_text(name, node, prefix):
    qual = node["type"]["qualType"]
    if name in RAISING_FUNCTION_TYPES or name in QUIET_FUNCTION_TYPES or "(*)" in qual:
        m = re.match(r"^(.*)\(\*\)\((.*)\)$", qual)
        if not m:
            note("function type %s: %s" % (name, qual))
            return "%s :: alias rawptr // Upstream: %s" % (name, qual)
        ret = map_qual(m.group(1), "return", prefix)
        params = [p.strip() for p in m.group(2).split(",") if p.strip() and p.strip() != "void"]
        names = {"lua_State *": "L", "void *": "ud", "const void *": "p", "size_t": "sz", "lua_Debug *": "ar",
                 "int": "status", "lua_KContext": "ctx", "size_t *": "size", "const char *": "msg"}
        used = set()
        param_text = []
        upstream_names = FUNCTION_TYPE_PARAMETERS.get(name, [])
        for i, p in enumerate(params):
            pname = upstream_names[i] if i < len(upstream_names) else names.get(p, "arg%d" % i)
            while pname in used:
                pname += "_"
            used.add(pname)
            param_text.append("%s : %s" % (pname, map_qual(p, "param", prefix)))
        if name in RAISING_FUNCTION_TYPES:
            ret = "Result[%s, %sThrown]" % (ret, prefix)
        arrow = "" if ret == "void" else " -> %s" % ret
        return "%s :: alias fn(%s)%s" % (name, ", ".join(param_text), arrow)
    if qual.startswith("struct ") or qual.startswith("union ") or qual.startswith("enum "):
        return None  # the record or enum itself carries the name
    return "%s :: alias %s" % (name, map_qual(qual, "field", prefix))


def function_text(fn, src_dir, prefix, renamed):
    out = []
    comment = comment_above(src_dir, fn.c_file, fn.line) if fn.line else None
    if comment:
        out.append(upstream_comment(comment))
    if fn.forced_type:
        out.append("// Upstream: a %s; its type is that function type's" % fn.forced_type)
    name = renamed.get((fn.c_file, fn.name), hemera_name(fn.name))
    if name != fn.name and (fn.c_file, fn.name) in renamed:
        out.append("// Upstream: static %s, renamed: another file has one of that name" % fn.name)
    elif name != fn.name:
        out.append("// Upstream: %s, renamed: it's one of Hemera's keywords" % fn.name)
    params = []
    for pname, ptype in fn.params:
        params.append("%s : %s" % (hemera_name(pname), map_type(ptype, "param", prefix)))
    if fn.variadic:
        params.append("args : any...")
    ret = result_type(fn, prefix)
    arrow = "" if ret == "void" else " -> %s" % ret
    out.append("%s :: fn(%s)%s {" % (name, ", ".join(params), arrow))
    out.append('    %snot_ported("%s\'s %s isn\'t ported")' % (prefix, fn.c_file, fn.name))
    out.append("}")
    return "\n".join(out)


FILE_HEADER = """package {package}
{imports}
/*
 * {upstream} from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * {first_line}
 */

/** Whether all of {upstream} is ported. */
{constant} :: false
"""

THROWN = """/**
 * A raise in flight, which every function that can raise gives back in a Result (README, Errors and Yields). It
 * carries nothing: the status is in the lua_State and the error object on its stack, as upstream keeps them. Owned, so
 * a raise that nothing passes on or catches doesn't compile.
 */
Thrown :: struct #owned(Thrown_release) {
    unused : u8,
}

/** Ends a raise once luaD_rawrunprotected has caught it: there's nothing to free. */
Thrown_release :: fn(thrown : Thrown) {
    compiler.forget(thrown)
}"""


def first_comment_line(src_dir, file):
    for line in source_lines(src_dir, file)[:6]:
        m = re.match(r"^\*\*\s*(.+)$", line.strip())
        if m and "$Id" not in line:
            return m.group(1).strip()
    return ""


def write_file(path, blocks):
    with open(path, "w", newline="\n", encoding="utf-8") as f:
        f.write("\n\n".join(b.strip("\n") for b in blocks) + "\n")


def main():
    src_dir, ast_dir, out_dir = sys.argv[1:4]
    force = "--force" in sys.argv
    for stem in CORE + OS_LIB:
        collect(os.path.join(ast_dir, stem + ".json"), stem)

    # Names of the types Lua declares, for the os_lib package's prefix; os_lib's own are its own
    for name, (where, node) in typedefs.items():
        if home_of(where) is None:
            continue
        (os_type_names if home_of(where) in OS_LIB else lua_type_names).add(name)
        qual = node["type"]["qualType"]
        if qual.startswith("struct ") or qual.startswith("union "):
            struct_names[qual] = name
    for name, (where, node) in records.items():
        if home_of(where) is not None:
            (os_type_names if home_of(where) in OS_LIB else lua_type_names).add(name)
    lua_type_names.add("Thrown")

    work_out_raising()

    # Statics of one name in several files get the file's name in front
    renamed = {}
    for name, fns in by_name.items():
        if len(fns) > 1:
            for fn in fns:
                if fn.static:
                    stem = fn.c_file[:-2]
                    renamed[(fn.c_file, fn.name)] = "%s_%s" % (stem, fn.name)
                    note("renamed %s's static %s to %s_%s" % (fn.c_file, fn.name, stem, fn.name))

    # What goes in each output file
    sections = defaultdict(list)  # stem -> list of text blocks
    for name, (where, node) in records.items():
        home = home_of(where)
        if home:
            # A struct its typedef renames (typedef struct Zio ZIO) goes by the typedef's name
            emitted = struct_names.get("%s %s" % (node.get("tagUsed", "struct"), name), name)
            sections[home].append(record_text(emitted, node, prefix_of(home)))
    for name, (where, node) in typedefs.items():
        home = home_of(where)
        if not home:
            continue
        qual = node["type"]["qualType"]
        if qual.startswith("enum ") or "unnamed enum" in qual:
            continue
        text = typedef_text(name, node, prefix_of(home))
        if text:
            sections[home].append(text)
    for key, (where, node) in enums.items():
        home = home_of(where)
        if not home:
            continue
        name = (node.get("name", "") or enum_typedef_names.get(key)
                or typedef_name_after_enum(src_dir, where, key[1]))
        sections[home].append(enum_text(name, node))
    for header, home in HEADER_HOME.items():
        if not home or not os.path.exists(os.path.join(src_dir, header)):
            continue
        constants = []
        to_port = []
        for name, params, body, conditional in macros_of(src_dir, header):
            if name.endswith("_h") or name in ("LUA_CORE", "LUA_LIB"):
                continue
            c = None if params or conditional else constant_of(name, body)
            if c:
                constants.append(c)
            else:
                to_port.append("#define %s%s %s%s" % (name, params or "", body,
                                                      "  (defined more than once, under #if)" if conditional else ""))
        if constants:
            sections[home].append("// %s's constants\n%s" % (header, "\n".join(constants)))
        if to_port:
            sections[home].append(block_comment("%s's macros, to port as functions or constants (README, Names):\n\n%s"
                                                % (header, "\n".join(to_port))))

    by_file = defaultdict(list)
    for fn in functions.values():
        by_file[fn.c_file].append(fn)

    written = []
    for stem in CORE + OS_LIB:
        c_file = stem + ".c"
        in_os = stem in OS_LIB
        prefix = prefix_of(stem)
        folder = os.path.join(out_dir, "os_lib") if in_os else out_dir
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, stem + ".hsc")
        if os.path.exists(path) and not force:
            note("kept %s: it exists" % path)
            continue
        imports = ('\nimport lua from "vendor:lua"\n' if in_os
                   else '\nimport compiler from "base:compiler"\n' if stem == "ldo" else "")
        blocks = [FILE_HEADER.format(package="lua_os" if in_os else "lua", imports=imports, upstream=c_file,
                                     first_line=first_comment_line(src_dir, c_file),
                                     constant=stem.upper() + "_PORTED")]
        if stem == "ldo":
            blocks.append(THROWN)
        blocks.extend(sections.get(stem, []))
        for name, line in tables.get(c_file, []):
            blocks.append(block_comment("Upstream's %s, to port as a constant (README, Writing the Code):\n\n%s"
                                        % (name, table_text(src_dir, c_file, line))))
        for fn in sorted(by_file.get(c_file, []), key=lambda f: f.line or 0):
            blocks.append(function_text(fn, src_dir, prefix, renamed))
        write_file(path, blocks)
        written.append(path)

    for home in ("types", "luaconf"):
        path = os.path.join(out_dir, home + ".hsc")
        if os.path.exists(path) and not force:
            note("kept %s: it exists" % path)
            continue
        title = {"types": "lobject.h, lstate.h and llimits.h's types, which every file uses",
                 "luaconf": "luaconf.h's choices"}[home]
        blocks = ["package lua\n\n/*\n * %s, from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as "
                  "upstream is.\n */" % title]
        blocks.extend(sections.get(home, []))
        write_file(path, blocks)
        written.append(path)

    raising = sorted(fn.name for fn in functions.values() if fn.raises)
    quiet = sorted(fn.name for fn in functions.values() if not fn.raises)
    os.makedirs(os.path.join(out_dir, "tools"), exist_ok=True)
    with open(os.path.join(out_dir, "tools", "skeleton_report.txt"), "w", newline="\n", encoding="utf-8") as f:
        f.write("Written:\n%s\n\n" % "\n".join(written))
        f.write("Functions: %d, raising %d, not raising %d\n\n" % (len(functions), len(raising), len(quiet)))
        f.write("Not raising:\n%s\n\n" % " ".join(quiet))
        f.write("Raising, and why (the first reason found):\n%s\n\n" % "\n".join(
            "%s: %s" % (fn.name, fn.reason or "raises itself")
            for fn in sorted(functions.values(), key=lambda f: f.name) if fn.raises))
        f.write("Notes:\n%s\n" % "\n".join(sorted(set(report))))
    print("%d files, %d functions (%d raise); report in tools/skeleton_report.txt" % (
        len(written), len(functions), len(raising)))


if __name__ == "__main__":
    main()
