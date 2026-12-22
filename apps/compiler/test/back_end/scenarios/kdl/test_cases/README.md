# The KDL Project's Test Cases

`input` and `expected_kdl` are `tests/test_cases` of <https://github.com/kdl-org/kdl> at commit
`89c1087d5e7f530de328f18b6a0fad54ca8ea227` (2026-09-01, the `main` branch), unmodified, byte for byte. They're by the
KDL contributors, and licensed under the Creative Commons Attribution-ShareAlike 4.0 International License
(`LICENSE.md`, <https://creativecommons.org/licenses/by-sa/4.0/>), not under Hemera's license. Only this scenario's
tests use them; nothing in `std` contains any of them.

An input named `*_fail.kdl` isn't KDL 2.0. Any other has a file of the same name in `expected_kdl`, what it is in
canonical form.

To update them, copy both folders from a clone made with `-c core.autocrlf=false`, write the new commit here, and run
`python -I make_cases.py` and `hemera-format --write upstream_cases.hsc` in the folder above.
