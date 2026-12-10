# Kahlua

**Kahlua** is a freestanding, zero-libc **Lua 5.5** virtual machine written in **Hydro** and portable dual-arch **Kyogre** assembly (`x86_64` + `aarch64`).

Built originally as the embedded scripting and customization engine for the [Ruby](https://github.com/sharkkhq/ruby) bare-metal OS shell and AI harness, Kahlua compiles cleanly into standalone Linux ELF64 binaries and strict W^X `GEX1` executables (`.exe`) with zero OS dependencies — the embedder simply hands Kahlua a contiguous heap buffer.

---

## Lua 5.5 Highlights

- **Contextual `global` declarations:** `global x, y = e1, e2`, `global <const> X = e`, `global *`, `global <const> *`, `global function f(...)`, lexical block scoping, runtime reinitialization error when `_ENV[name] ~= nil` (including `false`), and `global` remaining valid as an identifier/field outside declaration position (`global none` declares a normal variable named `none`).
- **Read-only `for`-loop control variables:** Numeric `for i = a, b [, c]` and the first variable of generic `for k, v in iter` are `<const>` (rejected at compile time even inside nested closures; 2nd+ generic-`for` variables remain mutable), with per-iteration upvalue closing.
- **Named vararg tables:** `function f(a, ...args)` binds `<const>` local `args` to a mutable table populated with `args[1..n]` and `args.n = n`, with mutations reflected in `...`.
- **`table.create(nseq [, nrec])`:** Pre-sized empty hybrid array+hash tables.
- **Zero-copy external strings:** `kahlua_new_ext_str(vm, ptr, len)` wraps static `.rodata` / `initrd` / read-only mappings without copying into the GC heap, using uniform FNV-1a hashing and content equality alongside heap strings.
- **Safety & Determinism:**
  - 16-byte tagged `KVal` (`nil`, `bool`, `i64`, `f64`, `str`, `table`, `closure`, `native`, opaque `handle`).
  - Stack bytecode VM with **uncatchable instruction fuel metering** (an infinite loop cannot hang the host even across `pcall`).
  - Coalescing free-list heap + stop-the-world mark-sweep GC inside a caller-supplied buffer.
  - Core stdlib: `print`, `tostring`, `tonumber`, `type`, `pairs`, `ipairs`, `next`, `select`, `pcall`, `error`, `assert`, `table.{create,insert,remove,concat}`, `string.{len,sub,find,lower,upper}`, `math.{abs,min,max,floor,ceil}`, plus `kahlua_register_native` / `kahlua_set_host_dispatch` host bindings.

---

## Layout

| Path | Role |
| :--- | :--- |
| `kahlua/kahlua_lib.asm` | Zero-byte-on-import public embedding API (`import "kahlua/kahlua_lib.asm" as kahlua`) |
| `kahlua/kahlua_rt.asm` | Dual-arch (`sysv_x64`/`aapcs64`) runtime: floor `//` & `%`, scalar IEEE-754 `f64`, memory & host-dispatch bridge |
| `kahlua/kahlua_core.hydro` | 16 B `KVal`, allocator, mark-sweep GC, heap + external strings, hybrid array+hash tables |
| `kahlua/kahlua_comp.hydro` | Lua 5.5 lexer & single-pass bytecode compiler (`global`, RO `for`, named varargs, closures/upvalues) |
| `kahlua/kahlua_std.hydro` | Built-in standard library & integer-ID host native dispatcher |
| `kahlua/kahlua_vm.hydro` | Stack bytecode VM, fuel metering, `pcall`/`error` unwinding |
| `tests/host_test.asm` | 19-test native Linux `x86_64` verification & GC stress suite |
| `tests/gex_smoke.asm` | Dual-arch (`x86_64` + `aarch64`) freestanding `GEX1` smoke target |

---

## Embedding API (`kahlua/kahlua_lib.asm`)

```asm
import "kahlua/kahlua_lib.asm" as klua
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

Requires [Kyogre](https://github.com/sharkkhq/kyogre) (`kyogre` + `hydro`):

```bash
make check   # Static dual-arch contract proof (183/183 PROVEN on sysv_x64 + aapcs64)
make test    # Build & run 19/19 native Linux x86_64 Lua 5.5 tests
make gex     # Build dual-arch (x86_64 + aarch64) freestanding GEX1 images
make hydro   # Recompile all .hydro modules to portable .asm
```

## License

MIT — see [`LICENSE`](LICENSE).
