"""
Writes backends/vulkan/shaders.hsc from upstream's imgui_impl_vulkan.cpp: its SPIR-V arrays, as u32 constants, each
with the GLSL source upstream puts beside it. Before writing, each array is checked against its GLSL file in
upstream's backends/vulkan compiled with the command upstream names (glslangValidator, from the Vulkan SDK), so a
shader upstream changed without updating its words, or the other way round, is reported instead of copied.

    vulkan_shaders.py <upstream imgui folder> [--check]

--check compares shaders.hsc with what it would write and writes nothing: exit 1 when they differ. Run it on a sync.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "backends", "vulkan", "shaders.hsc")

# Upstream's array, the GLSL file it's compiled from, and the constant it becomes. The descriptor heap fragment shader
# isn't here: descriptor heap mode isn't ported.
SHADERS = [
    ("__glsl_shader_vert_spv", "glsl_shader.vert", "GLSL_SHADER_VERT_SPV"),
    ("__glsl_shader_frag_spv", "glsl_shader.frag", "GLSL_SHADER_FRAG_SPV"),
]


def upstream_arrays(source):
    """Each array's name, its words and the GLSL in the /* */ comment before it, from upstream's .cpp."""
    found = {}
    pattern = re.compile(r"/\*\n(?P<glsl>.*?)\*/\nstatic uint32_t (?P<name>\w+)\[\] =\n\{(?P<words>.*?)\};", re.S)
    for m in pattern.finditer(source):
        words = [int(w, 16) for w in re.findall(r"0x[0-9a-fA-F]{8}", m.group("words"))]
        found[m.group("name")] = (words, m.group("glsl").rstrip("\n"))
    return found


def compiled_words(glsl_path):
    """The words glslangValidator makes of a GLSL file, as upstream compiles it, or None without glslangValidator."""
    tool = shutil.which("glslangValidator")
    if tool is None:
        return None
    with tempfile.TemporaryDirectory() as folder:
        out = os.path.join(folder, "shader.u32")
        subprocess.run([tool, "-V", "-x", "-o", out, glsl_path], check=True, stdout=subprocess.DEVNULL)
        with open(out, encoding="utf-8") as f:
            return [int(w, 16) for w in re.findall(r"0x[0-9a-fA-F]{8}", f.read())]


def instructions(words):
    """
    A module's instructions, sorted, without its header (whose generator word differs between glslang releases): what
    two builds of one shader share, as glslang releases order decorations differently.
    """
    found = []
    at = 5
    while at < len(words):
        count = words[at] >> 16
        if count == 0:
            break
        found.append(tuple(words[at:at + count]))
        at += count
    return sorted(found)


def render(arrays):
    """shaders.hsc's text."""
    lines = [
        "package imgui_impl_vulkan",
        "",
        "/*",
        " * The backend's shaders, as SPIR-V words, from upstream's imgui_impl_vulkan.cpp, each compiled from its GLSL in",
        " * upstream's backends/vulkan with `glslangValidator -V -x`. Written by tools/vulkan_shaders.py: don't edit.",
        " */",
    ]
    for name, glsl_file, constant in SHADERS:
        words, glsl = arrays[name]
        lines += ["", "/*", f" * backends/vulkan/{glsl_file}:", " *"]
        lines += [(" * " + line).rstrip() for line in glsl.split("\n")]
        lines += [" */", f"/** Upstream's {name}. */", f"{constant} :: u32.["]
        for at in range(0, len(words), 8):
            lines.append("    " + ", ".join(f"0x{w:08x}" for w in words[at:at + 8]) + ",")
        lines[-1] = lines[-1][:-1]  # As hemera-format writes a list: no comma after the last
        lines.append("]")
    return "\n".join(lines) + "\n"


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    upstream = sys.argv[1]
    check = "--check" in sys.argv[2:]
    with open(os.path.join(upstream, "backends", "imgui_impl_vulkan.cpp"), encoding="utf-8") as f:
        arrays = upstream_arrays(f.read())
    for name, glsl_file, _ in SHADERS:
        if name not in arrays:
            print(f"upstream's {name} wasn't found")
            return 1
        compiled = compiled_words(os.path.join(upstream, "backends", "vulkan", glsl_file))
        if compiled is None:
            print("glslangValidator isn't on the PATH: the words aren't checked against their GLSL")
        elif instructions(compiled) != instructions(arrays[name][0]):
            print(f"{name} isn't what {glsl_file} compiles to")
            return 1
    text = render(arrays)
    if check:
        with open(OUT, encoding="utf-8") as f:
            same = f.read() == text
        print("shaders.hsc is up to date" if same else "shaders.hsc differs from upstream's")
        return 0 if same else 1
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print(f"wrote {os.path.normpath(OUT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
