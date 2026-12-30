# Less handwritten Sapphire, more Hydro

Move portable decisions into Hydro. Keep Sapphire where it controls executable
layout, proves an ABI boundary, or produces measurably better machine code.
Count handwritten code removed, not generated `.asm` files. The compiler, GC,
standard library, slow interpreter and both JIT emitters are already Hydro.

## Start outside the VM

- [ ] **Pilot: case directives in `tests/run_cases.asm`.** Move `parse_directives`
  and its string and number handling to Hydro. Pass a source slice in and return
  expectations that borrow from it. Compare both runners on the same corpus,
  including missing directives, expected errors and deliberately failing cases.
  Then move case sorting, result comparison and reporting. Keep process startup
  and the `--no-prune` workaround until AArch64 works with pruning enabled.
- [ ] **CLI policy in `cli/kahlua_host.asm`.** Start with `classify_flag`, fuel
  parsing and chunk names. Have Hydro turn `argv` into one execution plan for
  run, check, list or compile. Preserve `--`, script arguments, stdin, `-ll`,
  stripping, conflicting output destinations, diagnostics and exit codes.
  Then move `host_main` and the load/list/dump sequence. Leave executable
  headers, `_start`, OS imports and segment layout in the launcher.
- [ ] **Host bindings in `cli/kahlua_host.asm`.** Move registration, argument
  validation, package search paths and Lua result construction one binding at
  a time. Call typed stdlib APIs where possible; keep narrow adapters for OS
  calls and callbacks. Never pull host services into `kahlua/lib.asm`.
- [ ] **Embedding tests in `tests/host_test.asm`.** Move fixtures, repeated VM
  setup and semantic assertions to a Hydro client of the public API. Keep an
  independent Sapphire caller for register preservation, stack arguments,
  multiple returns and callbacks. Keep `tests/exe_smoke.asm` small enough to
  catch accidental dependencies. Leave timing instructions and process
  measurement in assembly unless changing them improves the measurement.

## Shrink the runtime boundary

- [ ] **Delete forwarding code before translating it.** In `kahlua/rt.asm`,
  `rt_memcpy`, `rt_find_byte`, `rt_scan_i64` and `rt_seg_alloc` already tail-call
  stdlib routines. Try direct typed imports or zero-byte aliases. Check signatures,
  contract coverage, region emission and pruned size before removing a wrapper.
  Retire the four `kahlua/kahlua_*.asm` compatibility shims only after Ruby has
  migrated its imports. Keep `kahlua/lib.asm` as the zero-byte public facade.
- [ ] **Move arithmetic semantics, not instruction sequences.** Start with Lua
  floor division and modulo over the existing primitives. Compare mixed signs,
  zero divisors and `INT64_MIN / -1` with the current VM. Replace float helpers
  with Hydro or stdlib equivalents only after checking bit transport, NaNs,
  signed zero, infinities and conversion boundaries on both architectures.
- [ ] **Move embedding orchestration out of `kahlua/vm_loop.asm`.** The eval,
  call and resume wrappers repeat setup, `vm_run_fast` and finish logic. Put
  that sequence in Hydro behind a typed fast-loop entry, avoiding a circular
  import. Preserve each wrapper's error and yield handling, not just success.
  Verify fifth and sixth arguments on the Win64 x64 stack, including shadow
  space, before claiming full `win64_x64` support. Runtime checks alone do
  not exercise the full VM.
- [ ] **Reduce `kahlua/jit_rt.asm` only with equivalent typed indirect calls.**
  Prove callback arguments, nonvolatile registers and both `jit_invoke` results
  across all six ABIs. Preserve W^X transitions, the seal callback's returned
  executable address and instruction-cache synchronization. Keep the bridge
  if Hydro cannot express or verify that contract.

## Last experiment: the dispatch loop

- [ ] Compare cold branches in `kahlua/vm_loop.asm` with `vm_step_slow` in
  `src/vm.hydro`. Reuse existing semantics where possible. Move one branch at
  a time, checking the saved PC, fuel charge, error path and frame reload after
  allocation or yield. Preserve GC roots, write barriers and read-only KBC1
  bytecode. Do not add another permanent opcode implementation.
- [ ] Prototype Hydro dispatch separately. Inspect generated x64 and AArch64
  code for spills of VM, PC, base, frame and fuel. Compare native interpreter
  and JIT runs on `bench/workloads/` against the same revision and toolchain
  without the change. Record repeated timings and text size; use QEMU for
  correctness, not speed. If dispatch regresses beyond run-to-run noise,
  keep the pinned loop and document the code-generation limitation.

## Acceptance for each move

1. Add a focused behavior comparison before deleting the old path. Keep the
   public ABI (`VmState` 256 bytes, `KProto` 88 bytes), zero-libc embedding and
   zero-byte imports intact.
2. Wire Hydro sources and dependencies into `Makefile`, regenerate with
   `make hydro`, and commit generated assembly with its source. Remove obsolete
   declarations and duplicate implementations in the same change.
3. Run the affected tests, then `make check test cli exe`. For host changes,
   also build `cli/kahlua_host.asm` explicitly for all five full CLI targets:
   `make cli` builds `tests/cli.asm`, not the standalone host. For VM changes,
   run `tests/host_test.asm` on both Linux architectures, including AArch64
   under QEMU when developing on x64.
