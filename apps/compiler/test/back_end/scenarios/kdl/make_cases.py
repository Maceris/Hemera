"""
Writes upstream_cases.hsc, the table of the KDL project's test cases in test_cases/ (its README says where they're
from), each with its files' contents. Run it after changing them, in this folder:

    python -I make_cases.py
    hemera-format --write upstream_cases.hsc
"""
import sys
from pathlib import Path

folder = Path(__file__).resolve().parent
cases = folder / "test_cases"
inputs = sorted(path.stem for path in (cases / "input").glob("*.kdl"))
expected = {path.stem for path in (cases / "expected_kdl").glob("*.kdl")}
valid = {name for name in inputs if not name.endswith("_fail")}
if valid != expected:
    sys.exit(f"inputs and expected outputs don't match: {sorted(valid ^ expected)}")

lines = ["package kdl_test", ""]
# A constant for each file: a string made from a #file_data written in the table itself doesn't keep its bytes
for name in inputs:
    lines.append(f'{name.upper()}_INPUT :: #file_data("test_cases/input/{name}.kdl")')
    if name in valid:
        lines.append(f'{name.upper()}_EXPECTED :: #file_data("test_cases/expected_kdl/{name}.kdl")')
    # Apart, so hemera-format doesn't line them all up
    lines.append("")
lines.append("/** The KDL project's test cases, by name, written by make_cases.py. */")
lines.append("UPSTREAM_CASES :: UpstreamCase.[")
for name in inputs:
    lines.append("    UpstreamCase.{")
    lines.append(f'        name = "{name}",')
    lines.append(f"        input = string_of_bytes({name.upper()}_INPUT),")
    if name in valid:
        lines.append(f"        expected = string_of_bytes({name.upper()}_EXPECTED),")
    lines.append("    },")
lines.append("]")
(folder / "upstream_cases.hsc").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
print(f"{len(inputs)} cases, {len(valid)} valid")
