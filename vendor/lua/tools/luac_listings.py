"""
Writes testdata/luac's expected listings from a C build of luac, for luac_listing_tests.hsc.

For each chunk NAME.lua in the folder it runs `luac -l -l -p NAME.lua` there (so the chunk is named "@NAME.lua", as the
tests parse it) and writes NAME.lst, normalized as luac_listing_tests.hsc's normalize_listing does: "\r\n" becomes
"\n", and each address (in a header after " at ", after " for " in the constants', locals' and upvalues' headings, and
after "\t; " in a CLOSURE's line) becomes ADDR1, ADDR2... in the order each is first seen.

The LOADKX chunk is too big to keep: it's written to a scratch folder as loadkx_chunk makes it, and loadkx.lst keeps
only the excerpt loadkx_excerpt takes, then the whole listing's FNV-1a hash and size. hand.lst is written by hand (it
lists a Proto built by the test, which luac can't make) and isn't touched.

The error corpus, errors.txt, holds chunks that fail to compile, each after a line "==== <name>" and running to the
next such line. Each is written to a scratch folder as <name>.lua and given to `luac -p` there, and errors.msg gets a
line "<name>\t<message>" for it, in errors.txt's order: luac's standard error without its "<luac>: " prefix (luac
prints argv[0] there) and its newline, so the message is lua_load's, as "<name>.lua:<line>: ...". A chunk that
compiles, or a message with a newline or a tab in it, stops the tool.

It also prints which opcodes the corpus's listings cover, of the 85.

Usage: python -I luac_listings.py <luac> <testdata/luac folder>
"""
import os
import subprocess
import sys
import tempfile

LOADKX_STRINGS = 131080


def normalize(text):
    text = text.replace("\r\n", "\n")
    seen = {}

    def name(token):
        if token not in seen:
            seen[token] = "ADDR%d" % (len(seen) + 1)
        return seen[token]

    out = []
    for line in text.split("\n"):
        if (line.startswith("main <") or line.startswith("function <")) and line.endswith(")") and " at " in line:
            i = line.rindex(" at ") + 4
            line = line[:i] + name(line[i:-1]) + ")"
        elif line.startswith(("constants (", "locals (", "upvalues (")) and line.endswith(":") and " for " in line:
            i = line.rindex(" for ") + 5
            line = line[:i] + name(line[i:-1]) + ":"
        else:
            fields = line.split("\t")
            if len(fields) >= 4 and fields[0] == "" and fields[3].rstrip(" ") == "CLOSURE" and "\t; " in line:
                i = line.rindex("\t; ") + 3
                line = line[:i] + name(line[i:])
        out.append(line)
    return "\n".join(out)


def excerpt(listing):
    """The LOADKX listing without its LOADK and SETLIST lines and its string constants below 131000."""
    kept = []
    for line in listing.split("\n")[:-1]:
        fields = line.split("\t")
        if len(fields) >= 4 and fields[0] == "" and fields[2].startswith("[") and \
                fields[3].rstrip(" ") in ("LOADK", "SETLIST"):
            continue
        if len(fields) >= 4 and fields[0] == "" and fields[2] == "S" and int(fields[1]) < 131000:
            continue
        kept.append(line + "\n")
    return "".join(kept)


def fnv1a64(data):
    h = 0xcbf29ce484222325
    for b in data:
        h ^= b
        h = (h * 0x100000001b3) & 0xffffffffffffffff
    return h


def loadkx_chunk():
    parts = ["-- more constants than an instruction's Bx can index: LOADKX and its EXTRAARG\nlocal t = {"]
    for i in range(LOADKX_STRINGS):
        parts.append("'k%d'," % i)
    parts.append("}\nlocal x = 1.25\nlocal y = 'last'\nlocal z = 'k5'\nx = x + 0.75\nreturn t, x, y, z\n")
    return "".join(parts)


def listing_of(luac, folder, name):
    run = subprocess.run([luac, "-l", "-l", "-p", name], cwd=folder, capture_output=True)
    if run.returncode != 0:
        sys.exit("luac failed on %s: %s" % (name, run.stderr.decode("latin-1")))
    return normalize(run.stdout.decode("latin-1"))


def error_chunks(path):
    """errors.txt's chunks, as (name, text) in order; the text before the first "==== " line is left out."""
    with open(path, "r", newline="", encoding="latin-1") as corpus:
        text = corpus.read()
    chunks = []
    for line in text.splitlines(keepends=True):
        if line.startswith("==== "):
            chunks.append([line[5:].rstrip("\n"), ""])
        elif chunks:
            chunks[-1][1] += line
    return chunks


def error_messages(luac, folder):
    """errors.msg's text: each chunk of folder's errors.txt with the message luac -p gives for it."""
    out = []
    with tempfile.TemporaryDirectory() as scratch:
        for name, text in error_chunks(os.path.join(folder, "errors.txt")):
            with open(os.path.join(scratch, name + ".lua"), "w", newline="\n", encoding="latin-1") as chunk:
                chunk.write(text)
            run = subprocess.run([luac, "-p", name + ".lua"], cwd=scratch, capture_output=True)
            if run.returncode == 0:
                sys.exit("errors.txt's %s compiles" % name)
            message = run.stderr.decode("latin-1").replace("\r\n", "\n")
            prefix = luac + ": "
            if not message.startswith(prefix) or not message.endswith("\n"):
                sys.exit("luac's message for %s isn't '<luac>: <message>\\n': %r" % (name, message))
            message = message[len(prefix):-1]
            if "\n" in message or "\t" in message:
                sys.exit("luac's message for %s has a newline or a tab: %r" % (name, message))
            out.append("%s\t%s\n" % (name, message))
    return "".join(out)


def opcodes_of(listing, into):
    for line in listing.split("\n"):
        fields = line.split("\t")
        if len(fields) >= 4 and fields[0] == "" and fields[2].startswith("["):
            into.add(fields[3].rstrip(" "))


def main():
    luac, folder = sys.argv[1], sys.argv[2]
    opcodes = set()
    for entry in sorted(os.listdir(folder)):
        if not entry.endswith(".lua"):
            continue
        listing = listing_of(luac, folder, entry)
        opcodes_of(listing, opcodes)
        with open(os.path.join(folder, entry[:-4] + ".lst"), "w", newline="\n", encoding="latin-1") as out:
            out.write(listing)
    with tempfile.TemporaryDirectory() as scratch:
        with open(os.path.join(scratch, "loadkx.lua"), "w", newline="\n") as chunk:
            chunk.write(loadkx_chunk())
        listing = listing_of(luac, scratch, "loadkx.lua")
    opcodes_of(listing, opcodes)
    data = listing.encode("latin-1")
    text = excerpt(listing) + "fnv1a64 %016x bytes %d\n" % (fnv1a64(data), len(data))
    with open(os.path.join(folder, "loadkx.lst"), "w", newline="\n", encoding="latin-1") as out:
        out.write(text)
    messages = error_messages(luac, folder)
    with open(os.path.join(folder, "errors.msg"), "w", newline="\n", encoding="latin-1") as out:
        out.write(messages)
    print("%d opcodes: %s" % (len(opcodes), " ".join(sorted(opcodes))))
    print("%d error messages" % messages.count("\n"))


if __name__ == "__main__":
    main()
