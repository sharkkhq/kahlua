// kahlua/kahlua_rt.asm — Temporary Ruby compatibility shim (forwards to kahlua/rt.asm)
// Remove once Ruby migrates to native Hydro f64 / public host API.

// hydro: function rt_f64_add(a: u64, b: u64): u64
// hydro: function rt_f64_sub(a: u64, b: u64): u64
// hydro: function rt_f64_mul(a: u64, b: u64): u64
// hydro: function rt_f64_div(a: u64, b: u64): u64
// hydro: function rt_i64_to_f64(a: i64): u64
// hydro: function rt_f64_to_i64(a: u64): i64
// hydro: function rt_f64_cmp(a: u64, b: u64): i64
// hydro: function rt_f64_floor(a: u64): u64
// hydro: function rt_f64_ceil(a: u64): u64

import "kahlua/rt.asm" as impl

alias rt_f64_add    = impl.rt_f64_add
alias rt_f64_sub    = impl.rt_f64_sub
alias rt_f64_mul    = impl.rt_f64_mul
alias rt_f64_div    = impl.rt_f64_div
alias rt_i64_to_f64 = impl.rt_i64_to_f64
alias rt_f64_to_i64 = impl.rt_f64_to_i64
alias rt_f64_cmp    = impl.rt_f64_cmp
alias rt_f64_floor  = impl.rt_f64_floor
alias rt_f64_ceil   = impl.rt_f64_ceil
