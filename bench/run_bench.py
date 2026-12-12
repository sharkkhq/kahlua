#!/usr/bin/env python3
"""Standalone benchmark harness comparing Kahlua against PUC Lua, LuaJIT, and Luau.

Tracks:
  1. Binary footprint (executable size, engine shared library size, shared lib deps)
  2. Startup latency (median / min / p95 cold-start ms)
  3. Execution speed (median wall-clock ms across portable Lua workloads)
  4. Peak memory (median per-process peak RSS in KiB via Linux wait4 ru_maxrss)
"""

import json
import os
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path


def run_once(measure_bin, cmd, stdin_path=None):
    """Run one process via 4 KiB freestanding bench_measure and return (rc, elapsed_ms, peak_rss_kib, stdout, stderr)."""
    out_file = "/tmp/opencode/bench_stdout.txt"
    in_arg = str(stdin_path) if stdin_path is not None else "-"
    proc = subprocess.run(
        [str(measure_bin), in_arg, out_file, *cmd],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"bench_measure failed ({proc.returncode}): {proc.stderr}")
    parts = proc.stderr.strip().splitlines()[-1].split()
    elapsed_ns, peak_rss_kib, rc = int(parts[0]), int(parts[1]), int(parts[2])
    stdout = Path(out_file).read_text(encoding="utf-8", errors="replace") if os.path.exists(out_file) else ""
    return rc, elapsed_ns / 1_000_000.0, peak_rss_kib, stdout, ""


def inspect_binary(path):
    """Inspect executable size, engine shared library size, and shared lib deps."""
    p = Path(path).resolve()
    exe_bytes = p.stat().st_size
    ldd_out = ""
    try:
        res = subprocess.run(["ldd", str(p)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        ldd_out = res.stdout
    except OSError:
        pass

    deps = []
    engine_so_bytes = 0
    if "not a dynamic executable" not in ldd_out and "statically linked" not in ldd_out:
        for line in ldd_out.splitlines():
            line = line.strip()
            if not line or "linux-vdso" in line:
                continue
            if "=>" in line:
                left, right = line.split("=>", 1)
                so_name = left.strip()
                so_path = right.strip().split()[0]
                if so_path.startswith("/") and os.path.exists(so_path):
                    deps.append((so_name, so_path))
                    if any(k in so_name for k in ("liblua", "libluajit", "libluau")):
                        engine_so_bytes += os.path.getsize(so_path)
            elif line.startswith("/"):
                deps.append((line.split()[0], line.split()[0]))

    return {
        "path": str(p),
        "exe_kib": round(exe_bytes / 1024.0, 1),
        "engine_so_kib": round(engine_so_bytes / 1024.0, 1),
        "total_engine_kib": round((exe_bytes + engine_so_bytes) / 1024.0, 1),
        "shared_deps": len(deps),
        "static_freestanding": len(deps) == 0,
    }


def detect_engines(root):
    engines = []

    kahlua_bin = root / "build" / "kahlua_bench_cli"
    if kahlua_bin.exists():
        engines.append({
            "id": "kahlua",
            "name": "Kahlua (x86_64)",
            "bin": str(kahlua_bin),
            "mode": "stdin",
            "extra_args": [],
            "version": "Kahlua Lua 5.5 (Hydro + Sapphire)",
        })

    lua_bin = shutil.which("lua") or shutil.which("lua5.5") or shutil.which("lua5.4")
    if lua_bin:
        ver = subprocess.run([lua_bin, "-v"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout.strip()
        engines.append({
            "id": "puc_lua",
            "name": "PUC Lua 5.5",
            "bin": lua_bin,
            "mode": "file",
            "extra_args": [],
            "version": ver.splitlines()[0] if ver else "PUC Lua",
        })

    luajit_bin = shutil.which("luajit")
    if luajit_bin:
        ver = subprocess.run([luajit_bin, "-v"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout.strip()
        engines.append({
            "id": "luajit",
            "name": "LuaJIT 2.1",
            "bin": luajit_bin,
            "mode": "file",
            "extra_args": [],
            "version": ver.splitlines()[0] if ver else "LuaJIT",
        })

    luau_candidates = [
        os.environ.get("LUAU_BIN", ""),
        shutil.which("luau") or "",
        "/tmp/opencode/luau_stripped",
        "/tmp/opencode/luau",
    ]
    luau_bin = next((c for c in luau_candidates if c and os.path.exists(c) and os.access(c, os.X_OK)), None)
    if luau_bin:
        engines.append({
            "id": "luau_vm",
            "name": "Luau (VM)",
            "bin": luau_bin,
            "mode": "file",
            "extra_args": ["-O2"],
            "version": "Luau (-O2 interpreter)",
        })
        engines.append({
            "id": "luau_jit",
            "name": "Luau (--codegen)",
            "bin": luau_bin,
            "mode": "file",
            "extra_args": ["-O2", "--codegen"],
            "version": "Luau (-O2 --codegen)",
        })

    return engines


def run_engine_on_script(measure_bin, eng, script_path):
    if eng["mode"] == "stdin":
        return run_once(measure_bin, [eng["bin"], *eng["extra_args"]], stdin_path=script_path)
    else:
        return run_once(measure_bin, [eng["bin"], *eng["extra_args"], str(script_path)], stdin_path=None)


def fmt_rss(kib):
    if kib == 0:
        return "< 256 KiB"
    return f"{kib} KiB"


def main():
    root = Path(__file__).resolve().parent.parent
    measure_bin = root / "build" / "bench_measure"
    if not measure_bin.exists():
        print(f"Missing {measure_bin} — run `make bench-compare`", file=sys.stderr)
        sys.exit(1)
    os.makedirs("/tmp/opencode", exist_ok=True)
    workloads_dir = root / "bench" / "workloads"
    workloads = sorted(workloads_dir.glob("*.lua"))
    engines = detect_engines(root)

    if not engines:
        print("No Lua engines found!", file=sys.stderr)
        sys.exit(1)

    results = {
        "engines": {},
        "startup": {},
        "workloads": {},
    }

    # 1. Binary footprint
    for eng in engines:
        info = inspect_binary(eng["bin"])
        info["name"] = eng["name"]
        info["version"] = eng["version"]
        results["engines"][eng["id"]] = info

    # 2. Startup latency (25 cold-start runs of 01_startup.lua)
    startup_script = workloads_dir / "01_startup.lua"
    for eng in engines:
        # 3 warmups
        for _ in range(3):
            run_engine_on_script(measure_bin, eng, startup_script)
        times = []
        rss_vals = []
        for _ in range(25):
            rc, ms, rss, out, err = run_engine_on_script(measure_bin, eng, startup_script)
            if rc != 0 or out.strip() != "1":
                raise RuntimeError(f"Startup failed for {eng['name']}: rc={rc} out={out!r} err={err!r}")
            times.append(ms)
            rss_vals.append(rss)
        times.sort()
        results["startup"][eng["id"]] = {
            "median_ms": round(statistics.median(times), 3),
            "min_ms": round(times[0], 3),
            "p95_ms": round(times[int(len(times) * 0.95)], 3),
            "peak_rss_kib": int(statistics.median(rss_vals)),
        }

    # 3. Execution speed & peak RSS across all non-startup workloads
    exec_workloads = [w for w in workloads if w.name != "01_startup.lua"]
    for w in exec_workloads:
        wname = w.stem
        results["workloads"][wname] = {}
        expected_out = None

        for eng in engines:
            # 1 warmup + check
            rc, _, _, out, err = run_engine_on_script(measure_bin, eng, w)
            if rc != 0:
                reason = "stack-ovf (no TCO)" if wname == "04_tailrec" else f"err({rc})"
                results["workloads"][wname][eng["id"]] = {
                    "ok": False,
                    "error": reason,
                    "median_ms": None,
                    "peak_rss_kib": None,
                }
                continue

            norm_out = " ".join(out.strip().split())
            if expected_out is None:
                expected_out = norm_out
            elif norm_out != expected_out:
                results["workloads"][wname][eng["id"]] = {
                    "ok": False,
                    "error": f"mismatch({norm_out[:24]})",
                    "median_ms": None,
                    "peak_rss_kib": None,
                }
                continue

            # 1 more warmup
            run_engine_on_script(measure_bin, eng, w)
            times = []
            rss_vals = []
            for _ in range(7):
                rc, ms, rss, _, _ = run_engine_on_script(measure_bin, eng, w)
                assert rc == 0
                times.append(ms)
                rss_vals.append(rss)
            results["workloads"][wname][eng["id"]] = {
                "ok": True,
                "median_ms": round(statistics.median(times), 2),
                "min_ms": round(min(times), 2),
                "peak_rss_kib": int(statistics.median(rss_vals)),
                "output": expected_out,
            }

    # Save JSON
    out_json = root / "build" / "bench_results.json"
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(results, indent=2) + "\n")

    # Print formatted Markdown report
    print("\n### 1. Binary Footprint & Startup Latency (25 cold-start runs)\n")
    print("| Engine | Exe (KiB) | Engine `.so` (KiB) | Total Engine (KiB) | Shared Libs | Startup Median (ms) | Startup Min (ms) | Baseline RSS |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for eng in engines:
        eid = eng["id"]
        info = results["engines"][eid]
        st = results["startup"][eid]
        deps_str = "0 (freestanding)" if info["static_freestanding"] else str(info["shared_deps"])
        print(
            f"| {eng['name']} | {info['exe_kib']:.1f} | {info['engine_so_kib']:.1f} | "
            f"**{info['total_engine_kib']:.1f}** | {deps_str} | "
            f"**{st['median_ms']:.2f}** | {st['min_ms']:.2f} | **{fmt_rss(st['peak_rss_kib'])}** |"
        )

    print("\n### 2. Execution Speed (median wall-clock ms, 7 runs after warmup)\n")
    hdr = "| Workload | " + " | ".join(e["name"] for e in engines) + " |"
    sep = "| --- | " + " | ".join("---:" for _ in engines) + " |"
    print(hdr)
    print(sep)
    for w in exec_workloads:
        wname = w.stem
        cells = []
        for eng in engines:
            r = results["workloads"][wname][eng["id"]]
            if r["ok"]:
                cells.append(f"{r['median_ms']:.2f} ms")
            else:
                cells.append(r["error"])
        print(f"| `{wname}` | " + " | ".join(cells) + " |")

    print("\n### 3. Peak Memory (median kernel peak RSS via freestanding `wait4` `ru_maxrss`)\n")
    print(hdr)
    print(sep)
    for w in exec_workloads:
        wname = w.stem
        cells = []
        for eng in engines:
            r = results["workloads"][wname][eng["id"]]
            if r["ok"]:
                cells.append(fmt_rss(r["peak_rss_kib"]))
            else:
                cells.append(r["error"])
        print(f"| `{wname}` | " + " | ".join(cells) + " |")

    print(f"\nSaved raw JSON results to `{out_json}`.")


if __name__ == "__main__":
    main()
