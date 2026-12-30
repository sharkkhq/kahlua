// kahlua/lib.asm — Kahlua Lua 5.5 VM Public Embedding API
// Zero-byte-on-import (`region rodata` + `region text`) with zero-byte `alias` exports.
//
// Hydro Host FFI Declarations:
// hydro: const KAHLUA_VM_SIZE: u64 = 256
// hydro: const KAHLUA_VAL_SIZE: u64 = 16
// hydro: const KAHLUA_ERR_OK: i32 = 0
// hydro: const KAHLUA_ERR_COMP: i32 = 1
// hydro: const KAHLUA_ERR_RT: i32 = 2
// hydro: const KAHLUA_ERR_FUEL: i32 = 3
// hydro: const KAHLUA_ERR_OOM: i32 = 4
// hydro: const KAHLUA_ERR_YIELD: i32 = 5
// hydro: const KAHLUA_HOST_YIELD: i64 = -2
// hydro: const KAHLUA_TAG_NIL: u32 = 0
// hydro: const KAHLUA_TAG_BOOL: u32 = 1
// hydro: const KAHLUA_TAG_INT: u32 = 2
// hydro: const KAHLUA_TAG_FLOAT: u32 = 3
// hydro: const KAHLUA_TAG_STR: u32 = 4
// hydro: const KAHLUA_TAG_TABLE: u32 = 5
// hydro: const KAHLUA_TAG_CLOSURE: u32 = 6
// hydro: const KAHLUA_TAG_NATIVE: u32 = 7
// hydro: const KAHLUA_TAG_HANDLE: u32 = 8
// hydro: const KAHLUA_REF_NIL: i64 = 0
// hydro: const KAHLUA_LIMIT_STACK: u32 = 0
// hydro: const KAHLUA_LIMIT_FRAMES: u32 = 1
// hydro: const KAHLUA_LIMIT_CORO_DEPTH: u32 = 2
// hydro: const KAHLUA_LIMIT_MSGH_DEPTH: u32 = 3
// hydro: const KAHLUA_LIMIT_JIT_CODE: u32 = 4
// hydro: const KAHLUA_LIMIT_JIT_BYTES: u32 = 5
//
// hydro: function kahlua_init(vm: *u8, heap_ptr: *u8, heap_bytes: u64): i32
// hydro: function kahlua_init_seeded(vm: *u8, heap_ptr: *u8, heap_bytes: u64, k0: u64, k1: u64): i32
// hydro: function kahlua_set_hash_seed(vm: *u8, k0: u64, k1: u64): i32
// hydro: function kahlua_hash_bytes(vm: *const u8, ptr: *const u8, len: u32): u32
// hydro: function kahlua_destroy(vm: *u8)
// hydro: function kahlua_eval(vm: *u8, src_ptr: *const u8, src_len: u64, fuel: u64, out_buf: *u8, out_cap: u64): (u64, i32)
// hydro: function kahlua_register_native(vm: *u8, name_ptr: *const u8, name_len: u64, native_id: u32): i32
// hydro: function kahlua_set_host_dispatch(vm: *u8, dispatch_fn: u64)
// hydro: function kahlua_set_jit_hooks(vm: *u8, alloc_rw_fn: u64, seal_exec_fn: u64, free_fn: u64)
// hydro: function kahlua_set_jit_slab(vm: *u8, slab_ptr: *u8, slab_bytes: u64, write_begin_fn: u64, seal_exec_fn: u64): i32
// hydro: function kahlua_jit_cache_stats(vm: *const u8, out_used: *u64, out_cap: *u64, out_evictions: *u64)
// hydro: function kahlua_set_limit(vm: *u8, kind: u32, value: u64): i32
// hydro: function kahlua_get_limit(vm: *const u8, kind: u32): u64
// hydro: function kahlua_new_ext_str(vm: *u8, ptr: *const u8, len: u64): *u8
// hydro: function kahlua_set_global_str(vm: *u8, name_ptr: *const u8, name_len: u64, kstr_ptr: *u8): i32
// hydro: function kahlua_set_output(vm: *u8, out_buf: *u8, out_cap: u64)
// hydro: function kahlua_get_out_len(vm: *const u8): u64
// hydro: function kahlua_get_last_nret(vm: *const u8): u32
// hydro: function kahlua_get_result(vm: *const u8, idx: u32, out: *u8): bool
// hydro: function kahlua_call_global(vm: *u8, name_ptr: *const u8, name_len: u64, args: *const u8, nargs: u32, fuel: u64): i32
// hydro: function kahlua_slot_ptr(vm: *u8, idx: u32): *u8
// hydro: function kahlua_get_global(vm: *u8, name_ptr: *const u8, name_len: u64, out: *u8): bool
// hydro: function kahlua_set_global(vm: *u8, name_ptr: *const u8, name_len: u64, val: *const u8): i32
// hydro: function kahlua_val_tag(v: *const u8): u32
// hydro: function kahlua_val_as_bool(v: *const u8): bool
// hydro: function kahlua_val_as_int(v: *const u8): i64
// hydro: function kahlua_val_as_float(v: *const u8): u64
// hydro: function kahlua_val_as_str(v: *const u8): (*const u8, u64)
// hydro: function kahlua_val_as_table(v: *const u8): *u8
// hydro: function kahlua_val_set_nil(dst: *u8)
// hydro: function kahlua_val_set_bool(dst: *u8, b: u32)
// hydro: function kahlua_val_set_int(dst: *u8, v: i64)
// hydro: function kahlua_val_set_float(dst: *u8, bits: u64)
// hydro: function kahlua_val_set_str(vm: *u8, dst: *u8, ptr: *const u8, len: u64): bool
// hydro: function kahlua_val_set_table(dst: *u8, t: *u8)
// hydro: function kahlua_table_new(vm: *u8, nseq: u32, nrec: u32): *u8
// hydro: function kahlua_table_get_cstr(t: *u8, key_ptr: *const u8, key_len: u64, out: *u8): bool
// hydro: function kahlua_table_set_cstr(vm: *u8, t: *u8, key_ptr: *const u8, key_len: u64, val: *const u8): i32
// hydro: function kahlua_table_get_int(t: *u8, idx: i64, out: *u8)
// hydro: function kahlua_table_set_int(vm: *u8, t: *u8, idx: i64, val: *const u8): i32
// hydro: function kahlua_table_len(t: *u8): i64
// hydro: function kahlua_gc_push_root(vm: *u8, obj: *u8)
// hydro: function kahlua_gc_pop_roots(vm: *u8, n: u32)
// hydro: function kahlua_gc_step(vm: *u8, work_budget: u64): i32
// hydro: function kahlua_gc_collect(vm: *u8)
// hydro: function kahlua_gc_last_work(vm: *const u8): u64
// hydro: function kahlua_call_val(vm: *u8, fn_val: *const u8, args: *const u8, nargs: u32, fuel: u64): i32
// hydro: function kahlua_call_ref(vm: *u8, ref_id: i64, args: *const u8, nargs: u32, fuel: u64): i32
// hydro: function kahlua_ref(vm: *u8, val: *const u8): i64
// hydro: function kahlua_unref(vm: *u8, ref_id: i64)
// hydro: function kahlua_get_ref(vm: *const u8, ref_id: i64, out_val: *u8): bool
// hydro: function kahlua_set_host_ctx(vm: *u8, ctx: *u8)
// hydro: function kahlua_get_host_ctx(vm: *const u8): *u8
// hydro: function kahlua_val_set_handle(v: *u8, aux: u32, data: u64)
// hydro: function kahlua_val_as_handle(v: *const u8): (u32, u64)
// hydro: function kahlua_set_handle_mt(vm: *u8, aux: u32, mt_tbl: *u8): i32
// hydro: function kahlua_get_handle_mt(vm: *const u8, aux: u32): *u8
// hydro: function kahlua_load_buffer(vm: *u8, src_ptr: *const u8, src_len: u64, name_ptr: *const u8, name_len: u64, out_val: *u8): i32
// hydro: function kahlua_dump_kbc1(vm: *u8, fn_val: *const u8, out_buf: *u8, out_cap: u64): (u64, i32)
// hydro: function kahlua_dump_kbc1_ex(vm: *u8, fn_val: *const u8, strip: u32, out_buf: *u8, out_cap: u64): (u64, i32)
// hydro: function kahlua_load_kbc1(vm: *u8, buf_ptr: *const u8, buf_len: u64, out_val: *u8): i32
// hydro: function kahlua_disasm_proto(vm: *u8, fn_val: *const u8, verbose: u32, out_buf: *u8, out_cap: u64): (u64, i32)
// hydro: function kahlua_yield(vm: *u8, nvals: u32): i64
// hydro: function kahlua_last_yield_id(vm: *const u8): i64
// hydro: function kahlua_get_fuel(vm: *const u8): u64
// hydro: function kahlua_resume(vm: *u8, yield_id: i64, args: *const u8, nargs: u32, fuel: u64): i32
// hydro: function kahlua_resume_err(vm: *u8, yield_id: i64, err_val: *const u8, fuel: u64): i32
// hydro: function kahlua_coro_resume(vm: *u8, coro_val: *const u8, args: *const u8, nargs: u32, fuel: u64): i32

import "std/mem_simd.hydro" as smem
import "std/scan.hydro" as sscan
import "std/math/f64_bits.hydro" as mf64
import "std/parse.hydro" as sparse
import "std/alloc/seg.hydro" as seg
import "std/hash/siphash.hydro" as siphash
import "kahlua/rt.asm" as rt
import "kahlua/core.asm" as core
import "kahlua/std.asm" as std
import "kahlua/comp.asm" as comp
import "kahlua/jit_rt.asm" as jit_rt
if_arch x86
    import "kahlua/jit_x64.asm" as jit_x64
elseif_arch aarch64
    import "kahlua/jit_a64.asm" as jit_a64
end
import "kahlua/vm.asm" as vm
import "kahlua/disasm.asm" as disasm
import "kahlua/vm_loop.asm" as vm_loop

KAHLUA_VM_SIZE     = 256
KAHLUA_VAL_SIZE    = 16

KAHLUA_ERR_OK      = 0
KAHLUA_ERR_COMP    = 1
KAHLUA_ERR_RT      = 2
KAHLUA_ERR_FUEL    = 3
KAHLUA_ERR_OOM     = 4
KAHLUA_ERR_YIELD   = 5
KAHLUA_HOST_YIELD  = -2

KAHLUA_TAG_NIL     = 0
KAHLUA_TAG_BOOL    = 1
KAHLUA_TAG_INT     = 2
KAHLUA_TAG_FLOAT   = 3
KAHLUA_TAG_STR     = 4
KAHLUA_TAG_TABLE   = 5
KAHLUA_TAG_CLOSURE = 6
KAHLUA_TAG_NATIVE  = 7
KAHLUA_TAG_HANDLE  = 8

KAHLUA_REF_NIL          = 0

KAHLUA_LIMIT_STACK      = 0
KAHLUA_LIMIT_FRAMES     = 1
KAHLUA_LIMIT_CORO_DEPTH = 2
KAHLUA_LIMIT_MSGH_DEPTH = 3
KAHLUA_LIMIT_JIT_CODE   = 4
KAHLUA_LIMIT_JIT_BYTES  = 5

// Zero-byte public API aliases
alias kahlua_init              = vm.kahlua_vm_init
alias kahlua_init_seeded       = vm.kahlua_vm_init_seeded
alias kahlua_set_hash_seed     = core.kahlua_vm_set_hash_seed
alias kahlua_hash_bytes        = core.kstr_hash
alias kahlua_destroy           = core.kahlua_vm_destroy
alias kahlua_eval              = vm_loop.kahlua_vm_eval
alias kahlua_register_native   = vm.kahlua_vm_register_native
alias kahlua_set_host_dispatch = vm.kahlua_vm_set_host_dispatch
alias kahlua_set_jit_hooks     = vm.kahlua_vm_set_jit_hooks
alias kahlua_set_jit_slab      = core.kahlua_vm_set_jit_slab
alias kahlua_jit_cache_stats   = core.kahlua_vm_jit_cache_stats
alias kahlua_set_limit         = core.kahlua_vm_set_limit
alias kahlua_get_limit         = core.kahlua_vm_get_limit
alias kahlua_new_ext_str       = vm.kahlua_vm_new_ext_str
alias kahlua_set_global_str    = vm.kahlua_vm_set_global_str
alias kahlua_set_output        = core.kahlua_vm_set_output
alias kahlua_get_out_len       = core.kahlua_vm_get_out_len
alias kahlua_get_last_nret     = core.kahlua_vm_get_last_nret
alias kahlua_get_result        = core.kahlua_vm_get_result
alias kahlua_call_global       = vm_loop.kahlua_vm_call_global
alias kahlua_slot_ptr          = core.kahlua_vm_slot_ptr
alias kahlua_get_global        = core.kahlua_vm_get_global
alias kahlua_set_global        = core.kahlua_vm_set_global
alias kahlua_val_tag           = core.kval_tag
alias kahlua_val_as_bool       = core.kval_as_bool
alias kahlua_val_as_int        = core.kval_as_int
alias kahlua_val_as_float      = core.kval_as_float
alias kahlua_val_as_str        = core.kval_as_str
alias kahlua_val_as_table      = core.kval_as_table
alias kahlua_val_set_nil       = core.kval_set_nil
alias kahlua_val_set_bool      = core.kval_set_bool
alias kahlua_val_set_int       = core.kval_set_int
alias kahlua_val_set_float     = core.kval_set_float
alias kahlua_val_set_str       = core.kval_set_cstr
alias kahlua_val_set_table     = core.kval_set_table
alias kahlua_table_new         = core.ktable_new
alias kahlua_table_get_cstr    = core.ktable_get_cstr
alias kahlua_table_set_cstr    = core.ktable_set_cstr
alias kahlua_table_get_int     = core.ktable_get_int
alias kahlua_table_set_int     = core.ktable_set_int
alias kahlua_table_len         = core.ktable_len
alias kahlua_gc_push_root      = core.gc_push_root
alias kahlua_gc_pop_roots      = core.gc_pop_roots
alias kahlua_gc_step           = core.kahlua_vm_gc_step
alias kahlua_gc_collect        = core.gc_collect
alias kahlua_gc_last_work      = core.kahlua_vm_gc_last_work
alias kahlua_call_val          = vm_loop.kahlua_vm_call_val
alias kahlua_call_ref          = vm_loop.kahlua_vm_call_ref
alias kahlua_ref               = core.kahlua_vm_ref
alias kahlua_unref             = core.kahlua_vm_unref
alias kahlua_get_ref           = core.kahlua_vm_get_ref
alias kahlua_set_host_ctx      = core.kahlua_vm_set_host_ctx
alias kahlua_get_host_ctx      = core.kahlua_vm_get_host_ctx
alias kahlua_val_set_handle    = core.kval_set_handle
alias kahlua_val_as_handle     = core.kval_as_handle
alias kahlua_set_handle_mt     = core.kahlua_vm_set_handle_mt
alias kahlua_get_handle_mt     = core.kahlua_vm_get_handle_mt
alias kahlua_load_buffer       = vm.kahlua_vm_load_buffer
alias kahlua_dump_kbc1         = vm.kahlua_vm_dump_kbc1
alias kahlua_dump_kbc1_ex      = vm.kahlua_vm_dump_kbc1_ex
alias kahlua_load_kbc1         = vm.kahlua_vm_load_kbc1
alias kahlua_disasm_proto      = disasm.kahlua_vm_disasm_proto
alias kahlua_yield             = core.kahlua_vm_yield
alias kahlua_last_yield_id     = core.kahlua_vm_last_yield_id
alias kahlua_get_fuel          = core.kahlua_vm_get_fuel
alias kahlua_resume            = vm_loop.kahlua_vm_resume
alias kahlua_resume_err        = vm_loop.kahlua_vm_resume_err
alias kahlua_coro_resume       = vm_loop.kahlua_vm_coro_resume

region rodata, align=16
    emit rt.rodata
    emit sscan.rodata
    emit core.rodata
end

region text
    emit vm_loop.text
    emit vm.text
    emit disasm.text
    if_arch x86
        emit jit_x64.text
    elseif_arch aarch64
        emit jit_a64.text
    end
    emit jit_rt.text
    emit comp.text
    emit std.text
    emit core.text
    emit rt.text
    emit smem.text
    emit sscan.text
    emit sscan.text_simd
    emit mf64.text
    emit sparse.text
    emit sparse.text_fp
    emit seg.text
    emit siphash.text
end
