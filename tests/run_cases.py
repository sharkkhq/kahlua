#!/usr/bin/env python3
"""Data-driven Lua 5.5 test runner for Kahlua CLI (x86_64 + aarch64)."""

import glob
import os
import subprocess
import sys

ERR_NAMES = {
    "OK": 0,
    "COMP": 1,
    "RT": 2,
    "FUEL": 3,
    "OOM": 4,
}


def parse_directives(src: str):
    expect_lines = []
    expect_err = 0
    expect_err_substr = None
    xfail = None
    for line in src.splitlines():
        if not line.startswith("--"):
            continue
        body = line[2:].strip()
        if body.startswith("expect:"):
            expect_lines.append(body[len("expect:"):].lstrip(" "))
        elif body.startswith("expect-err:"):
            tok = body[len("expect-err:"):].strip().upper()
            expect_err = ERR_NAMES[tok] if tok in ERR_NAMES else int(tok)
        elif body.startswith("expect-err-msg:"):
            expect_err_substr = body[len("expect-err-msg:"):].strip()
        elif body.startswith("xfail:"):
            xfail = body[len("xfail:"):].strip()
    return "\n".join(expect_lines) + ("\n" if expect_lines else ""), expect_err, expect_err_substr, xfail


def run_case(cmd, path):
    with open(path, "r", encoding="utf-8") as f:
        src = f.read()
    expect_out, expect_err, expect_err_substr, xfail = parse_directives(src)
    proc = subprocess.run(
        cmd,
        input=src.encode("utf-8"),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=15,
    )
    actual_out = proc.stdout.decode("utf-8", errors="replace")
    actual_err = proc.returncode

    ok = True
    reason = ""
    if actual_err != expect_err:
        ok = False
        reason = f"exit={actual_err} (expected {expect_err}), out={actual_out!r}"
    elif expect_err == 0 and expect_out and actual_out != expect_out:
        ok = False
        reason = f"stdout mismatch:\n  expected: {expect_out!r}\n  actual:   {actual_out!r}"
    elif expect_err_substr and expect_err_substr not in actual_out:
        ok = False
        reason = f"missing error substring {expect_err_substr!r} in {actual_out!r}"

    name = os.path.basename(path)
    if xfail:
        if ok:
            print(f"[XPASS] {name} (unexpected pass; remove xfail: {xfail})")
            return False
        print(f"[XFAIL] {name} ({xfail})")
        return True
    if ok:
        print(f"[PASS ] {name}")
        return True
    print(f"[FAIL ] {name}: {reason}")
    return False


def main():
    if len(sys.argv) < 3:
        print(f"Usage: {sys.argv[0]} <cases_dir> <cli_cmd...>", file=sys.stderr)
        return 2
    cases_dir = sys.argv[1]
    cmd = sys.argv[2:]
    paths = sorted(glob.glob(os.path.join(cases_dir, "*.lua")))
    if not paths:
        print(f"No .lua test cases found in {cases_dir}", file=sys.stderr)
        return 2

    passed = 0
    failed = 0
    for p in paths:
        if run_case(cmd, p):
            passed += 1
        else:
            failed += 1

    print(f"=== Cases ({' '.join(cmd)}): {passed} passed/xfail, {failed} failed ===")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
