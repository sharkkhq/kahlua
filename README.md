# Kahlua

**Kahlua** is a freestanding, zero-libc **Lua 5.5** virtual machine written in **Hydro** and portable dual-arch **Sapphire** assembly (`x86_64` + `aarch64`).

Built originally as the embedded scripting and customization engine for the [Ruby](https://github.com/sharkkhq/ruby) bare-metal OS shell and AI harness, Kahlua compiles cleanly into standalone Linux ELF64 binaries and strict W^X `EXE1` executables (`.exe`) with zero OS dependencies — the embedder simply hands Kahlua a contiguous heap buffer.

---

## Lua 5.5 Highlights

- **Contextual `global` declarations:** `global x, y = e1, e2`, `global <const> X = e`, `global *`, `global <const> *`, `global function f(...)`, lexical block scoping, runtime reinitialization error when `_ENV[name] ~= nil` (including `false`), and `global` remaining valid as an identifier/field outside declaration position (`global none` declares a normal variable named `none`).
- **Read-only `for`-loop control variables:** Numeric `for i = a, b [, c]` and the first variable of generic `for k, v in iter` are `<const>` (rejected at compile time even inside nested closures; 2nd+ generic-`for` variables remain mutable), with per-iteration upvalue closing.
- **Named vararg tables:** `function f(a, ...args)` binds `<const>` local `args` to a mutable table populated with `args[1..n]` and `args.n = n`, with mutations reflected in `...`.
- **`table.create(nseq [, nrec])`:** Pre-sized empty hybrid array+hash tables.
- **Zero-copy external strings:** `kahlua_new_ext_str(vm, ptr, len)` wraps static `.rodata` / `initrd` / read-only mappings without copying into the GC heap, using per-VM SipHash-1-3 hashing and content equality alongside heap strings.
- **Safety & Determinism:**
  - 16-byte tagged `KVal` (`nil`, `bool`, `i64`, `f64`, `str`, `table`, `closure`, `native`, opaque `handle`).
  - Stack bytecode VM with **uncatchable instruction fuel metering** (an infinite loop cannot hang the host even across `pcall`).
  - Segregated free-list heap + incremental tri-color GC inside a caller-supplied buffer.
  - Core stdlib: `print`, `tostring`, `tonumber`, `type`, `pairs`, `ipairs`, `next`, `select`, `pcall`, `error`, `assert`, `table.{create,insert,remove,concat}`, `string.{len,sub,find,lower,upper}`, `math.{abs,min,max,floor,ceil}`, plus `kahlua_register_native` / `kahlua_set_host_dispatch` host bindings.

---

## Layout

| Path | Role |
| :--- | :--- |
| `kahlua/lib.asm` | Zero-byte-on-import public embedding API |
| `kahlua/rt.asm`, `kahlua/jit_rt.asm`, `kahlua/vm_loop.asm` | Handwritten runtime, JIT hooks and VM hot loop |
| `src/*.hydro` | VM, compiler, allocator, GC, standard library, disassembler and JIT backends; generated assembly lives in `kahlua/` |
| `cli/kahlua_host.asm` | Standalone host CLI with Lua and KBC1 support |
| `tests/host_test.asm`, `tests/cases/` | Native embedding suite and Lua regression corpus |
| `tests/exe_smoke.asm` | Dual-arch freestanding `EXE1` smoke target |

---

## Embedding API (`kahlua/lib.asm`)

```asm
import "kahlua/lib.asm" as klua
// Emit `klua.rodata` in your rodata region and `klua.text` in your text region.
```

- `kahlua_init(vm_ptr, heap_ptr, heap_bytes) -> err` (`vm_ptr` size = `KAHLUA_VM_SIZE = 256` bytes)
- `kahlua_eval(vm_ptr, src_ptr, src_len, fuel, out_buf, out_cap) -> (out_len, err)`
- `kahlua_register_native(vm_ptr, name_ptr, name_len, native_id) -> err`
- `kahlua_set_host_dispatch(vm_ptr, dispatch_fn)`
- `kahlua_new_ext_str(vm_ptr, ptr, len) -> kstr_ptr`
- `kahlua_set_global_str(vm_ptr, name_ptr, name_len, kstr_ptr) -> err`

---

## Build & Verify

Use [Sapphire 2.0](https://github.com/sharkkhq/sapphire) with its matching stdlib and Hydro 0.3. Make looks on `PATH`, then in `../sapphire` and `~/Sharkk/sapphire`. Override `SAPPHIRE` and `HYDRO` for other installations. Linux x86-64 also needs `qemu-aarch64` for `make test`.

```bash
make -B hydro  # Regenerate tracked assembly after a toolchain upgrade
make check     # Verify runtime and executable contracts
make test      # Host API, interpreter, JIT and CLI tests
make cli exe   # Cross-build CLI runners and dual-arch EXE1 images
make host-cli  # Build the native build/kahlua_host

# With Sapphire on PATH, use the default manifest entry:
sapphire run -- -e 'print(21*2)'
sapphire build -t aapcs64 -o build/kahlua_host_arm64
```

Use an explicit ABI with `sapphire build`. Full CLI targets are `sysv_x64`, `aapcs64`, `darwin_x64`, `darwin_a64` and `win64_a64`. `win64_x64` is covered by the runtime contract checks only: the full VM still uses fifth and sixth register arguments unavailable on that ABI.

## License

MIT — see [`LICENSE`](LICENSE).
