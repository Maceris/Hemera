"""
Cuts clang's JSON AST of one translation unit down to the declarations made in Dear ImGui's own files.

    extract.py <ast.json> <out.json>

clang writes a location's file only when it differs from the one written before it, in document order, so the
walk keeps the last file seen. Each kept top-level declaration gets "_file" (the file's base name) and keeps its
whole subtree; namespaces (ImGui, ImStb) are walked into and their members kept with "_namespace".
"""
import json
import os
import sys

OURS = {"imgui.h", "imgui_internal.h", "imgui.cpp", "imgui_widgets.cpp", "imgui_tables.cpp", "imgui_draw.cpp",
        "imgui_demo.cpp", "imstb_textedit.h", "imconfig.h"}

current = [None]


def note_files(node):
    """Walks node in document order, updating the current file from every location in it."""
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "file" and isinstance(value, str):
                current[0] = value
            elif key != "includedFrom" and isinstance(value, (dict, list)):
                note_files(value)
    elif isinstance(node, list):
        for item in node:
            note_files(item)


def location_file(node):
    """The file of a declaration: its loc's (spelling) file, after the walk so far."""
    loc = node.get("loc", {})
    for key in ("spellingLoc", "expansionLoc"):
        if key in loc and "file" in loc[key]:
            return loc[key]["file"]
    return loc.get("file")


def main():
    with open(sys.argv[1], encoding="utf-8") as source:
        tree = json.load(source)
    kept = []

    def walk_top(nodes, namespace):
        for node in nodes:
            # The file this node's location is in: set by the node's own loc if it has one, else the last seen.
            before = current[0]
            loc = node.get("loc", {})
            here = None
            for key in ("spellingLoc", "expansionLoc"):
                if key in loc and "file" in loc[key]:
                    here = loc[key]["file"]
                    break
            if here is None and "file" in loc:
                here = loc["file"]
            if here is None:
                # The loc may name the file only in its range, which comes first in document order.
                rng = node.get("range", {}).get("begin", {})
                for key in ("spellingLoc", "expansionLoc"):
                    if key in rng and "file" in rng[key]:
                        here = rng[key]["file"]
                if here is None and "file" in rng:
                    here = rng["file"]
            if here is None:
                here = before
            base = os.path.basename(here) if here else None
            if node.get("kind") == "NamespaceDecl" and base in OURS:
                current[0] = here
                note_files({k: v for k, v in node.items() if k != "inner"})
                walk_top(node.get("inner", []), node.get("name"))
                continue
            note_files(node)
            if base in OURS and not node.get("isImplicit"):
                node["_file"] = base
                if namespace:
                    node["_namespace"] = namespace
                kept.append(node)

    walk_top(tree.get("inner", []), None)
    with open(sys.argv[2], "w", encoding="utf-8") as out:
        json.dump(kept, out)
    counts = {}
    for node in kept:
        counts[(node["_file"], node["kind"])] = counts.get((node["_file"], node["kind"]), 0) + 1
    for key in sorted(counts):
        print(key, counts[key])


main()
