# Kahlua — Agent Guide

Freestanding, zero-libc **Lua 5.5** VM (+ optional Tier 1 static types & W^X JIT) written in **Hydro** and portable **Sapphire** assembly (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`).

## Layout & Source of Truth
- **`kahlua/lib.asm`**: Zero-byte-on-import public API + `// hydro:` FFI headers. Emit `kahlua.rodata` + `kahlua.text` (pass `--prune` to dead-strip unused modules like `disasm.asm`).
- **Hydro sources (`src/*.hydro` -> `kahlua/*.asm`)**: `core` (types/allocator/incremental GC/SipHash/LRU JIT slab), `std` (stdlib), `comp` (Lua 5.5 + Tier 1 typed compiler), `vm` (VM/coros/KBC1), `disasm` (bytecode lister), `jit_x64`, `jit_a64`. **Never edit generated `kahlua/*.asm` directly** — edit `src/*.hydro`, run `make hydro`, and commit both.
- **Hand-written Sapphire**: `kahlua/rt.asm` (6-ABI math/mem/host bridge), `kahlua/jit_rt.asm` (6-ABI W^X hooks & 4-arg `jit_invoke`), `kahlua/vm_loop.asm` (pinned-reg hot loop), `cli/kahlua_host.asm` (standalone 6-ABI host CLI + built-in `luac`).

## Embedding Best Practices (`kahlua/lib.asm`)
- **Init & security**: Caller owns the 256 B `VmState` + contiguous heap buffer. Use `kahlua_init` for deterministic tests/VOPR; use **`kahlua_init_seeded`** with a 128-bit OS CSPRNG key in production (SipHash-1-3 hash-flood protection; `kahlua_set_hash_seed` rehashes live tables atomically). Always call `kahlua_destroy(vm)`.
- **GC & handles**: Root temporary GC pointers across allocations (`kahlua_gc_push_root`/`pop_roots`) or pin values across calls via `kahlua_ref`/`kahlua_get_ref`/`kahlua_unref`. Use `kahlua_gc_step(vm, budget)` for bounded frame pauses. `KVAL_HANDLE` metatable dispatch masks `aux & 0xFF` (`kind_tag`).
- **Fuel & limits**: Fuel is uncatchable across `pcall`. Tune runtime caps via `kahlua_set_limit(vm, KAHLUA_LIMIT_*, val)` (`STACK=65536`, `FRAMES=4096`, `CORO_DEPTH=200`, `MSGH_DEPTH=64`, `JIT_CODE=0`, `JIT_BYTES=0`; `0` = unlimited; `kahlua_get_limit` returns `UINT64_MAX` on invalid kind).
- **Async host coroutines**: Return `kahlua_yield(vm, nvals)` (`KAHLUA_HOST_YIELD = -2`) from a host callback; `kahlua_eval`/`call_*` returns `KAHLUA_ERR_YIELD = 5`. Resume out-of-order via `kahlua_last_yield_id` + `kahlua_resume` / `kahlua_resume_err` (or `kahlua_coro_resume`).
- **KBC1 bytecode**: Precompile with `kahlua_dump_kbc1[_ex]` (`strip=1` omits lines/names) and zero-copy load onto shared `PROT_READ` pages via `kahlua_load_kbc1` (verified; safe across VMs with different SipHash keys). `kahlua_eval` and `kahlua_load_buffer` auto-detect `"KBC1"` (deep-copying so input buffers can be freed).
- **W^X JIT slab**: Prefer `kahlua_set_jit_slab(vm, ptr, bytes, write_begin_fn, seal_fn)` over legacy per-proto `kahlua_set_jit_hooks`. `write_begin_fn(ptr, sz)` returns `0` on success; **`seal_fn(ptr, sz)` must return non-null `rx_ptr` on success and flush I-cache** (wrap `std/os/vm.asm` — `osvm.jit_seal` returns `0` on success and expects `*JitProcs` in `arg2` on Darwin!).

## Built-In Checking, Bytecode Compilation & Disassembly (No `luac` Needed)
Use `kahlua_host` directly instead of external `luac`:
- **Check** (`.lua` syntax/Lua 5.5/Tier 1 types or `.kbc` strict verifier): `./build/kahlua_host --check file1.lua file2.lua ...` (`-p`)
- **Compile to KBC1**: `./build/kahlua_host --compile [-s|--strip] [-o out.kbc|-] script.lua` (`-c`)
- **Disassemble**: `./build/kahlua_host -l script.lua` (or `-l -l` / `-ll` for constants & upvalues)
- **Run bytecode**: `./build/kahlua_host [--jit] script.kbc [args...]`
- **In Lua**: `string.dump(fn [, strip])` + `load(bin, name, "b")` (loaded root upvalues initialize to `nil`).

## Core Invariants (When Modifying Kahlua)
- **Struct ABI**: Keep `sizeof(VmState) == 256` and `sizeof(KProto) == 88`. `vm.small_bins[0..63]` layout: `2..17` small bins, `18..21` RNG, `22` host_ctx, `23..27` **GC-rooted** `*GCHdr`, `28..39` non-GC extension slots (SipHash, GC cursors, `JitSlab`, limits). Add new non-GC slots at `>= 40`.
- **Hot loop & GC**: Keep `kahlua/vm_loop.asm` static `assert` offsets synced with `src/core.hydro`. Any native dispatched in `src/vm.hydro` (like `NATIVE_LOAD`, `NATIVE_STRING_DUMP`) **must** `goto .slow` in `vm_loop.asm`. Preserve tri-color backward write barriers in `core.hydro`, `vm_loop.asm`, `jit_x64.hydro`, and `jit_a64.hydro`.
- **Read-only bytecode & JIT**: Never quicken `OP_FOR_LOOP` when `PROTO_IMM_RO` (`4`) is set. Never touch `x18` on ARM64 or `xmm6..15` on `win64_x64`; preserve `rdi`/`rsi` on `win64_x64` (`mat_loop` uses `[rbp-88]`, restore after `mat_loop` and before raising `rsp`). Keep native self-recursion clamped (`<= 512`).
- **Sapphire syntax**: In `do ... end` blocks, use one comparison per `if`/`while`, newlines inside `if ... then\n...\nend`, `if_abi` outside `contract`/`do`, AArch64 immediates `<= 4095`, and `clobbers abi.volatile, flags` on host routines calling Win64/Darwin OS APIs.

## Build & Verification
```bash
make hydro      # Recompile src/*.hydro -> kahlua/*.asm
make check      # Sapphire contract proof (6-ABI rt/jit_rt + 5-ABI full binaries; 0 findings)
make check-lua  # Self-check all Lua corpus files via kahlua_host --check
make test       # 20-test host_test + 26 Lua cases (x64 & ARM64 QEMU, interp & --jit) + CLI
make cli exe    # Build 5-target CLIs (ELF64/Mach-O/PE32+) & dual-arch pruned EXE1 images
```
Also verify ARM64 `host_test` when touching VM/GC/JIT/KBC1:
`sapphire build --target aapcs64 -o build/kahlua_test_arm64 tests/host_test.asm && qemu-aarch64 ./build/kahlua_test_arm64`
