// kahlua/kahlua_core.asm — Temporary Ruby compatibility shim (forwards to kahlua/core.asm)
// Remove once Ruby migrates to the public host API in `kahlua/lib.asm`.

// hydro: function kval_copy(dst: *u8, src: *u8)
// hydro: function kval_set_nil(dst: *u8)
// hydro: function kval_set_bool(dst: *u8, b: u32)
// hydro: function kval_set_int(dst: *u8, v: i64)
// hydro: function kval_set_float(dst: *u8, bits: u64)
// hydro: function kval_set_str(dst: *u8, s: *u8)
// hydro: function kval_set_table(dst: *u8, t: *u8)
// hydro: function kval_set_closure(dst: *u8, c: *u8)
// hydro: function kval_set_native(dst: *u8, id: u32)
// hydro: function kval_truthy(v: *u8): bool
// hydro: function kval_to_f64(v: *u8): (u64, bool)
// hydro: function kval_to_i64(v: *u8): (i64, bool)
// hydro: function gc_push_root(vm: *u8, obj: *u8)
// hydro: function gc_pop_roots(vm: *u8, n: u32)
// hydro: function gc_collect(vm: *u8)
// hydro: function kstr_new(vm: *u8, ptr: *const u8, len: u64): *u8
// hydro: function kstr_new_ext(vm: *u8, ptr: *const u8, len: u64): *u8
// hydro: function ktable_new(vm: *u8, nseq: u32, nrec: u32): *u8
// hydro: function ktable_get(t: *u8, key: *u8, out: *u8)
// hydro: function ktable_set(vm: *u8, t: *u8, key: *u8, val: *u8): i32
// hydro: function ktable_get_str(t: *u8, s: *u8, out: *u8)
// hydro: function ktable_set_str(vm: *u8, t: *u8, s: *u8, val: *u8): i32
// hydro: function ktable_get_int(t: *u8, idx: i64, out: *u8)
// hydro: function ktable_set_int(vm: *u8, t: *u8, idx: i64, val: *u8): i32
// hydro: function ktable_len(t: *u8): i64
// hydro: function ktable_next(t: *u8, key: *u8, out_k: *u8, out_v: *u8): i32
// hydro: function kval_tostring(vm: *u8, v: *u8): *u8
// hydro: function kval_tonumber(ptr: *const u8, len: u64, base: i64, out: *u8): bool

import "kahlua/core.asm" as impl

alias kval_copy      = impl.kval_copy
alias kval_set_nil   = impl.kval_set_nil
alias kval_set_bool  = impl.kval_set_bool
alias kval_set_int   = impl.kval_set_int
alias kval_set_float = impl.kval_set_float
alias kval_set_str   = impl.kval_set_str
alias kval_set_table = impl.kval_set_table
alias kval_set_closure = impl.kval_set_closure
alias kval_set_native  = impl.kval_set_native
alias kval_truthy    = impl.kval_truthy
alias kval_to_f64    = impl.kval_to_f64
alias kval_to_i64    = impl.kval_to_i64
alias gc_push_root   = impl.gc_push_root
alias gc_pop_roots   = impl.gc_pop_roots
alias gc_collect     = impl.gc_collect
alias kstr_new       = impl.kstr_new
alias kstr_new_ext   = impl.kstr_new_ext
alias ktable_new     = impl.ktable_new
alias ktable_get     = impl.ktable_get
alias ktable_set     = impl.ktable_set
alias ktable_get_str = impl.ktable_get_str
alias ktable_set_str = impl.ktable_set_str
alias ktable_get_int = impl.ktable_get_int
alias ktable_set_int = impl.ktable_set_int
alias ktable_len     = impl.ktable_len
alias ktable_next    = impl.ktable_next
alias kval_tostring  = impl.kval_tostring
alias kval_tonumber  = impl.kval_tonumber
