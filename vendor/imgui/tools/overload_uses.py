"""
Counts the calls to each overload of Dear ImGui's overloaded functions, from clang's text AST dumps.

    overload_uses.py <names-file> <label>=<dump> ...

Each dump is `clang++ -fsyntax-only -Xclang -ast-dump` of one translation unit. A declaration line gives a
function's address, name and type; a DeclRefExpr or MemberExpr line refers to one by address. Counts are keyed by
name and type, so redeclarations count as one. Prints, for each overloaded name, each overload's count per label.
"""
import collections
import re
import sys

names = set(open(sys.argv[1], encoding="utf-8").read().split())
DECL = re.compile(r"(?:FunctionDecl|CXXMethodDecl|CXXConstructorDecl) (0x[0-9a-f]+) .*? (?:used |referenced |implicit )*([A-Za-z_][A-Za-z0-9_]*) '([^']*)'")
REF = re.compile(r"DeclRefExpr .*? Function (0x[0-9a-f]+) '([A-Za-z_][A-Za-z0-9_]*)' '([^']*)'")
MEMBER = re.compile(r"MemberExpr .*?[.>]([A-Za-z_][A-Za-z0-9_]*) (0x[0-9a-f]+)")
ESCAPES = re.compile(r"\x1b\[[0-9;]*m")

counts = collections.defaultdict(lambda: collections.Counter())
labels = []
for argument in sys.argv[2:]:
    label, path = argument.split("=", 1)
    if label not in labels:
        labels.append(label)
    declared = {}
    members = []
    with open(path, encoding="utf-8", errors="replace") as dump:
        for line in dump:
            line = ESCAPES.sub("", line)
            if "Decl " in line:
                found = DECL.search(line)
                if found and found.group(2) in names:
                    declared[found.group(1)] = (found.group(2), found.group(3))
            if "DeclRefExpr" in line:
                found = REF.search(line)
                if found and found.group(2) in names:
                    counts[(found.group(2), found.group(3))][label] += 1
            elif "MemberExpr" in line:
                found = MEMBER.search(line)
                if found and found.group(1) in names:
                    members.append(found.group(2))
    for address in members:
        if address in declared:
            counts[declared[address]][label] += 1

by_name = collections.defaultdict(list)
for (name, signature), counter in counts.items():
    by_name[name].append((signature, counter))
for name in sorted(by_name):
    if len(by_name[name]) < 2:
        continue
    print(name)
    for signature, counter in sorted(by_name[name], key=lambda item: -sum(item[1].values())):
        per = " ".join(f"{label}={counter[label]}" for label in labels)
        print(f"    {sum(counter.values()):5}  {per}  {signature}")
