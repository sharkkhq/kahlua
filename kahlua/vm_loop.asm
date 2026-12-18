// kahlua/vm_loop.asm — Pinned-Register Portable Dual-Arch (sysv_x64 + aapcs64) Register VM Hot Loop
// Pins vm, pc_ptr, base_ptr, frame_ptr, and fuel in abi.s0..s4 with zero stack spills in hot opcodes.
// Delegates cold/complex opcodes (tables, GC, closures, floats, natives, errors) to vm.vm_step_slow.

import "kahlua/rt.asm" as rt
import "kahlua/core.asm" as core
import "kahlua/std.asm" as std
import "kahlua/vm.asm" as vm
import "kahlua/jit_rt.asm" as jrt
if_arch x86
    import "kahlua/jit_x64.asm" as jit
elseif_arch aarch64
    import "kahlua/jit_a64.asm" as jit
end

// ABI offset assertions (verified statically against core.asm)
assert core.VmState.gc_all == 24
assert core.VmState.gc_used == 32
assert core.VmState.gc_threshold == 40
assert core.VmState.gc_paused == 48
assert core.VmState.err_kind == 52
assert core.VmState.stack == 56
assert core.VmState.frames == 64
assert core.VmState.env == 80
assert core.VmState.open_upvals == 88
assert core.VmState.out_len == 112
assert core.VmState.fuel == 120
assert core.VmState.stack_top == 136
assert core.VmState.frame_count == 140
assert core.VmState.last_nret == 148
assert core.VmState.gc_gray == 184
assert core.VmState.stack_cap == 192
assert core.VmState.frame_cap == 196
assert core.VmState.gc_phase == 204
assert core.VmState.gc_white == 205
assert core.VmState.jit_alloc_fn == 208
assert core.VmState.jit_seal_fn == 216
assert core.VmState.small_bins == 232
assert core.VmState.c_nny == 244
assert core.VmState.coro_depth == 246
assert core.VmState.running_coro == 248
assert core.KCoro.stack == 16
assert core.KCoro.frames == 24
assert core.KCoro.open_upvals == 32
assert core.KCoro.caller == 40
assert core.KCoro.gray_next == 48
assert core.KCoro.stack_top == 56
assert core.KCoro.stack_cap == 60
assert core.KCoro.frame_count == 64
assert core.KCoro.frame_cap == 68
assert core.KCoro.last_nret == 72
assert core.KCoro.c_nny == 76
assert core.KCoro.yield_base == 80
assert core.KCoro.yield_nret == 84
assert core.KCoro.status == 88
assert core.KCoro.started == 89
assert core.KCoro.yield_pcall == 90
assert core.KCoro.is_main == 91
assert core.KCoro.yield_rwant == 92
assert core.KCoro.SIZE == 96
assert core.JitSlab.lru_clock == 24
assert core.JitSlab.nodes == 48
assert core.JitSlab.node_len == 68
assert core.JitSlabNode.SIZE == 48
assert core.JitSlabNode.last_used == 16
assert core.CallFrame.SIZE == 48
assert core.CallFrame.closure == 0
assert core.CallFrame.vararg_tab == 8
assert core.CallFrame.pc == 16
assert core.CallFrame.base == 20
assert core.CallFrame.func_slot == 24
assert core.CallFrame.ret_want == 28
assert core.CallFrame.is_pcall == 32
assert core.CallFrame.num_locals == 36
assert core.CallFrame.msgh_slot == 40
assert core.KClosure.proto == 16
assert core.KClosure.upvals == 24
assert core.KClosure.gray_next == 32
assert core.KClosure.inline_uv == 40
assert core.KClosure.env == 48
assert core.KClosure.SIZE == 56
assert core.KUpval.v == 16
assert core.KUpval.next_open == 24
assert core.KUpval.closed == 32
assert core.KUpval.gray_next == 48
assert core.KUpval.SIZE == 56
assert core.KProtoImm.code == 0
assert core.KProtoImm.upval_info == 16
assert core.KProtoImm.proto_len == 32
assert core.KProtoImm.upval_len == 36
assert core.KProtoImm.num_params == 40
assert core.KProtoImm.flags == 44
assert core.KProtoImm.max_stack == 48
assert core.KProto.imm == 16
assert core.KProto.consts == 24
assert core.KProto.protos == 32
assert core.KProto.gray_next == 40
assert core.KProto.jit_code == 64
assert core.KProto.hot_count == 72
assert core.KProto.jit_size == 76
assert core.KUpval.v == 16
assert core.KUpval.next_open == 24
assert core.KUpval.closed == 32
assert core.KUpval.gray_next == 48
assert core.KTable.arr == 16
assert core.KTable.entries == 24
assert core.KTable.arr_cap == 32
assert core.KTable.hash_cap == 36
assert core.KTable.hash_used == 40
assert core.KTable.hash_live == 44
assert core.KTable.gray_next == 48
assert core.KTable.metatable == 56
assert core.KTable.hash_key == 64
assert core.KTable.SIZE == 72
assert core.KStr.len == 16
assert core.KStr.hash == 20
assert core.KStr.ptr == 24

KVAL_NIL     = 0
KVAL_BOOL    = 1
KVAL_INT     = 2
KVAL_FLOAT   = 3
KVAL_STR     = 4
KVAL_TABLE   = 5
KVAL_CLOSURE = 6
KVAL_NATIVE  = 7
KVAL_THREAD  = 9
KVAL_TOMB    = 0xFFFFFFFF
NATIVE_PRINT       = 1
NATIVE_TOSTRING    = 2
NATIVE_IPAIRS_ITER = 7
NATIVE_NEXT        = 8
NATIVE_PCALL       = 10
NATIVE_TABLE_INSERT = 21
NATIVE_TABLE_REMOVE = 22
NATIVE_TABLE_SORT  = 27
NATIVE_MATH_ABS    = 40
NATIVE_MATH_FLOOR  = 43
NATIVE_MATH_CEIL   = 44
NATIVE_MATH_SQRT   = 48
NATIVE_SETMETATABLE = 50
NATIVE_XPCALL      = 52
NATIVE_MATH_SIN    = 56
NATIVE_MATH_COS    = 57
NATIVE_STRING_GSUB = 80
NATIVE_LOAD        = 81
NATIVE_CORO_CREATE = 83
NATIVE_CORO_RESUME = 84
NATIVE_CORO_YIELD  = 85
NATIVE_CORO_WRAP   = 87
NATIVE_REQUIRE     = 90
NATIVE_STRING_DUMP = 92

contract vm_run_fast
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract kahlua_vm_eval
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile, flags
    stack_net 0
end

contract kahlua_vm_call_global
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract kahlua_vm_call_val
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract kahlua_vm_call_ref
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract kahlua_vm_resume
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract kahlua_vm_resume_err
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract kahlua_vm_coro_resume
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract vm_jit_compile
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

region text

// vm_run_fast(a0=vm, a1=stop_fc) -> r0 (0=OK, -1=ERR)
align 16
vm_run_fast:
    do
        let s_vm @ abi.s0, s_pc @ abi.s1, s_base @ abi.s2, s_fr @ abi.s3, s_fuel @ abi.s4, s_jt @ abi.s5
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(stop_fc: u64, code_base: u64, consts: u64, nat_slot: u64, entry_fuel: u64), align 16
            s_vm := a0
            mem64[stack + frame.stop_fc] = a1
            s_fuel = mem64[s_vm + 120]
            addr @s_jt, vm_run_fast__jt
            // Register vm_run_fast & JIT loop helpers in vm.small_bins[40, 54, 55]
            t0 = mem64[s_vm + 232]
            if t0 ~= 0 then
                addr @t1, vm_run_fast
                mem64[t0 + 320] = t1
                addr @t1, core.jit_mm_binop_2field_loop
                mem64[t0 + 432] = t1
                addr @t1, core.jit_coro_pingpong_loop
                mem64[t0 + 440] = t1
            end

        _vrf_reload_frame:
            t0 = mem32[s_vm + 140]          // vm.frame_count
            t1 = mem64[stack + frame.stop_fc]
            if t0 <=u t1 then
                mem64[s_vm + 120] = s_fuel
                r0 = 0
                goto _vrf_done
            end
            // s_fr = vm.frames + (frame_count - 1) * 48
            t0 -= 1
            t1 = 48
            t0 *= t1
            s_fr = mem64[s_vm + 64]
            s_fr += t0

            // s_base = vm.stack + (fr.base << 4)
            t0 = mem32[s_fr + 20]           // fr.base
            t0 <<= 4
            s_base = mem64[s_vm + 56]
            s_base += t0

            // cl = fr.closure, p = cl.proto, imm = p.imm
            t0 = mem64[s_fr + 0]            // cl
            t0 = mem64[t0 + 16]             // p = cl.proto
            a0 = mem64[t0 + 24]             // p.consts
            mem64[stack + frame.consts] = a0
            t0 = mem64[t0 + 16]             // imm = p.imm
            t1 = mem64[t0 + 0]              // imm.code
            mem64[stack + frame.code_base] = t1

            // s_pc = p.code + (fr.pc << 2)
            a1 = mem32[s_fr + 16]           // fr.pc
            a1 <<= 2
            s_pc := t1
            s_pc += a1

        _vrf_dispatch:
            a0 = mem32[s_pc]                // instr
            s_pc += 4
            t0 := a0
            t0 &= 0x3F                      // op (verified < 59; 59..63 -> _vrf_slow)
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_MOVE: R(A) = R(B) ----
        _vrf_op_move:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base                    // &R(B)
            t0 = mem64[a2 + 0]
            t1 = mem64[a2 + 8]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_LOAD_BOOL: R(A) = (B != 0); if C != 0 then pc++ ----
        _vrf_op_load_bool:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            if a2 ~= 0 then
                t1 = 1
            else
                t1 = 0
            end
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            a3 := a0
            a3 >>= 24
            if a3 ~= 0 then
                s_pc += 4
            end
            goto _vrf_dispatch

        // ---- OP_LOAD_I: R(A) = sext16(sBx) ----
        _vrf_op_load_i:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            a2 := a0
            a2 = sext32(a2)
            a2 >>>= 16                      // sext16(sBx) as i64!
            t0 = KVAL_INT
            mem64[a1 + 0] = t0              // tag=2, aux=0
            mem64[a1 + 8] = a2
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_LOAD_K: R(A) = K(Bx) ----
        _vrf_op_load_k:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            a2 := a0
            a2 >>= 16
            a2 <<= 4
            a3 = mem64[stack + frame.consts]
            a2 += a3
            t0 = mem64[a2 + 0]
            t1 = mem64[a2 + 8]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_GET_UPVAL: R(A) = *upval(Bx) ----
        _vrf_op_get_upval:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            a2 := a0
            a2 >>= 16                       // Bx
            t0 = mem64[s_fr + 0]            // cl
            t0 = mem64[t0 + 24]             // cl.upvals
            a2 <<= 3
            a2 += t0
            a3 = mem64[a2]                  // uv: *KUpval
            t0 = mem64[a3 + 16]             // uv.v: *KVal
            a4 = mem64[t0 + 0]
            a5 = mem64[t0 + 8]
            mem64[a1 + 0] = a4
            mem64[a1 + 8] = a5
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_SET_UPVAL: *upval(Bx) = R(A) (with inline GC backward barrier!) ----
        _vrf_op_set_upval:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            a2 := a0
            a2 >>= 16                       // Bx
            t0 = mem64[s_fr + 0]            // cl
            t0 = mem64[t0 + 24]             // cl.upvals
            a2 <<= 3
            a2 += t0
            a3 = mem64[a2]                  // uv: *KUpval
            t0 = mem64[a3 + 16]             // uv.v: *KVal
            a4 = mem64[a1 + 0]
            a5 = mem64[a1 + 8]
            mem64[t0 + 0] = a4
            mem64[t0 + 8] = a5
            t0 := a4
            t0 &= 0xFF                      // val.tag
            if t0 >=u KVAL_STR then
                t0 = mem8[a3 + 9]           // uv.gc.marked
                if t0 == 3 then             // GC_BLACK
                    t1 = mem8[s_vm + 204]   // vm.gc_phase
                    if t1 == 1 then         // GC_PROPAGATE
                        t0 = 2              // GC_GRAY
                        mem8[a3 + 9] = t0
                        t1 = mem64[s_vm + 184]
                        mem64[a3 + 48] = t1
                        mem64[s_vm + 184] = a3
                    end
                end
            end
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_CLOSE: close open upvals >= R(Bx) (sorted-list O(1) fast path!) ----
        _vrf_op_close:
            a3 = mem64[s_vm + 88]           // uv = vm.open_upvals (sorted descending by uv.v)
            if a3 == 0 then
                goto _vrf_dispatch
            end
            a1 := a0
            a1 >>= 16                       // Bx
            a1 <<= 4
            a1 += s_base                    // lvl_ptr = &R(Bx)
            a4 = mem64[a3 + 16]             // uv.v: *KVal
            if a4 <u a1 then
                goto _vrf_dispatch
            end
            t0 = mem64[a3 + 24]             // uv.next_open
            if t0 ~= 0 then
                t1 = mem64[t0 + 16]         // next uv.v
                if t1 >=u a1 then
                    goto _vrf_slow              // >= 2 upvals to close
                end
            end
            t0 = mem64[a4 + 0]
            t1 = mem64[a4 + 8]
            mem64[a3 + 32] = t0             // uv.closed[0..7]
            mem64[a3 + 40] = t1             // uv.closed[8..15]
            t1 := a3
            t1 += 32                        // &uv.closed
            mem64[a3 + 16] = t1             // uv.v = &uv.closed
            t1 = mem64[a3 + 24]             // uv.next_open
            mem64[s_vm + 88] = t1           // vm.open_upvals = uv.next_open
            t1 = 0
            mem64[a3 + 24] = t1             // uv.next_open = nil
            // Incremental GC backward barrier on closed KUpval (a3)
            t0 = mem8[a3 + 9]               // uv.gc.marked
            if t0 == 3 then                 // GC_BLACK
                t1 = mem8[s_vm + 204]       // vm.gc_phase
                if t1 == 1 then             // GC_PROPAGATE
                    t0 = 2                  // GC_GRAY
                    mem8[a3 + 9] = t0
                    t1 = mem64[s_vm + 184]  // vm.gc_gray
                    mem64[a3 + 48] = t1     // uv.gray_next = vm.gc_gray
                    mem64[s_vm + 184] = a3  // vm.gc_gray = uv
                end
            end
            goto _vrf_dispatch

        // ---- OP_GET_GLOBAL: R(A) = _ENV[K(Bx)] (linear-probe string hash fast path!) ----
        _vrf_op_get_global:
            a1 := a0
            a1 >>= 16                       // Bx
            a1 <<= 4
            a2 = mem64[stack + frame.consts]
            a1 += a2                        // &K(Bx)
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_STR then
                goto _vrf_slow
            end
            a2 = mem64[a1 + 8]              // kstr: *KStr
            a3 = mem64[s_fr + 0]            // cl: *KClosure
            a3 = mem64[a3 + 48]             // cl.env: *KTable
            if a3 == 0 then
                a3 = mem64[s_vm + 80]       // fallback vm.env
            end
            t0 = mem32[a3 + 36]             // env.hash_cap
            if t0 == 0 then
                goto _vrf_slow
            end
            a1 := t0
            a1 -= 1                         // mask = hcap - 1
            a5 = mem32[a2 + 20]             // kh = kstr.hash
            a5 &= a1                        // idx = kh & mask
            a4 := a5
            a4 <<= 5                        // idx * 32
            t0 = mem64[a3 + 24]             // env.entries
            a4 += t0                        // ent = &env.entries[idx]
            // Probe #0 fast check (0 stack traffic on direct pointer hit)
            t0 = mem32[a4 + 0]
            if t0 == KVAL_STR then
                t1 = mem64[a4 + 8]
                if t1 == a2 then
                    goto _vrf_gg_hit
                end
            end
            t0 = 16
            mem64[stack + frame.nat_slot] = t0
        _vrf_gg_probe:
            t0 = mem32[a4 + 0]              // ent.key.tag
            if t0 == KVAL_NIL then
                goto _vrf_slow
            end
            if t0 == KVAL_STR then
                t0 = mem64[a4 + 8]          // ek: *KStr
                if t0 == a2 then
                    goto _vrf_gg_hit
                end
                t1 = mem32[t0 + 20]         // ek.hash
                a4 = mem32[a2 + 20]         // kstr.hash
                if t1 == a4 then
                    t1 = mem32[t0 + 16]     // ek.len
                    a4 = mem32[a2 + 16]     // kstr.len
                    if t1 == a4 then
                        if t1 >u 32 then
                            goto _vrf_slow
                        end
                        mem64[stack + frame.entry_fuel] = a5
                        t0 = mem64[t0 + 24] // ek.ptr
                        a4 = mem64[a2 + 24] // kstr.ptr
                        a5 := t1            // remaining bytes
                        while a5 ~= 0 do
                            t1 = mem8[t0]
                            a1 = mem8[a4]
                            if t1 ~= a1 then
                                goto _vrf_gg_cmp_ne
                            end
                            t0 += 1
                            a4 += 1
                            a5 -= 1
                        end
                        a5 = mem64[stack + frame.entry_fuel]
                        a4 := a5
                        a4 <<= 5
                        t0 = mem64[a3 + 24]
                        a4 += t0
                        // Canonicalize p.consts[Bx] -> ek ONLY when entry is live, GC is pause/propagate,
                        // ek is heap-owned non-external, and proto has no live JIT code baking old KStr*!
                        t0 = mem32[a4 + 16]
                        if t0 ~= KVAL_NIL then
                            t0 = mem8[s_vm + 204]
                            if t0 <=u 1 then
                                t1 = mem64[a4 + 8]
                                t0 = mem16[t1 + 10]
                                if t0 == 0 then
                                    a1 = mem64[s_fr + 0]
                                    a1 = mem64[a1 + 16]     // p = cl.proto
                                    t0 = mem64[a1 + 64]     // p.jit_code
                                    if t0 == 0 then
                                        t0 = mem8[s_vm + 204]
                                        if t0 == 1 then
                                            t0 = mem8[a1 + 9]
                                            if t0 == 3 then
                                                t0 = 2
                                                mem8[a1 + 9] = t0
                                                t0 = mem64[s_vm + 184]
                                                mem64[a1 + 40] = t0
                                                mem64[s_vm + 184] = a1
                                            end
                                        end
                                        a1 := a0
                                        a1 >>= 16
                                        a1 <<= 4
                                        t0 = mem64[stack + frame.consts]
                                        a1 += t0
                                        mem64[a1 + 8] = t1
                                    end
                                end
                            end
                        end
                        goto _vrf_gg_hit
                    _vrf_gg_cmp_ne:
                        a5 = mem64[stack + frame.entry_fuel]
                        a1 = mem32[a3 + 36]
                        a1 -= 1
                    end
                end
            end
            t0 = mem64[stack + frame.nat_slot]
            t0 -= 1
            if t0 == 0 then
                goto _vrf_slow
            end
            mem64[stack + frame.nat_slot] = t0
            a5 += 1
            a5 &= a1
            a4 := a5
            a4 <<= 5
            t0 = mem64[a3 + 24]
            a4 += t0
            goto _vrf_gg_probe
        _vrf_gg_hit:
            t0 = mem32[a4 + 16]             // ent.val.tag
            if t0 == KVAL_NIL then
                goto _vrf_slow
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            t0 = mem64[a4 + 16]
            t1 = mem64[a4 + 24]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_GET_TABLE (1-based integer array fast path!) ----
        _vrf_op_get_table:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base                    // &R(B) = tbl
            t0 = mem32[a2 + 0]
            if t0 ~= KVAL_TABLE then
                goto _vrf_slow
            end
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base                    // &R(C) = key
            t1 = mem32[a3 + 0]
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a3 + 8]              // key_i64
            a4 -= 1                         // 0-based index (unsigned wrap catches <= 0!)
            a5 = mem64[a2 + 8]              // tbl: *KTable
            t0 = mem32[a5 + 32]             // tbl.arr_cap
            if a4 >=u t0 then
                goto _vrf_slow
            end
            t1 = mem64[a5 + 16]             // tbl.arr
            a4 <<= 4
            a4 += t1                        // &tbl.arr[key - 1]
            t0 = mem32[a4 + 0]              // slot tag
            if t0 == KVAL_NIL then
                t1 = mem64[a5 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto _vrf_slow
                end
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            t0 = mem64[a4 + 0]
            t1 = mem64[a4 + 8]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_SET_TABLE (1-based integer array fast path!) ----
        _vrf_op_set_table:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A) = tbl
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_TABLE then
                goto _vrf_slow
            end
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base                    // &R(B) = key
            t1 = mem32[a2 + 0]
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]              // key_i64
            a4 -= 1
            a5 = mem64[a1 + 8]              // tbl: *KTable
            t0 = mem32[a5 + 32]             // tbl.arr_cap
            if a4 >=u t0 then
                goto _vrf_slow
            end
            t1 = mem64[a5 + 16]             // tbl.arr
            a4 <<= 4
            a4 += t1                        // &tbl.arr[key - 1]
            t0 = mem32[a4 + 0]              // existing slot tag
            if t0 == KVAL_NIL then
                t1 = mem64[a5 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto _vrf_slow
                end
            end
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base                    // &R(C) = val
            t0 = mem64[a3 + 0]
            t1 = mem64[a3 + 8]
            mem64[a4 + 0] = t0
            mem64[a4 + 8] = t1
            // Incremental GC backward barrier on tbl (a5) when storing GC value (tag >= 4)
            t0 = mem32[a3 + 0]
            if t0 >=u KVAL_STR then
                t0 = mem8[a5 + 9]           // tbl.gc.marked
                if t0 == 3 then             // GC_BLACK
                    t1 = mem8[s_vm + 204]   // vm.gc_phase
                    if t1 == 1 then         // GC_PROPAGATE
                        t0 = 2              // GC_GRAY
                        mem8[a5 + 9] = t0
                        t1 = mem64[s_vm + 184]
                        mem64[a5 + 48] = t1
                        mem64[s_vm + 184] = a5
                    end
                end
            end
            goto _vrf_dispatch

        // ---- OP_NEW_TABLE: R(A) = ktable_new(vm, B, C) ----
        // Fast inline small_bins[14] pop for small 1..3-field record literals ({a=1, b=2, c=3})!
        _vrf_op_new_table:
            a1 := a0
            a1 >>= 16
            a1 &= 0xFF                      // nseq = B
            a2 := a0
            a2 >>= 24                       // nrec = C
            if a1 == 0 then
                if a2 >=u 1 then
                    if a2 <=u 3 then
                        a3 = mem64[s_vm + 232]  // sb = vm.small_bins
                        if a3 ~= 0 then
                            a4 = mem64[a3 + 112] // head = sb[14] (224B block)
                            if a4 ~= 0 then
                                t0 = mem64[s_vm + 32] // vm.gc_used
                                t0 += 224
                                t1 = mem64[s_vm + 40] // vm.gc_threshold
                                if t0 <u t1 then
                                    // Pop user pointer t (a4) from small_bins[14] (SegAlloc 8B header at a4 - 8)
                                    t1 = mem64[a4 + 0]  // next_free stored in idle payload
                                    mem64[a3 + 112] = t1
                                    t0 = mem64[a4 - 8]  // SegAlloc header
                                    t0 &= ~4            // clear SEG_FLAG_CACHED
                                    mem64[a4 - 8] = t0
                                    t0 &= ~15           // actual block size
                                    t1 = mem64[s_vm + 32]
                                    t1 += t0
                                    mem64[s_vm + 32] = t1 // vm.gc_used += bsz
                                    // Init GCHdr + link onto vm.gc_all (t = a4)
                                    t0 = mem64[s_vm + 24] // old vm.gc_all
                                    mem64[a4 + 0] = t0    // t.gc.next_gc
                                    t0 = mem8[s_vm + 205] // vm.gc_white
                                    t0 <<= 8
                                    t0 |= 2               // kind=GC_TABLE(2), marked=gc_white, flags=0, aux32=0
                                    mem64[a4 + 8] = t0
                                    mem64[s_vm + 24] = a4 // vm.gc_all = t
                                    // GC_SWEEP sweep-pointer cursor fixup
                                    t0 = mem8[s_vm + 204]
                                    if t0 == 4 then
                                        t0 = mem64[a3 + 248] // sb[VM_EXT_GC_SWEEP_PP]
                                        t1 := s_vm
                                        t1 += 24             // &vm.gc_all
                                        if t0 == t1 then
                                            mem64[a3 + 248] = a4
                                        end
                                    end
                                    // Init KTable fields + 4 inline hash entries at t + 80
                                    t0 = 0
                                    mem64[a4 + 16] = t0     // t.arr = nil
                                    t1 := a4
                                    t1 += 80
                                    mem64[a4 + 24] = t1     // t.entries = t + 80
                                    mem32[a4 + 32] = t0     // t.arr_cap = 0
                                    t1 = 4
                                    mem32[a4 + 36] = t1     // t.hash_cap = 4
                                    mem64[a4 + 40] = t0     // t.hash_used = 0, t.hash_live = 0
                                    mem64[a4 + 48] = t0     // t.gray_next = nil
                                    mem64[a4 + 56] = t0     // t.metatable = nil
                                    t1 := a3
                                    t1 += 224               // &sb[VM_EXT_HASH_K0]
                                    mem64[a4 + 64] = t1     // t.hash_key
                                    mem64[a4 + 80] = t0
                                    mem64[a4 + 96] = t0
                                    mem64[a4 + 112] = t0
                                    mem64[a4 + 128] = t0
                                    mem64[a4 + 144] = t0
                                    mem64[a4 + 160] = t0
                                    mem64[a4 + 176] = t0
                                    mem64[a4 + 192] = t0
                                    // Store R(A) = KVAL_TABLE(t)
                                    a1 := a0
                                    a1 >>= 8
                                    a1 &= 0xFF
                                    a1 <<= 4
                                    a1 += s_base
                                    t0 = KVAL_TABLE
                                    mem64[a1 + 0] = t0
                                    mem64[a1 + 8] = a4
                                    goto _vrf_dispatch
                                end
                            end
                        end
                    end
                end
            end
            a3 := a0
            a3 >>= 8
            a3 &= 0xFF                      // A
            mem64[stack + frame.nat_slot] = a3
            a0 := s_vm
            mem64[s_vm + 120] = s_fuel
            invoke core.ktable_new
            if r0 == 0 then
                a0 := s_vm
                invoke vm.vm_on_native_err
                goto _vrf_done
            end
            a1 = mem64[stack + frame.nat_slot]
            a1 <<= 4
            a1 += s_base                    // &R(A)
            t0 = KVAL_TABLE
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = r0
            goto _vrf_dispatch

        // ---- OP_CLOSURE: R(A) = closure(proto[Bx]) ----
        _vrf_op_closure:
            // Inline fast path for 0-upval & 1-upval closures directly from small_bins[4] (64B) — 0 calls!
            a1 = mem64[s_fr + 0]            // cl = fr.closure
            a2 = mem64[a1 + 16]             // p = cl.proto
            a2 = mem64[a2 + 32]             // p.protos
            t0 := a0
            t0 >>= 16                       // bx
            t0 <<= 3
            a2 += t0
            a2 = mem64[a2 + 0]              // cp = p.protos[bx]
            a3 = mem64[a2 + 16]             // imm = cp.imm
            t0 = mem32[a3 + 36]             // nuv = imm.upval_len
            if t0 <=u 1 then
                a4 = mem64[s_vm + 232]      // sb = vm.small_bins
                if a4 ~= 0 then
                    t1 = mem64[s_vm + 32]   // vm.gc_used
                    t1 += 128
                    a5 = mem64[s_vm + 40]   // vm.gc_threshold
                    if t1 <u a5 then
                        a5 = mem64[a4 + 32] // ncl = sb[4] (64B bin)
                        if a5 ~= 0 then
                            if t0 == 0 then
                                // 0-upval closure fast path: pop ncl only
                                t1 = mem64[a5 + 0]
                                mem64[a4 + 32] = t1
                                t0 = mem64[a5 - 8]
                                t0 &= ~4
                                mem64[a5 - 8] = t0
                                t0 &= ~15
                                t1 = mem64[s_vm + 32]
                                t1 += t0
                                mem64[s_vm + 32] = t1
                                t0 = mem64[s_vm + 24]
                                mem64[a5 + 0] = t0
                                t0 = mem8[s_vm + 205]
                                t0 <<= 8
                                t0 |= 4             // GC_CLOSURE(4)
                                mem64[a5 + 8] = t0
                                mem64[s_vm + 24] = a5
                                t0 = mem8[s_vm + 204]
                                if t0 == 4 then
                                    t0 = mem64[a4 + 248]
                                    t1 := s_vm
                                    t1 += 24
                                    if t0 == t1 then
                                        mem64[a4 + 248] = a5
                                    end
                                end
                                mem64[a5 + 16] = a2 // ncl.proto = cp
                                t0 = 0
                                mem64[a5 + 24] = t0 // ncl.upvals = nil
                                mem64[a5 + 32] = t0 // ncl.gray_next = nil
                                mem64[a5 + 40] = t0 // ncl.inline_uv = 0
                                t0 = mem64[a1 + 48] // cl.env
                                if t0 == 0 then
                                    t0 = mem64[s_vm + 80] // vm.env
                                end
                                mem64[a5 + 48] = t0
                                a1 := a0
                                a1 >>= 4
                                a1 &= 0xFF0
                                a1 += s_base
                                t0 = KVAL_CLOSURE
                                mem64[a1 + 0] = t0
                                mem64[a1 + 8] = a5
                                goto _vrf_dispatch
                            end
                            // 1-upval closure fast path: check upval_info[0]
                            a3 = mem64[a3 + 16]     // imm.upval_info
                            t0 = mem32[a3 + 0]      // info
                            t1 := t0
                            t1 &= 0xFF              // is_loc
                            t0 >>= 8
                            t0 &= 0xFFFF            // uidx
                            if t1 == 0 then
                                // Parent upval: reuse cl.upvals[uidx] (pop ncl only!)
                                a3 = mem64[a1 + 24] // cl.upvals
                                t0 <<= 3
                                a3 += t0
                                a3 = mem64[a3 + 0]  // uv
                                t1 = mem64[a5 + 0]
                                mem64[a4 + 32] = t1
                                t0 = mem64[a5 - 8]
                                t0 &= ~4
                                mem64[a5 - 8] = t0
                                t0 &= ~15
                                t1 = mem64[s_vm + 32]
                                t1 += t0
                                mem64[s_vm + 32] = t1
                                t0 = mem64[s_vm + 24]
                                mem64[a5 + 0] = t0
                                t0 = mem8[s_vm + 205]
                                t0 <<= 8
                                t0 |= 4
                                mem64[a5 + 8] = t0
                                mem64[s_vm + 24] = a5
                                t0 = mem8[s_vm + 204]
                                if t0 == 4 then
                                    t0 = mem64[a4 + 248]
                                    t1 := s_vm
                                    t1 += 24
                                    if t0 == t1 then
                                        mem64[a4 + 248] = a5
                                    end
                                end
                                mem64[a5 + 16] = a2
                                t0 := a5
                                t0 += 40
                                mem64[a5 + 24] = t0 // ncl.upvals = &ncl.inline_uv
                                t0 = 0
                                mem64[a5 + 32] = t0
                                mem64[a5 + 40] = a3 // ncl.inline_uv = uv
                                t0 = mem64[a1 + 48]
                                if t0 == 0 then
                                    t0 = mem64[s_vm + 80]
                                end
                                mem64[a5 + 48] = t0
                                a1 := a0
                                a1 >>= 4
                                a1 &= 0xFF0
                                a1 += s_base
                                t0 = KVAL_CLOSURE
                                mem64[a1 + 0] = t0
                                mem64[a1 + 8] = a5
                                goto _vrf_dispatch
                            end
                            // Local upval: slot_ptr = s_base + (uidx << 4)
                            t0 <<= 4
                            t0 += s_base            // slot_ptr
                            a3 = mem64[s_vm + 88]   // cur = vm.open_upvals
                            if a3 ~= 0 then
                                t1 = mem64[a3 + 16] // cur.v
                                if t1 == t0 then
                                    // Reuse existing open upval a3! Pop ncl only
                                    t1 = mem64[a5 + 0]
                                    mem64[a4 + 32] = t1
                                    t0 = mem64[a5 - 8]
                                    t0 &= ~4
                                    mem64[a5 - 8] = t0
                                    t0 &= ~15
                                    t1 = mem64[s_vm + 32]
                                    t1 += t0
                                    mem64[s_vm + 32] = t1
                                    t0 = mem64[s_vm + 24]
                                    mem64[a5 + 0] = t0
                                    t0 = mem8[s_vm + 205]
                                    t0 <<= 8
                                    t0 |= 4
                                    mem64[a5 + 8] = t0
                                    mem64[s_vm + 24] = a5
                                    t0 = mem8[s_vm + 204]
                                    if t0 == 4 then
                                        t0 = mem64[a4 + 248]
                                        t1 := s_vm
                                        t1 += 24
                                        if t0 == t1 then
                                            mem64[a4 + 248] = a5
                                        end
                                    end
                                    mem64[a5 + 16] = a2
                                    t0 := a5
                                    t0 += 40
                                    mem64[a5 + 24] = t0
                                    t0 = 0
                                    mem64[a5 + 32] = t0
                                    mem64[a5 + 40] = a3
                                    t0 = mem64[a1 + 48]
                                    if t0 == 0 then
                                        t0 = mem64[s_vm + 80]
                                    end
                                    mem64[a5 + 48] = t0
                                    a1 := a0
                                    a1 >>= 4
                                    a1 &= 0xFF0
                                    a1 += s_base
                                    t0 = KVAL_CLOSURE
                                    mem64[a1 + 0] = t0
                                    mem64[a1 + 8] = a5
                                    goto _vrf_dispatch
                                end
                                if t1 >u t0 then
                                    goto _vrf_closure_slow
                                end
                            end
                            // cur == 0 || cur.v < slot_ptr: pop BOTH ncl (a5) and uv (t1) from small_bins[4]!
                            t1 = mem64[a5 + 0]      // uv = next node in sb[4]
                            if t1 ~= 0 then
                                // Pop both a5 & t1 in one store to sb[4]
                                mem64[s_vm + 88] = t1 // temporarily stash uv? Wait: vm.open_upvals = uv!
                                // Save uv.next_open = cur (a3) & uv.v = slot_ptr (t0)
                                mem64[t1 + 16] = t0   // uv.v = slot_ptr
                                mem64[t1 + 24] = a3   // uv.next_open = cur
                                a3 = mem64[t1 + 0]    // sb4_rest = uv->next_free
                                mem64[a4 + 32] = a3   // sb[4] = sb4_rest
                                // Clear SEG_FLAG_CACHED on both ncl and uv & bump vm.gc_used
                                t0 = mem64[a5 - 8]
                                t0 &= ~4
                                mem64[a5 - 8] = t0
                                t0 &= ~15
                                a3 = mem64[t1 - 8]
                                a3 &= ~4
                                mem64[t1 - 8] = a3
                                a3 &= ~15
                                t0 += a3
                                a3 = mem64[s_vm + 32]
                                a3 += t0
                                mem64[s_vm + 32] = a3
                                // Link ncl -> uv -> old vm.gc_all
                                a3 = mem64[s_vm + 24]
                                mem64[t1 + 0] = a3    // uv.gc.next_gc = old gc_all
                                mem64[a5 + 0] = t1    // ncl.gc.next_gc = uv
                                mem64[s_vm + 24] = a5 // vm.gc_all = ncl
                                t0 = mem8[s_vm + 205] // gc_white
                                t0 <<= 8
                                a3 := t0
                                a3 += 5               // GC_UPVAL(5)
                                mem64[t1 + 8] = a3
                                t0 += 4               // GC_CLOSURE(4)
                                mem64[a5 + 8] = t0
                                // GC_SWEEP cursor fixup (point to uv.next_gc so both ncl & uv are skipped)
                                t0 = mem8[s_vm + 204]
                                if t0 == 4 then
                                    t0 = mem64[a4 + 248]
                                    a3 := s_vm
                                    a3 += 24
                                    if t0 == a3 then
                                        mem64[a4 + 248] = t1
                                    end
                                end
                                // Finish uv init
                                t0 = 0
                                mem64[t1 + 32] = t0
                                mem64[t1 + 40] = t0
                                mem64[t1 + 48] = t0
                                // Finish ncl init
                                mem64[a5 + 16] = a2   // ncl.proto = cp
                                a3 := a5
                                a3 += 40
                                mem64[a5 + 24] = a3   // ncl.upvals = &ncl.inline_uv
                                mem64[a5 + 32] = t0   // ncl.gray_next = nil
                                mem64[a5 + 40] = t1   // ncl.inline_uv = uv
                                t0 = mem64[a1 + 48]   // cl.env
                                if t0 == 0 then
                                    t0 = mem64[s_vm + 80]
                                end
                                mem64[a5 + 48] = t0
                                a1 := a0
                                a1 >>= 4
                                a1 &= 0xFF0
                                a1 += s_base
                                t0 = KVAL_CLOSURE
                                mem64[a1 + 0] = t0
                                mem64[a1 + 8] = a5
                                goto _vrf_dispatch
                            end
                        end
                    end
                end
            end
        _vrf_closure_slow:
            a3 := a0
            a3 >>= 8
            a3 &= 0xFF                      // a
            a2 := a0
            a2 >>= 16                       // bx
            a1 := s_fr                      // fr
            a0 := s_vm                      // vm
            mem64[s_vm + 120] = s_fuel
            invoke vm.vm_exec_closure
            if r0 ~= 0 then
                goto _vrf_done
            end
            goto _vrf_dispatch

        // ---- OP_GET_FIELD: R(A) = R(B)[K(C)] (linear-probe string hash fast path!) ----
        _vrf_op_get_field:
            a1 := a0
            a1 >>= 12
            a1 &= 0xFF0
            a1 += s_base                    // &R(B) = tbl_v
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_TABLE then
                goto _vrf_slow
            end
            a3 = mem64[a1 + 8]              // tbl: *KTable
            t0 = mem32[a3 + 36]             // tbl.hash_cap
            if t0 == 0 then
                goto _vrf_slow
            end
            a2 := a0
            a2 >>= 24                       // C = const idx
            a2 <<= 4
            a4 = mem64[stack + frame.consts]
            a2 += a4                        // &K(C)
            a2 = mem64[a2 + 8]              // kstr: *KStr
            a1 := t0
            a1 -= 1                         // mask = hcap - 1
            a5 = mem32[a2 + 20]             // kh = kstr.hash
            a5 &= a1                        // idx = kh & mask
            a4 := a5
            a4 <<= 5                        // idx * 32
            t0 = mem64[a3 + 24]             // tbl.entries
            a4 += t0                        // ent = &tbl.entries[idx]
            // Probe #0 fast check (0 stack traffic on direct pointer hit)
            t0 = mem32[a4 + 0]
            if t0 == KVAL_STR then
                t1 = mem64[a4 + 8]
                if t1 == a2 then
                    goto _vrf_gf_hit
                end
            end
            t0 = 16
            mem64[stack + frame.nat_slot] = t0
        _vrf_gf_probe:
            t0 = mem32[a4 + 0]              // ent.key.tag
            if t0 == KVAL_NIL then
                t1 = mem64[a3 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto _vrf_slow
                end
                a1 := a0
                a1 >>= 8
                a1 &= 0xFF
                a1 <<= 4
                a1 += s_base                // &R(A)
                t0 = 0
                mem64[a1 + 0] = t0
                mem64[a1 + 8] = t0
                goto _vrf_dispatch
            end
            if t0 == KVAL_STR then
                t0 = mem64[a4 + 8]          // ek: *KStr
                if t0 == a2 then
                    goto _vrf_gf_hit
                end
                t1 = mem32[t0 + 20]         // ek.hash
                a4 = mem32[a2 + 20]         // kstr.hash
                if t1 == a4 then
                    t1 = mem32[t0 + 16]     // ek.len
                    a4 = mem32[a2 + 16]     // kstr.len
                    if t1 == a4 then
                        if t1 >u 32 then
                            goto _vrf_slow
                        end
                        mem64[stack + frame.entry_fuel] = a5
                        t0 = mem64[t0 + 24] // ek.ptr
                        a4 = mem64[a2 + 24] // kstr.ptr
                        a5 := t1
                        while a5 ~= 0 do
                            t1 = mem8[t0]
                            a1 = mem8[a4]
                            if t1 ~= a1 then
                                goto _vrf_gf_cmp_ne
                            end
                            t0 += 1
                            a4 += 1
                            a5 -= 1
                        end
                        a5 = mem64[stack + frame.entry_fuel]
                        a4 := a5
                        a4 <<= 5
                        t0 = mem64[a3 + 24]
                        a4 += t0
                        // Canonicalize p.consts[C] -> ek ONLY when entry is live, GC is pause/propagate,
                        // ek is heap-owned non-external, and proto has no live JIT code baking old KStr*!
                        t0 = mem32[a4 + 16]
                        if t0 ~= KVAL_NIL then
                            t0 = mem8[s_vm + 204]
                            if t0 <=u 1 then
                                t1 = mem64[a4 + 8]
                                t0 = mem16[t1 + 10]
                                if t0 == 0 then
                                    a1 = mem64[s_fr + 0]
                                    a1 = mem64[a1 + 16]     // p = cl.proto
                                    t0 = mem64[a1 + 64]     // p.jit_code
                                    if t0 == 0 then
                                        t0 = mem8[s_vm + 204]
                                        if t0 == 1 then
                                            t0 = mem8[a1 + 9]
                                            if t0 == 3 then
                                                t0 = 2
                                                mem8[a1 + 9] = t0
                                                t0 = mem64[s_vm + 184]
                                                mem64[a1 + 40] = t0
                                                mem64[s_vm + 184] = a1
                                            end
                                        end
                                        a1 := a0
                                        a1 >>= 24
                                        a1 <<= 4
                                        t0 = mem64[stack + frame.consts]
                                        a1 += t0
                                        mem64[a1 + 8] = t1
                                    end
                                end
                            end
                        end
                        goto _vrf_gf_hit
                    _vrf_gf_cmp_ne:
                        a5 = mem64[stack + frame.entry_fuel]
                        a1 = mem32[a3 + 36]
                        a1 -= 1
                    end
                end
            end
            t0 = mem64[stack + frame.nat_slot]
            t0 -= 1
            if t0 == 0 then
                goto _vrf_slow
            end
            mem64[stack + frame.nat_slot] = t0
            a5 += 1
            a5 &= a1
            a4 := a5
            a4 <<= 5
            t0 = mem64[a3 + 24]
            a4 += t0
            goto _vrf_gf_probe
        _vrf_gf_hit:
            t0 = mem32[a4 + 16]             // ent.val.tag
            if t0 == KVAL_NIL then
                t1 = mem64[a3 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto _vrf_slow
                end
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            t0 = mem64[a4 + 16]
            t1 = mem64[a4 + 24]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_SET_FIELD: R(A)[K(B)] = R(C) (linear-probe string hash fast path!) ----
        _vrf_op_set_field:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A) = tbl_v
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_TABLE then
                goto _vrf_slow
            end
            a5 := a0
            a5 >>= 24
            a5 <<= 4
            a5 += s_base                    // &R(C) = val_v
            t1 = mem32[a5 + 0]
            if t1 == KVAL_NIL then
                goto _vrf_slow
            end
            a3 = mem64[a1 + 8]              // tbl: *KTable
            t0 = mem32[a3 + 36]             // hcap = tbl.hash_cap
            if t0 == 0 then
                goto _vrf_slow
            end
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a4 = mem64[stack + frame.consts]
            a2 += a4                        // &K(B)
            a2 = mem64[a2 + 8]              // kstr: *KStr
            a1 := t0
            a1 -= 1                         // mask = hcap - 1
            a5 = mem32[a2 + 20]             // kh = kstr.hash
            a5 &= a1                        // idx = kh & mask
            a4 := a5
            a4 <<= 5                        // idx * 32
            t0 = mem64[a3 + 24]             // tbl.entries
            a4 += t0                        // ent = &tbl.entries[idx]
            // Probe #0 fast check (0 stack traffic on direct pointer hit or empty slot)
            t1 = mem32[a4 + 0]
            if t1 == KVAL_NIL then
                goto _vrf_sf_insert
            end
            if t1 == KVAL_STR then
                t0 = mem64[a4 + 8]
                if t0 == a2 then
                    goto _vrf_sf_update
                end
            end
            t0 = 16
            mem64[stack + frame.nat_slot] = t0
        _vrf_sf_probe:
            t1 = mem32[a4 + 0]              // etag = ent.key.tag
            if t1 == KVAL_NIL then
                goto _vrf_sf_insert
            end
            t0 = -1
            t0 >>= 32                       // 0xFFFFFFFF (KVAL_TOMB)
            if t1 == t0 then
                goto _vrf_slow
            end
            if t1 == KVAL_STR then
                t0 = mem64[a4 + 8]          // ek: *KStr
                if t0 == a2 then
                    goto _vrf_sf_update
                end
                t1 = mem32[t0 + 20]         // ek.hash
                a4 = mem32[a2 + 20]         // kstr.hash
                if t1 == a4 then
                    t1 = mem32[t0 + 16]     // ek.len
                    a4 = mem32[a2 + 16]     // kstr.len
                    if t1 == a4 then
                        if t1 >u 32 then
                            goto _vrf_slow
                        end
                        mem64[stack + frame.entry_fuel] = a5
                        t0 = mem64[t0 + 24] // ek.ptr
                        a4 = mem64[a2 + 24] // kstr.ptr
                        a5 := t1
                        while a5 ~= 0 do
                            t1 = mem8[t0]
                            a1 = mem8[a4]
                            if t1 ~= a1 then
                                goto _vrf_sf_cmp_ne
                            end
                            t0 += 1
                            a4 += 1
                            a5 -= 1
                        end
                        a5 = mem64[stack + frame.entry_fuel]
                        a4 := a5
                        a4 <<= 5
                        t0 = mem64[a3 + 24]
                        a4 += t0
                        goto _vrf_sf_update
                    _vrf_sf_cmp_ne:
                        a5 = mem64[stack + frame.entry_fuel]
                        a1 = mem32[a3 + 36]
                        a1 -= 1
                    end
                end
            end
            t0 = mem64[stack + frame.nat_slot]
            t0 -= 1
            if t0 == 0 then
                goto _vrf_slow
            end
            mem64[stack + frame.nat_slot] = t0
            a5 += 1
            a5 &= a1
            a4 := a5
            a4 <<= 5
            t0 = mem64[a3 + 24]
            a4 += t0
            goto _vrf_sf_probe
        _vrf_sf_insert:
            // Empty slot: if tbl has metatable, slow path must check __newindex
            t1 = mem64[a3 + 56]             // tbl.metatable
            if t1 ~= 0 then
                goto _vrf_slow
            end
            // Check load factor (hused < hcap - (hcap >> 2))
            t0 = mem32[a3 + 36]             // hcap
            a1 := t0
            a1 >>= 2
            t0 -= a1                        // max_load = hcap - (hcap >> 2)
            a1 = mem32[a3 + 40]             // hused = tbl.hash_used
            if a1 >=u t0 then
                goto _vrf_slow
            end
            a5 := a0
            a5 >>= 24
            a5 <<= 4
            a5 += s_base                    // &R(C) = val_v
            t0 = KVAL_STR
            mem64[a4 + 0] = t0              // ent.key.tag = KVAL_STR, aux = 0
            mem64[a4 + 8] = a2              // ent.key.data = kstr
            t0 = mem64[a5 + 0]
            t1 = mem64[a5 + 8]
            mem64[a4 + 16] = t0
            mem64[a4 + 24] = t1
            a1 += 1
            mem32[a3 + 40] = a1             // tbl.hash_used += 1
            a1 = mem32[a3 + 44]
            a1 += 1
            mem32[a3 + 44] = a1             // tbl.hash_live += 1
            goto _vrf_set_field_bar
        _vrf_sf_update:
            a1 = mem32[a4 + 16]             // old ent.val.tag (keep in a1 for barrier check)
            if a1 == KVAL_NIL then
                t1 = mem64[a3 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto _vrf_slow
                end
                mem64[a4 + 8] = a2          // replace soft-deleted key with live kstr
                t0 = mem32[a3 + 44]
                t0 += 1
                mem32[a3 + 44] = t0         // tbl.hash_live += 1
            end
            a5 := a0
            a5 >>= 24
            a5 <<= 4
            a5 += s_base                    // &R(C) = val_v
            t0 = mem64[a5 + 0]
            t1 = mem64[a5 + 8]
            mem64[a4 + 16] = t0
            mem64[a4 + 24] = t1
            // Backward barrier on soft-deleted revival (old tag == NIL) OR storing GC val (tag >= 4)
            t0 = mem32[a5 + 0]
            if a1 == KVAL_NIL then
                goto _vrf_set_field_bar
            end
            if t0 <u KVAL_STR then
                a0 = mem32[s_pc]
                s_pc += 4
                t0 := a0
                t0 &= 0xFF
                if t0 >=u 59 then
                goto _vrf_slow
                end
                t1 = smem32[s_jt + t0 * 4]
                t1 += s_jt
                if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
                elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
                end
            end
        _vrf_set_field_bar:
            t0 = mem8[a3 + 9]
            if t0 == 3 then
                t1 = mem8[s_vm + 204]
                if t1 == 1 then
                    t0 = 2
                    mem8[a3 + 9] = t0
                    t1 = mem64[s_vm + 184]
                    mem64[a3 + 48] = t1
                    mem64[s_vm + 184] = a3
                end
            end
            goto _vrf_dispatch

        // ---- OP_SELF: R(A+1) = R(B); R(A) = R(B)[K(C)] (direct + 1-hop mt.__index fast path!) ----
        _vrf_op_self:
            a1 := a0
            a1 >>= 12
            a1 &= 0xFF0
            a1 += s_base                    // &R(B) = obj_v
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_TABLE then
                goto _vrf_self_slow
            end
            a3 = mem64[a1 + 8]              // tbl: *KTable
            // Copy R(B) -> R(A+1)
            a4 := a0
            a4 >>= 8
            a4 &= 0xFF
            a4 += 1
            a4 <<= 4
            a4 += s_base                    // &R(A+1)
            t0 = mem64[a1 + 0]
            t1 = mem64[a1 + 8]
            mem64[a4 + 0] = t0
            mem64[a4 + 8] = t1
            // Load kstr = K(C)
            a2 := a0
            a2 >>= 24
            a2 <<= 4
            t0 = mem64[stack + frame.consts]
            a2 += t0
            a2 = mem64[a2 + 8]              // kstr: *KStr
            // Phase 0: probe tbl directly (up to 8 steps)
            t0 = mem32[a3 + 36]             // tbl.hash_cap
            if t0 ~= 0 then
                a1 := t0
                a1 -= 1                     // mask
                a5 = mem32[a2 + 20]         // kh
                a5 &= a1                    // idx
                t0 = 8
                mem64[stack + frame.nat_slot] = t0
            _vrf_self_p0:
                a4 := a5
                a4 <<= 5
                t0 = mem64[a3 + 24]
                a4 += t0
                t0 = mem32[a4 + 0]
                if t0 == KVAL_NIL then
                    goto _vrf_self_try_mt
                end
                if t0 == KVAL_STR then
                    t0 = mem64[a4 + 8]
                    if t0 == a2 then
                        t1 = mem32[a4 + 16]
                        if t1 ~= KVAL_NIL then
                            goto _vrf_self_hit
                        end
                        goto _vrf_self_try_mt
                    end
                    t1 = mem32[t0 + 20]
                    a4 = mem32[a2 + 20]
                    if t1 == a4 then
                        goto _vrf_self_slow
                    end
                end
                t0 = mem64[stack + frame.nat_slot]
                t0 -= 1
                if t0 == 0 then
                    goto _vrf_self_slow
                end
                mem64[stack + frame.nat_slot] = t0
                a5 += 1
                a5 &= a1
                goto _vrf_self_p0
            end
        _vrf_self_try_mt:
            a3 = mem64[a3 + 56]             // mt = tbl.metatable
            if a3 == 0 then
                a1 := a0
                a1 >>= 8
                a1 &= 0xFF
                a1 <<= 4
                a1 += s_base
                t0 = 0
                mem64[a1 + 0] = t0
                mem64[a1 + 8] = t0
                goto _vrf_dispatch
            end
            // Fast 1-hop mt["__index"] lookup using cached SipHash at vm.small_bins[41] (+328)
            t0 = mem32[a3 + 36]             // mt.hash_cap
            if t0 == 0 then
                goto _vrf_self_slow
            end
            t1 = mem64[s_vm + 232]          // vm.small_bins
            if t1 == 0 then
                goto _vrf_self_slow
            end
            a1 := t0
            a1 -= 1                         // mt mask
            a5 = mem32[t1 + 328]            // cached hash("__index")
            mem64[stack + frame.entry_fuel] = a5
            a5 &= a1                        // idx
            t0 = 8
            mem64[stack + frame.nat_slot] = t0
        _vrf_self_mt_loop:
            a4 := a5
            a4 <<= 5
            t0 = mem64[a3 + 24]
            a4 += t0
            t0 = mem32[a4 + 0]
            if t0 == KVAL_NIL then
                goto _vrf_self_slow
            end
            if t0 == KVAL_STR then
                t0 = mem64[a4 + 8]          // ek
                t1 = mem32[t0 + 16]         // ek.len
                if t1 == 7 then
                    t1 = mem32[t0 + 20]     // ek.hash
                    a4 = mem64[stack + frame.entry_fuel]
                    if t1 == a4 then
                        t0 = mem64[t0 + 24] // ek.ptr
                        t1 = mem32[t0 + 0]
                        movi @a4, 0x6E695F5F // "__in"
                        if t1 == a4 then
                            t1 = mem32[t0 + 3]
                            movi @a4, 0x7865646E // "ndex"
                            if t1 == a4 then
                                a4 := a5
                                a4 <<= 5
                                t0 = mem64[a3 + 24]
                                a4 += t0
                                t0 = mem32[a4 + 16]
                                if t0 ~= KVAL_TABLE then
                                    goto _vrf_self_slow
                                end
                                a3 = mem64[a4 + 24] // target = mt.__index (*KTable)
                                goto _vrf_self_p1_start
                            end
                        end
                    end
                end
            end
            t0 = mem64[stack + frame.nat_slot]
            t0 -= 1
            if t0 == 0 then
                goto _vrf_self_slow
            end
            mem64[stack + frame.nat_slot] = t0
            a5 += 1
            a5 &= a1
            goto _vrf_self_mt_loop
        _vrf_self_p1_start:
            // Probe target = mt.__index (a3) for kstr (a2)
            t0 = mem32[a3 + 36]
            if t0 == 0 then
                goto _vrf_self_slow
            end
            a1 := t0
            a1 -= 1
            a5 = mem32[a2 + 20]
            a5 &= a1
            t0 = 8
            mem64[stack + frame.nat_slot] = t0
        _vrf_self_p1:
            a4 := a5
            a4 <<= 5
            t0 = mem64[a3 + 24]
            a4 += t0
            t0 = mem32[a4 + 0]
            if t0 == KVAL_NIL then
                goto _vrf_self_slow
            end
            if t0 == KVAL_STR then
                t0 = mem64[a4 + 8]
                if t0 == a2 then
                    t1 = mem32[a4 + 16]
                    if t1 ~= KVAL_NIL then
                        goto _vrf_self_hit
                    end
                    goto _vrf_self_slow
                end
                t1 = mem32[t0 + 20]
                a4 = mem32[a2 + 20]
                if t1 == a4 then
                    t1 = mem32[t0 + 16]
                    a4 = mem32[a2 + 16]
                    if t1 == a4 then
                        if t1 >u 32 then
                            goto _vrf_self_slow
                        end
                        mem64[stack + frame.entry_fuel] = a5
                        t0 = mem64[t0 + 24]
                        a4 = mem64[a2 + 24]
                        a5 := t1
                        while a5 ~= 0 do
                            t1 = mem8[t0]
                            a1 = mem8[a4]
                            if t1 ~= a1 then
                                goto _vrf_self_p1_ne
                            end
                            t0 += 1
                            a4 += 1
                            a5 -= 1
                        end
                        a5 = mem64[stack + frame.entry_fuel]
                        a4 := a5
                        a4 <<= 5
                        t0 = mem64[a3 + 24]
                        a4 += t0
                        t1 = mem32[a4 + 16]
                        if t1 ~= KVAL_NIL then
                            goto _vrf_self_hit
                        end
                        goto _vrf_self_slow
                    _vrf_self_p1_ne:
                        a5 = mem64[stack + frame.entry_fuel]
                        a1 = mem32[a3 + 36]
                        a1 -= 1
                    end
                end
            end
            t0 = mem64[stack + frame.nat_slot]
            t0 -= 1
            if t0 == 0 then
                goto _vrf_self_slow
            end
            mem64[stack + frame.nat_slot] = t0
            a5 += 1
            a5 &= a1
            goto _vrf_self_p1
        _vrf_self_hit:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            t0 = mem64[a4 + 16]
            t1 = mem64[a4 + 24]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end
        _vrf_self_slow:
            // Sync fr.pc and vm.fuel in case __index invokes a Lua function or raises an error
            t1 = mem64[stack + frame.code_base]
            a2 := s_pc
            a2 -= t1
            a2 >>= 2
            mem32[s_fr + 16] = a2
            mem64[s_vm + 120] = s_fuel
            a2 := a0                        // arg2 = instr
            a1 := s_fr                      // arg1 = fr
            a0 := s_vm                      // arg0 = vm
            invoke vm.vm_exec_self
            s_fuel = mem64[s_vm + 120]
            if r0 == 0 then
                // Resolved inline (direct table or __index table chain, no frame/stack change!)
                goto _vrf_dispatch
            end
            if r0 <s 0 then
                goto _vrf_done
            end
            // r0 == 1 (pcall-unwound) or r0 == 2 (__index function ran -> stack/frames may have moved)
            goto _vrf_reload_frame

        // ---- OP_ADD / OP_SUB / OP_MUL / OP_DIV / OP_UNM (KVAL_INT & KVAL_FLOAT fast paths!) ----
        _vrf_op_add:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base                    // &R(B)
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base                    // &R(C)
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_op_add_flt
            end
            if t1 ~= KVAL_INT then
                goto _vrf_op_add_flt
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 += a5
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end
        _vrf_op_add_flt:
            if t0 == KVAL_FLOAT then
                if t1 == KVAL_FLOAT then
                    a1 := a0
                    a1 >>= 8
                    a1 &= 0xFF
                    a1 <<= 4
                    a1 += s_base
                    t0 = KVAL_FLOAT
                    mem64[a1 + 0] = t0
                    if_arch x86
                        movsd xmm0, [@a2 + 8]
                        addsd xmm0, [@a3 + 8]
                        movsd [@a1 + 8], xmm0
                    elseif_arch aarch64
                        ldr d0, [@a2, 8]
                        ldr d1, [@a3, 8]
                        fadd d0, d0, d1
                        str d0, [@a1, 8]
                    end
                    a0 = mem32[s_pc]
                    s_pc += 4
                    t0 := a0
                    t0 &= 0xFF
                    if t0 >=u 59 then
                    goto _vrf_slow
                    end
                    t1 = smem32[s_jt + t0 * 4]
                    t1 += s_jt
                    if_arch x86
                    jmp @t1 // advise:jumptable vm_run_fast__jt
                    elseif_arch aarch64
                    br @t1 // advise:jumptable vm_run_fast__jt
                    end
                end
                a4 = mem64[a2 + 8]
                if_arch x86
                    movq xmm0, @a4
                elseif_arch aarch64
                    fmov d0, @a4
                end
            elseif t0 == KVAL_INT then
                a4 = mem64[a2 + 8]
                if_arch x86
                    cvtsi2sd xmm0, @a4
                elseif_arch aarch64
                    scvtf d0, @a4
                end
            elseif t0 == KVAL_TABLE then
                // Fast inline __add metamethod closure dispatch (zero _vrf_slow / vm_call_tm / nested vm_run_fast!)
                a1 = mem64[a2 + 8]          // lhs_tbl
                a1 = mem64[a1 + 56]         // mt = lhs_tbl.metatable
                if a1 == 0 then
                    goto _vrf_slow
                end
                t0 = mem32[a1 + 36]         // mt.hash_cap
                if t0 == 0 then
                    goto _vrf_slow
                end
                t1 = mem64[s_vm + 232]      // vm.small_bins
                if t1 == 0 then
                    goto _vrf_slow
                end
                a4 := t0
                a4 -= 1                     // mt.mask
                a5 = mem32[t1 + 352]        // cached hash("__add") at small_bins[44]
                mem64[stack + frame.entry_fuel] = a5
                a5 &= a4                    // idx
                t0 = 8
                mem64[stack + frame.nat_slot] = t0
            _vrf_add_mt_loop:
                t0 := a5
                t0 <<= 5
                t1 = mem64[a1 + 24]         // mt.entries
                t0 += t1                    // ent
                t1 = mem32[t0 + 0]
                if t1 == KVAL_NIL then
                    goto _vrf_slow
                end
                if t1 == KVAL_STR then
                    t1 = mem64[t0 + 8]      // ek
                    a2 = mem32[t1 + 16]     // ek.len
                    if a2 == 5 then
                        a2 = mem32[t1 + 20] // ek.hash
                        a3 = mem64[stack + frame.entry_fuel]
                        if a2 == a3 then
                            t1 = mem64[t1 + 24] // ek.ptr
                            a2 = mem32[t1 + 0]
                            movi @a3, 0x64615F5F // "__ad"
                            if a2 == a3 then
                                a2 = mem8[t1 + 4]
                                if a2 == 100 then // 'd'
                                    t1 = mem32[t0 + 16]
                                    if t1 ~= KVAL_CLOSURE then
                                        goto _vrf_slow
                                    end
                                    a4 = mem64[t0 + 24] // ccl = ent.val.data
                                    goto _vrf_add_mm_call
                                end
                            end
                        end
                    end
                end
                t0 = mem64[stack + frame.nat_slot]
                t0 -= 1
                if t0 == 0 then
                    goto _vrf_slow
                end
                mem64[stack + frame.nat_slot] = t0
                a5 += 1
                a5 &= a4
                goto _vrf_add_mt_loop
            _vrf_add_mm_call:
                // Push non-vararg 2-arg __add closure frame directly onto vm.frames!
                t0 = mem32[s_vm + 140]      // vm.frame_count
                t1 = mem32[s_vm + 196]      // vm.frame_cap
                if t0 >=u t1 then
                    goto _vrf_slow
                end
                a5 = mem64[a4 + 16]         // cp = ccl.proto
                t0 = mem64[a5 + 16]         // cp_imm
                t1 = mem32[t0 + 44]         // flags
                t1 &= 1                     // PROTO_VARARG
                if t1 ~= 0 then
                    goto _vrf_slow
                end
                a3 = mem32[s_vm + 136]      // cbase = vm.stack_top
                t0 = mem32[t0 + 48]         // cms = cp_imm.max_stack
                if t0 <u 2 then
                    t0 = 2
                end
                a1 := a3
                a1 += t0
                a1 += 16
                t1 = mem32[s_vm + 192]      // stack_cap
                if a1 >u t1 then
                    goto _vrf_slow
                end
                if s_fuel == 0 then
                    goto _vrf_fuel_zero
                end
                s_fuel -= 1
                // Save caller fr.pc
                t1 = mem64[stack + frame.code_base]
                a1 := s_pc
                a1 -= t1
                a1 >>= 2
                mem32[s_fr + 16] = a1
                // Copy R(B) -> stack[cbase], R(C) -> stack[cbase+1]
                a2 := a0
                a2 >>= 16
                a2 &= 0xFF
                a2 <<= 4
                a2 += s_base                // &R(B)
                a1 := a3
                a1 <<= 4
                t1 = mem64[s_vm + 56]       // vm.stack
                a1 += t1                    // new_base_ptr = &stack[cbase]
                mem64[stack + frame.nat_slot] = a1
                t1 = mem64[a2 + 0]
                mem64[a1 + 0] = t1
                t1 = mem64[a2 + 8]
                mem64[a1 + 8] = t1
                a2 := a0
                a2 >>= 24
                a2 <<= 4
                a2 += s_base                // &R(C)
                t1 = mem64[a2 + 0]
                mem64[a1 + 16] = t1
                t1 = mem64[a2 + 8]
                mem64[a1 + 24] = t1
                // Zero-pad [2 .. cms - 1]
                s_base = mem64[stack + frame.nat_slot]
                a1 := s_base
                a1 += 32
                a2 := t0
                a2 <<= 4
                a2 += s_base
                t1 = 0
                while a1 <u a2 do
                    mem64[a1 + 0] = t1
                    mem64[a1 + 8] = t1
                    a1 += 16
                end
                // fslot = caller.base + A (writes result directly into OP_ADD's R(A)!)
                a1 := a0
                a1 >>= 8
                a1 &= 0xFF
                a2 = mem32[s_fr + 20]       // caller.base
                a2 += a1                    // fslot = caller.base + A
                s_fr += 48
                mem64[s_fr + 0] = a4        // fr.closure = ccl
                t1 = 0
                mem64[s_fr + 8] = t1        // fr.vararg_tab = nil
                mem32[s_fr + 16] = t1       // fr.pc = 0
                mem32[s_fr + 20] = a3       // fr.base = cbase
                mem32[s_fr + 24] = a2       // fr.func_slot = caller.base + A
                t1 = 1
                mem32[s_fr + 28] = t1       // fr.ret_want = 1
                t1 = 0
                mem32[s_fr + 32] = t1       // fr.is_pcall = 0
                mem32[s_fr + 36] = t0       // fr.num_locals = cms
                mem32[s_fr + 40] = t1       // fr.msgh_slot = 0
                t1 = mem32[s_vm + 140]
                t1 += 1
                mem32[s_vm + 140] = t1
                a3 += t0
                mem32[s_vm + 136] = a3      // vm.stack_top = cbase + cms
                t0 = mem64[a5 + 16]
                s_pc = mem64[t0 + 0]
                mem64[stack + frame.code_base] = s_pc
                t0 = mem64[a5 + 24]
                mem64[stack + frame.consts] = t0
                goto _vrf_op_call_jit_check
            else
                goto _vrf_slow
            end
            if t1 == KVAL_FLOAT then
                a5 = mem64[a3 + 8]
                if_arch x86
                    movq xmm1, @a5
                elseif_arch aarch64
                    fmov d1, @a5
                end
            elseif t1 == KVAL_INT then
                a5 = mem64[a3 + 8]
                if_arch x86
                    cvtsi2sd xmm1, @a5
                elseif_arch aarch64
                    scvtf d1, @a5
                end
            else
                goto _vrf_slow
            end
            if_arch x86
                addsd xmm0, xmm1
                movq @a4, xmm0
            elseif_arch aarch64
                fadd d0, d0, d1
                fmov @a4, d0
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_FLOAT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_sub:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_op_sub_flt
            end
            if t1 ~= KVAL_INT then
                goto _vrf_op_sub_flt
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 -= a5
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end
        _vrf_op_sub_flt:
            if t0 == KVAL_FLOAT then
                if t1 == KVAL_FLOAT then
                    a1 := a0
                    a1 >>= 8
                    a1 &= 0xFF
                    a1 <<= 4
                    a1 += s_base
                    t0 = KVAL_FLOAT
                    mem64[a1 + 0] = t0
                    if_arch x86
                        movsd xmm0, [@a2 + 8]
                        subsd xmm0, [@a3 + 8]
                        movsd [@a1 + 8], xmm0
                    elseif_arch aarch64
                        ldr d0, [@a2, 8]
                        ldr d1, [@a3, 8]
                        fsub d0, d0, d1
                        str d0, [@a1, 8]
                    end
                    a0 = mem32[s_pc]
                    s_pc += 4
                    t0 := a0
                    t0 &= 0xFF
                    if t0 >=u 59 then
                    goto _vrf_slow
                    end
                    t1 = smem32[s_jt + t0 * 4]
                    t1 += s_jt
                    if_arch x86
                    jmp @t1 // advise:jumptable vm_run_fast__jt
                    elseif_arch aarch64
                    br @t1 // advise:jumptable vm_run_fast__jt
                    end
                end
                a4 = mem64[a2 + 8]
                if_arch x86
                    movq xmm0, @a4
                elseif_arch aarch64
                    fmov d0, @a4
                end
            elseif t0 == KVAL_INT then
                a4 = mem64[a2 + 8]
                if_arch x86
                    cvtsi2sd xmm0, @a4
                elseif_arch aarch64
                    scvtf d0, @a4
                end
            else
                goto _vrf_slow
            end
            if t1 == KVAL_FLOAT then
                a5 = mem64[a3 + 8]
                if_arch x86
                    movq xmm1, @a5
                elseif_arch aarch64
                    fmov d1, @a5
                end
            elseif t1 == KVAL_INT then
                a5 = mem64[a3 + 8]
                if_arch x86
                    cvtsi2sd xmm1, @a5
                elseif_arch aarch64
                    scvtf d1, @a5
                end
            else
                goto _vrf_slow
            end
            if_arch x86
                subsd xmm0, xmm1
                movq @a4, xmm0
            elseif_arch aarch64
                fsub d0, d0, d1
                fmov @a4, d0
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_FLOAT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_mul:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_op_mul_flt
            end
            if t1 ~= KVAL_INT then
                goto _vrf_op_mul_flt
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 *= a5
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end
        _vrf_op_mul_flt:
            if t0 == KVAL_FLOAT then
                if t1 == KVAL_FLOAT then
                    a1 := a0
                    a1 >>= 8
                    a1 &= 0xFF
                    a1 <<= 4
                    a1 += s_base
                    t0 = KVAL_FLOAT
                    mem64[a1 + 0] = t0
                    if_arch x86
                        movsd xmm0, [@a2 + 8]
                        mulsd xmm0, [@a3 + 8]
                        movsd [@a1 + 8], xmm0
                    elseif_arch aarch64
                        ldr d0, [@a2, 8]
                        ldr d1, [@a3, 8]
                        fmul d0, d0, d1
                        str d0, [@a1, 8]
                    end
                    a0 = mem32[s_pc]
                    s_pc += 4
                    t0 := a0
                    t0 &= 0xFF
                    if t0 >=u 59 then
                    goto _vrf_slow
                    end
                    t1 = smem32[s_jt + t0 * 4]
                    t1 += s_jt
                    if_arch x86
                    jmp @t1 // advise:jumptable vm_run_fast__jt
                    elseif_arch aarch64
                    br @t1 // advise:jumptable vm_run_fast__jt
                    end
                end
                a4 = mem64[a2 + 8]
                if_arch x86
                    movq xmm0, @a4
                elseif_arch aarch64
                    fmov d0, @a4
                end
            elseif t0 == KVAL_INT then
                a4 = mem64[a2 + 8]
                if_arch x86
                    cvtsi2sd xmm0, @a4
                elseif_arch aarch64
                    scvtf d0, @a4
                end
            else
                goto _vrf_slow
            end
            if t1 == KVAL_FLOAT then
                a5 = mem64[a3 + 8]
                if_arch x86
                    movq xmm1, @a5
                elseif_arch aarch64
                    fmov d1, @a5
                end
            elseif t1 == KVAL_INT then
                a5 = mem64[a3 + 8]
                if_arch x86
                    cvtsi2sd xmm1, @a5
                elseif_arch aarch64
                    scvtf d1, @a5
                end
            else
                goto _vrf_slow
            end
            if_arch x86
                mulsd xmm0, xmm1
                movq @a4, xmm0
            elseif_arch aarch64
                fmul d0, d0, d1
                fmov @a4, d0
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_FLOAT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_div:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 == KVAL_FLOAT then
                if t1 == KVAL_FLOAT then
                    a1 := a0
                    a1 >>= 8
                    a1 &= 0xFF
                    a1 <<= 4
                    a1 += s_base
                    t0 = KVAL_FLOAT
                    mem64[a1 + 0] = t0
                    if_arch x86
                        movsd xmm0, [@a2 + 8]
                        divsd xmm0, [@a3 + 8]
                        movsd [@a1 + 8], xmm0
                    elseif_arch aarch64
                        ldr d0, [@a2, 8]
                        ldr d1, [@a3, 8]
                        fdiv d0, d0, d1
                        str d0, [@a1, 8]
                    end
                    a0 = mem32[s_pc]
                    s_pc += 4
                    t0 := a0
                    t0 &= 0xFF
                    if t0 >=u 59 then
                    goto _vrf_slow
                    end
                    t1 = smem32[s_jt + t0 * 4]
                    t1 += s_jt
                    if_arch x86
                    jmp @t1 // advise:jumptable vm_run_fast__jt
                    elseif_arch aarch64
                    br @t1 // advise:jumptable vm_run_fast__jt
                    end
                end
                a4 = mem64[a2 + 8]
                if_arch x86
                    movq xmm0, @a4
                elseif_arch aarch64
                    fmov d0, @a4
                end
            elseif t0 == KVAL_INT then
                a4 = mem64[a2 + 8]
                if_arch x86
                    cvtsi2sd xmm0, @a4
                elseif_arch aarch64
                    scvtf d0, @a4
                end
            else
                goto _vrf_slow
            end
            if t1 == KVAL_FLOAT then
                a5 = mem64[a3 + 8]
                if_arch x86
                    movq xmm1, @a5
                elseif_arch aarch64
                    fmov d1, @a5
                end
            elseif t1 == KVAL_INT then
                a5 = mem64[a3 + 8]
                if_arch x86
                    cvtsi2sd xmm1, @a5
                elseif_arch aarch64
                    scvtf d1, @a5
                end
            else
                goto _vrf_slow
            end
            if_arch x86
                divsd xmm0, xmm1
                movq @a4, xmm0
            elseif_arch aarch64
                fdiv d0, d0, d1
                fmov @a4, d0
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_FLOAT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_unm:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            t0 = mem32[a2 + 0]
            if t0 == KVAL_INT then
                a4 = mem64[a2 + 8]
                a5 = 0
                a5 -= a4
                a1 := a0
                a1 >>= 8
                a1 &= 0xFF
                a1 <<= 4
                a1 += s_base
                t0 = KVAL_INT
                mem64[a1 + 0] = t0
                mem64[a1 + 8] = a5
                goto _vrf_dispatch
            end
            if t0 == KVAL_FLOAT then
                a4 = mem64[a2 + 8]
                movi @a5, 0x8000000000000000
                a4 ^= a5
                a1 := a0
                a1 >>= 8
                a1 &= 0xFF
                a1 <<= 4
                a1 += s_base
                t0 = KVAL_FLOAT
                mem64[a1 + 0] = t0
                mem64[a1 + 8] = a4
                goto _vrf_dispatch
            end
            goto _vrf_slow

        // ---- OP_BAND / OP_BOR / OP_BXOR / OP_SHL / OP_SHR / OP_BNOT (KVAL_INT fast paths!) ----
        _vrf_op_bandk:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            t0 = mem32[a2 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a5 = mem64[stack + frame.consts]
            a3 += a5
            t1 = mem32[a3 + 0]
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 &= a5
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_band:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 &= a5
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_bor:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 |= a5
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_bxor:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 ^= a5
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_shli:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            t0 = mem32[a2 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t1 := a0
            t1 >>= 24
            if_arch x86
                mov rcx, @t1
                shl @a4, cl
            elseif_arch aarch64
                lslv @a4, @a4, @t1
            end
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_shri:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            t0 = mem32[a2 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t1 := a0
            t1 >>= 24
            if_arch x86
                mov rcx, @t1
                shr @a4, cl
            elseif_arch aarch64
                lsrv @a4, @a4, @t1
            end
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_shl:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            if a5 <u 64 then
                if_arch x86
                    mov rcx, @a5
                    shl @a4, cl
                elseif_arch aarch64
                    lslv @a4, @a4, @a5
                end
            else
                if a5 <s 0 then
                    t0 = 0
                    t0 -= a5
                    if t0 <u 64 then
                        if_arch x86
                            mov rax, @a4
                            mov rcx, @t0
                            shr rax, cl
                            mov @a4, rax
                        elseif_arch aarch64
                            lsrv @a4, @a4, @t0
                        end
                    else
                        a4 = 0
                    end
                else
                    a4 = 0
                end
            end
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_shr:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            if a5 <u 64 then
                if_arch x86
                    mov rcx, @a5
                    shr @a4, cl
                elseif_arch aarch64
                    lsrv @a4, @a4, @a5
                end
            else
                if a5 <s 0 then
                    t0 = 0
                    t0 -= a5
                    if t0 <u 64 then
                        if_arch x86
                            mov rax, @a4
                            mov rcx, @t0
                            shl rax, cl
                            mov @a4, rax
                        elseif_arch aarch64
                            lslv @a4, @a4, @t0
                        end
                    else
                        a4 = 0
                    end
                else
                    a4 = 0
                end
            end
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        _vrf_op_bnot:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            t0 = mem32[a2 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = -1
            a4 ^= a5
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_CONCAT: R(A) = R(B) .. R(C) (direct stack-rooted fast path!) ----
        _vrf_op_concat:
            if s_fuel == 0 then
                goto _vrf_fuel_zero
            end
            s_fuel -= 1
            t1 = mem64[stack + frame.code_base]
            a2 := s_pc
            a2 -= t1
            a2 >>= 2
            mem32[s_fr + 16] = a2
            mem64[s_vm + 120] = s_fuel
            a2 := a0                        // arg2 = instr
            a1 = mem32[s_fr + 20]           // arg1 = base
            a0 := s_vm                      // arg0 = vm
            invoke vm.vm_exec_concat_fast
            s_fuel = mem64[s_vm + 120]
            if r0 == 0 then
                goto _vrf_dispatch
            end
            if r0 <s 0 then
                goto _vrf_done
            end
            goto _vrf_reload_frame

        // ---- OP_CONCAT_N: R(A) = R(B) .. ... .. R(B+C-1) (single alloc + single SipHash!) ----
        _vrf_op_concat_n:
            if s_fuel == 0 then
                goto _vrf_fuel_zero
            end
            s_fuel -= 1
            t1 = mem64[stack + frame.code_base]
            a2 := s_pc
            a2 -= t1
            a2 >>= 2
            mem32[s_fr + 16] = a2
            mem64[s_vm + 120] = s_fuel
            a2 := a0                        // arg2 = instr
            a1 = mem32[s_fr + 20]           // arg1 = base
            a0 := s_vm                      // arg0 = vm
            invoke vm.vm_exec_concat_n_fast
            s_fuel = mem64[s_vm + 120]
            if r0 == 0 then
                goto _vrf_dispatch
            end
            if r0 <s 0 then
                goto _vrf_done
            end
            goto _vrf_reload_frame

        // ---- OP_LEN: R(A) = #R(B) (string & metatable-free table fast path!) ----
        _vrf_op_len:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            t0 = mem32[a2 + 0]
            if t0 == KVAL_STR then
                a3 = mem64[a2 + 8]
                a4 = mem32[a3 + 16]         // kstr.len
                a1 := a0
                a1 >>= 8
                a1 &= 0xFF
                a1 <<= 4
                a1 += s_base
                t0 = KVAL_INT
                mem64[a1 + 0] = t0
                mem64[a1 + 8] = a4
                goto _vrf_dispatch
            end
            if t0 == KVAL_TABLE then
                a3 = mem64[a2 + 8]          // tbl
                t1 = mem64[a3 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto _vrf_slow
                end
                a1 := a0
                a1 >>= 8
                a1 &= 0xFF
                mem64[stack + frame.nat_slot] = a1
                a0 := a3
                invoke core.ktable_len
                a1 = mem64[stack + frame.nat_slot]
                a1 <<= 4
                a1 += s_base
                t0 = KVAL_INT
                mem64[a1 + 0] = t0
                mem64[a1 + 8] = r0
                goto _vrf_dispatch
            end
            goto _vrf_slow

        // ---- OP_TFOR_CALL (inline ipairs & pairs/next fast paths!) ----
        _vrf_op_tfor_call:
            t0 = mem64[s_vm + 88]           // vm.open_upvals
            if t0 ~= 0 then
                goto _vrf_slow
            end
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF                      // B = nvars
            if a2 ~= 2 then
                goto _vrf_slow
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A) = iter_fn
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_NATIVE then
                goto _vrf_slow
            end
            t1 = mem32[a1 + 4]              // nat_id
            if t1 == NATIVE_IPAIRS_ITER then
                t0 = mem32[a1 + 16]         // R(A+1).tag (tbl)
                if t0 ~= KVAL_TABLE then
                    goto _vrf_slow
                end
                t0 = mem32[a1 + 32]         // R(A+2).tag (ctrl idx)
                if t0 ~= KVAL_INT then
                    goto _vrf_slow
                end
                a3 = mem64[a1 + 24]         // tbl: *KTable
                a4 = mem64[a1 + 40]         // cur_idx (i64)
                a4 += 1                     // next_idx (1-based)
                a5 := a4
                a5 -= 1                     // 0-based
                t0 = mem32[a3 + 32]         // tbl.arr_cap
                if a5 >=u t0 then
                    // Out of array part: if no hash part and no metatable -> clean loop end!
                    t0 = mem32[a3 + 36]
                    if t0 ~= 0 then
                        goto _vrf_slow
                    end
                    t0 = mem64[a3 + 56]
                    if t0 ~= 0 then
                        goto _vrf_slow
                    end
                    if s_fuel == 0 then
                        goto _vrf_fuel_zero
                    end
                    s_fuel -= 1
                    t0 = 0
                    mem64[a1 + 48] = t0     // R(A+3) = nil
                    mem64[a1 + 56] = t0
                    mem64[a1 + 64] = t0     // R(A+4) = nil
                    mem64[a1 + 72] = t0
                    goto _vrf_dispatch
                end
                t1 = mem64[a3 + 16]         // tbl.arr
                a5 <<= 4
                a5 += t1                    // &tbl.arr[next_idx - 1]
                t0 = mem32[a5 + 0]          // slot.tag
                if t0 == KVAL_NIL then
                    t1 = mem64[a3 + 56]     // tbl.metatable
                    if t1 ~= 0 then
                        goto _vrf_slow
                    end
                    if s_fuel == 0 then
                        goto _vrf_fuel_zero
                    end
                    s_fuel -= 1
                    t0 = 0
                    mem64[a1 + 48] = t0
                    mem64[a1 + 56] = t0
                    mem64[a1 + 64] = t0
                    mem64[a1 + 72] = t0
                    goto _vrf_dispatch
                end
                if s_fuel == 0 then
                    goto _vrf_fuel_zero
                end
                s_fuel -= 1
                t0 = KVAL_INT
                mem64[a1 + 32] = t0         // R(A+2) = next_idx (ctrl)
                mem64[a1 + 40] = a4
                mem64[a1 + 48] = t0         // R(A+3) = next_idx (i)
                mem64[a1 + 56] = a4
                t0 = mem64[a5 + 0]
                t1 = mem64[a5 + 8]
                mem64[a1 + 64] = t0         // R(A+4) = v
                mem64[a1 + 72] = t1
                s_pc += 4                   // skip exit OP_JMP!
                goto _vrf_dispatch
            end
            if t1 == NATIVE_NEXT then
                t0 = mem32[a1 + 16]         // R(A+1).tag (tbl)
                if t0 ~= KVAL_TABLE then
                    goto _vrf_slow
                end
                // Inline KVAL_STR pointer-match hash scan (zero Hydro call to core.ktable_next!)
                t0 = mem32[a1 + 32]         // R(A+2).tag (prev key)
                if t0 == KVAL_STR then
                    a2 = mem64[a1 + 24]     // tbl: *KTable
                    a3 = mem32[a2 + 36]     // hcap = tbl.hash_cap
                    if a3 ~= 0 then
                        a4 = mem64[a1 + 40] // ks: *KStr (prev key)
                        a5 = mem32[a4 + 20] // kh = ks.hash
                        if a5 == 0 then
                            goto _vrf_tfor_next_call
                        end
                        t1 := a3
                        t1 -= 1             // mask = hcap - 1
                        a5 &= t1            // idx = kh & mask
                        t0 = mem64[a2 + 24] // entries = tbl.entries
                        // Phase 1: probe for prev key by pointer equality (wraps; accepts soft-deleted ev==nil!)
                        mem64[stack + frame.nat_slot] = a1
                        a1 = 16             // max inline probe steps
                    _vrf_tfor_next_p1:
                        a0 := a5
                        a0 <<= 5
                        a0 += t0            // ent = &entries[idx]
                        t1 = mem32[a0 + 0]  // ent.key.tag
                        if t1 == KVAL_NIL then
                            a1 = mem64[stack + frame.nat_slot]
                            goto _vrf_tfor_next_call // missing key -> ktable_next raises bad arg
                        end
                        if t1 == KVAL_STR then
                            t1 = mem64[a0 + 8] // ek: *KStr
                            if t1 == a4 then
                                goto _vrf_tfor_next_p2_init
                            end
                            t1 = mem32[t1 + 20] // ek.hash
                            a0 = mem32[a4 + 20] // ks.hash
                            if t1 == a0 then
                                a1 = mem64[stack + frame.nat_slot]
                                goto _vrf_tfor_next_call // hash match ptr mismatch -> let ktable_next run kstr_eq
                            end
                        end
                        a1 -= 1
                        if a1 == 0 then
                            a1 = mem64[stack + frame.nat_slot]
                            goto _vrf_tfor_next_call
                        end
                        a5 += 1
                        t1 := a3
                        t1 -= 1
                        a5 &= t1
                        goto _vrf_tfor_next_p1
                    _vrf_tfor_next_p2_init:
                        a1 = mem64[stack + frame.nat_slot]
                        if s_fuel == 0 then
                            goto _vrf_fuel_zero
                        end
                        s_fuel -= 1
                        // Phase 2: linear forward scan [idx + 1 ..< hcap) (NO wrap; skip NIL, TOMB, and ev==NIL!)
                        a5 += 1
                        a4 = -1
                        a4 >>= 32           // 0xFFFFFFFF (KVAL_TOMB)
                    _vrf_tfor_next_p2:
                        if a5 >=u a3 then
                            // End of hash table -> normal loop exit (fall through to OP_JMP)
                            t0 = 0
                            mem64[a1 + 48] = t0
                            mem64[a1 + 56] = t0
                            mem64[a1 + 64] = t0
                            mem64[a1 + 72] = t0
                            goto _vrf_dispatch
                        end
                        a0 := a5
                        a0 <<= 5
                        a0 += t0            // ent = &entries[hi]
                        t1 = mem32[a0 + 0]  // ek.tag
                        if t1 ~= KVAL_NIL then
                            if t1 ~= a4 then
                                t1 = mem32[a0 + 16] // ev.tag
                                if t1 ~= KVAL_NIL then
                                    // Found next live pair: R(A+2)=key, R(A+3)=key, R(A+4)=val, skip OP_JMP!
                                    t0 = mem64[a0 + 0]
                                    t1 = mem64[a0 + 8]
                                    mem64[a1 + 32] = t0
                                    mem64[a1 + 40] = t1
                                    mem64[a1 + 48] = t0
                                    mem64[a1 + 56] = t1
                                    t0 = mem64[a0 + 16]
                                    t1 = mem64[a0 + 24]
                                    mem64[a1 + 64] = t0
                                    mem64[a1 + 72] = t1
                                    s_pc += 4
                                    goto _vrf_dispatch
                                end
                            end
                        end
                        a5 += 1
                        goto _vrf_tfor_next_p2
                    end
                end
            _vrf_tfor_next_call:
                if s_fuel == 0 then
                    goto _vrf_fuel_zero
                end
                s_fuel -= 1
                mem64[stack + frame.nat_slot] = a1
                a0 = mem64[a1 + 24]         // arg0 = tbl
                a3 := a1
                a3 += 64                    // arg3 = &R(A+4) (out_v)
                a2 := a1
                a2 += 48                    // arg2 = &R(A+3) (out_k)
                a1 += 32                    // arg1 = &R(A+2) (key)
                invoke core.ktable_next
                a1 = mem64[stack + frame.nat_slot]
                if r0:32 >s 0 then
                    t0 = mem64[a1 + 48]     // R(A+3) -> R(A+2)
                    t1 = mem64[a1 + 56]
                    mem64[a1 + 32] = t0
                    mem64[a1 + 40] = t1
                    s_pc += 4               // skip exit OP_JMP!
                    goto _vrf_dispatch
                end
                if r0:32 == 0 then
                    t0 = 0
                    mem64[a1 + 48] = t0
                    mem64[a1 + 56] = t0
                    mem64[a1 + 64] = t0
                    mem64[a1 + 72] = t0
                    goto _vrf_dispatch
                end
                s_fuel += 1                 // restore fuel before _vrf_slow re-executes!
                a0 = mem32[s_pc - 4]
                goto _vrf_slow
            end
            goto _vrf_slow

        // ---- OP_MOD (non-negative lhs, positive rhs KVAL_INT fast path!) ----
        _vrf_op_mod:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base                    // &R(B)
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base                    // &R(C)
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a1 = mem64[a2 + 8]              // lhs
            a3 = mem64[a3 + 8]              // rhs
            if a1 <s 0 then
                goto _vrf_slow
            end
            if a3 <=s 0 then
                goto _vrf_slow
            end
            if_arch x86
                mov rax, @a1
                xor edx, edx
                div @a3
                mov @a1, rdx
            elseif_arch aarch64
                udiv @t0, @a1, @a3
                msub @a1, @t0, @a3, @a1
            end
            a2 := a0
            a2 >>= 4
            a2 &= 0xFF0
            a2 += s_base                    // &R(A)
            t0 = KVAL_INT
            mem64[a2 + 0] = t0
            mem64[a2 + 8] = a1
            goto _vrf_dispatch

        // ---- OP_ADDI: R(A) = R(B) + sext8(C) ----
        _vrf_op_addi:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            t0 = mem32[a2 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            a3 := a0
            a3 = sext32(a3)
            a3 >>>= 24                      // sext8(C) as i64!
            a4 = mem64[a2 + 8]
            a4 += a3
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_EQ / OP_NEQ / OP_LT / OP_LE (KVAL_INT fast path!) ----
        _vrf_op_eq:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            if a4 == a5 then
                t1 = 1
            else
                t1 = 0
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            goto _vrf_dispatch

        _vrf_op_neq:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            if a4 ~= a5 then
                t1 = 1
            else
                t1 = 0
            end
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            goto _vrf_dispatch

        _vrf_op_lt:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                if t0 == KVAL_FLOAT then
                    if t1 == KVAL_FLOAT then
                        a4 = mem64[a2 + 8]
                        a5 = mem64[a3 + 8]
                        if_arch x86
                            movq xmm0, @a4
                            movq xmm1, @a5
                            xor eax, eax
                            ucomisd xmm1, xmm0
                            seta al
                            mov @t1, rax
                        elseif_arch aarch64
                            fmov d0, @a4
                            fmov d1, @a5
                            fcmp d0, d1
                            cset @t1, mi
                        end
                        goto _vrf_op_lt_store
                    end
                end
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            if a4 <s a5 then
                t1 = 1
            else
                t1 = 0
            end
        _vrf_op_lt_store:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            goto _vrf_dispatch

        _vrf_op_le:
            a2 := a0
            a2 >>= 12
            a2 &= 0xFF0
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                if t0 == KVAL_FLOAT then
                    if t1 == KVAL_FLOAT then
                        a4 = mem64[a2 + 8]
                        a5 = mem64[a3 + 8]
                        if_arch x86
                            movq xmm0, @a4
                            movq xmm1, @a5
                            xor eax, eax
                            ucomisd xmm1, xmm0
                            setae al
                            mov @t1, rax
                        elseif_arch aarch64
                            fmov d0, @a4
                            fmov d1, @a5
                            fcmp d0, d1
                            cset @t1, ls
                        end
                        goto _vrf_op_le_store
                    end
                end
                goto _vrf_slow
            end
            if t1 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            if a4 <=s a5 then
                t1 = 1
            else
                t1 = 0
            end
        _vrf_op_le_store:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            goto _vrf_dispatch

        // ---- OP_JMP: s_pc += sext24(sJ) << 2 (fuel check on backedges) ----
        _vrf_op_jmp:
            a1 := a0
            a1 = sext32(a1)
            a1 >>>= 8
            if a1 <s 0 then
                if s_fuel == 0 then
                    goto _vrf_fuel_zero
                end
                s_fuel -= 1
            end
            a1 <<= 2
            s_pc += a1
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_JMP_FALSE / OP_JMP_TRUE ----
        _vrf_op_jmp_false:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = mem32[a1 + 0]
            if t0 == KVAL_NIL then
                goto _vrf_do_jmp_sbx
            end
            if t0 == KVAL_BOOL then
                t1 = mem32[a1 + 4]
                if t1 == 0 then
                    goto _vrf_do_jmp_sbx
                end
            end
            goto _vrf_dispatch

        _vrf_op_jmp_true:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = mem32[a1 + 0]
            if t0 == KVAL_NIL then
                goto _vrf_dispatch
            end
            if t0 == KVAL_BOOL then
                t1 = mem32[a1 + 4]
                if t1 == 0 then
                    goto _vrf_dispatch
                end
            end
        _vrf_do_jmp_sbx:
            a2 := a0
            a2 = sext32(a2)
            a2 >>>= 16
            if a2 <s 0 then
                if s_fuel == 0 then
                    goto _vrf_fuel_zero
                end
                s_fuel -= 1
            end
            a2 <<= 2
            s_pc += a2
            goto _vrf_dispatch

        // ---- OP_TEST_LTI: if (R(A) < sext8(B)) == (C != 0) then s_pc += 4 ----
        _vrf_op_test_lti:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            a2 := a0
            a2 <<= 8
            a2 = sext32(a2)
            a2 >>>= 24                      // sext8(B) as i64!
            a3 = mem64[a1 + 8]
            if a3 <s a2 then
                t0 = 1
            else
                t0 = 0
            end
            a4 := a0
            a4 >>= 24
            if a4 ~= 0 then
                t1 = 1
            else
                t1 = 0
            end
            if t0 == t1 then
                s_pc += 4
            end
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_FOR_LOOP_I1 (quickened step==1 integer loop!) ----
        _vrf_op_for_loop_i1:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A) = init_v
            t0 = mem64[s_vm + 88]           // vm.open_upvals (sorted descending)
            if t0 ~= 0 then
                t0 = mem64[t0 + 16]         // head uv.v
                t1 := a1
                t1 += 48                    // &R(A + 3)
                if t0 >=u t1 then
                    goto _vrf_slow
                end
            end
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            a4 = mem64[a1 + 40]             // sv
            if a4 ~= 1 then
                t1 = 53
                mem8[s_pc - 4] = t1         // de-quicken back to OP_FOR_LOOP
                goto _vrf_slow
            end
            if s_fuel == 0 then
                goto _vrf_fuel_zero
            end
            s_fuel -= 1
            a2 = mem64[a1 + 8]              // iv
            a3 = mem64[a1 + 24]             // lv
            if a2 >=s a3 then
                goto _vrf_dispatch
            end
            a2 += 1
            mem64[a1 + 8] = a2
            t0 = KVAL_INT
            mem64[a1 + 48] = t0
            mem64[a1 + 56] = a2
            a5 := a0
            a5 = sext32(a5)
            a5 >>>= 16
            a5 <<= 2
            s_pc += a5
            // Tier 1 JIT OSR re-entry (unified p.hot_count: bits 0..2=calls/compiled(0..4), 3..15=bad_pc, 16..19=pc_strikes, 20..27=tot_strikes)
            t0 = mem64[s_vm + 216]          // vm.jit_seal_fn
            if t0 ~= 0 then
                a4 = mem64[s_fr + 0]        // cl
                a4 = mem64[a4 + 16]         // p
                t1 = mem32[a4 + 72]         // p.hot_count
                t0 = -1
                t0 >>= 32                   // 0xFFFFFFFF
                if t1 ~= t0 then
                    a5 = mem64[stack + frame.code_base]
                    a2 := s_pc
                    a2 -= a5
                    a5 := a2
                    a5 >>= 2                // entry_pc = loop body PC
                    a2 := t1
                    a2 >>= 16
                    a2 &= 0xF               // pc_strikes
                    a3 = 0                  // skip_flag = 0
                    if a2 >=u 8 then
                        a2 := t1
                        a2 >>= 3
                        a2 &= 0x1FFF        // bad_pc (13 bits)
                        t0 := a5
                        t0 &= 0x1FFF
                        if a2 == t0 then
                            a3 = 1          // this specific entry_pc is blacklisted; other loops still JIT!
                        end
                    end
                    if a3 == 0 then
                        a1 = mem64[a4 + 64] // p.jit_code
                        if a1 == 0 then
                            t0 := t1
                            t0 &= 7
                            if t0 <u 4 then
                                t1 |= 4     // mark compiled/attempted (bit 2 = 4)
                                mem32[a4 + 72] = t1
                                mem64[s_vm + 120] = s_fuel
                                mem64[stack + frame.nat_slot] = a5
                                a0 := s_vm
                                a1 := a4
                                invoke vm_jit_compile
                                a1 := r0
                                a5 = mem64[stack + frame.nat_slot]
                            end
                        end
                        if a1 ~= 0 then
                            goto _vrf_enter_jit
                        end
                    end
                end
            end
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- OP_FOR_LOOP (KVAL_INT & no loop-local open_upvals fast path + self-quickening to I1!) ----
        _vrf_op_for_loop:
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A) = init_v
            t0 = mem64[s_vm + 88]           // vm.open_upvals (sorted descending)
            if t0 ~= 0 then
                t0 = mem64[t0 + 16]         // head uv.v
                t1 := a1
                t1 += 48                    // &R(A + 3)
                if t0 >=u t1 then
                    goto _vrf_slow
                end
            end
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_INT then
                goto _vrf_slow
            end
            if s_fuel == 0 then
                goto _vrf_fuel_zero
            end
            s_fuel -= 1
            a2 = mem64[a1 + 8]              // iv
            a3 = mem64[a1 + 24]             // lv (lim_v.data)
            a4 = mem64[a1 + 40]             // sv (step_v.data)
            if a4 == 1 then
                // Self-quicken opcode byte to OP_FOR_LOOP_I1 (57) ONLY when bytecode is writable (not PROTO_IMM_RO)!
                t0 = mem64[s_fr + 0]        // cl
                t0 = mem64[t0 + 16]         // p
                t0 = mem64[t0 + 16]         // imm
                t0 = mem32[t0 + 44]         // imm.flags
                t0 &= 4                     // PROTO_IMM_RO
                if t0 == 0 then
                    t1 = 57
                    mem8[s_pc - 4] = t1
                end
                if a2 >=s a3 then
                    goto _vrf_dispatch
                end
                a2 += 1
                mem64[a1 + 8] = a2
                t0 = KVAL_INT
                mem64[a1 + 48] = t0
                mem64[a1 + 56] = a2
                a5 := a0
                a5 = sext32(a5)
                a5 >>>= 16
                a5 <<= 2
                s_pc += a5
                // Tier 1 JIT OSR trigger: unified p.hot_count & per-entry_pc strike check (safe for PROTO_IMM_RO!)
                t0 = mem64[s_vm + 216]      // vm.jit_seal_fn
                if t0 ~= 0 then
                    a4 = mem64[s_fr + 0]    // cl
                    a4 = mem64[a4 + 16]     // p
                    t1 = mem32[a4 + 72]     // p.hot_count
                    t0 = -1
                    t0 >>= 32               // 0xFFFFFFFF
                    if t1 ~= t0 then
                        a5 = mem64[stack + frame.code_base]
                        a2 := s_pc
                        a2 -= a5
                        a5 := a2
                        a5 >>= 2            // entry_pc = loop body PC
                        a2 := t1
                        a2 >>= 16
                        a2 &= 0xF           // pc_strikes
                        a3 = 0
                        if a2 >=u 8 then
                            a2 := t1
                            a2 >>= 3
                            a2 &= 0x1FFF
                            t0 := a5
                            t0 &= 0x1FFF
                            if a2 == t0 then
                                a3 = 1
                            end
                        end
                        if a3 == 0 then
                            a1 = mem64[a4 + 64] // p.jit_code
                            if a1 == 0 then
                                t0 := t1
                                t0 &= 7
                                if t0 <u 4 then
                                    t1 |= 4
                                    mem32[a4 + 72] = t1
                                    mem64[s_vm + 120] = s_fuel
                                    mem64[stack + frame.nat_slot] = a5
                                    a0 := s_vm
                                    a1 := a4
                                    invoke vm_jit_compile
                                    a1 := r0
                                    a5 = mem64[stack + frame.nat_slot]
                                end
                            end
                            if a1 ~= 0 then
                                goto _vrf_enter_jit
                            end
                        end
                    end
                end
                goto _vrf_dispatch
            end
            if a4 >s 0 then
                a5 := a3
                a5 -= a2                    // (u64)(lv - iv)
                if a5 <u a4 then
                    goto _vrf_dispatch
                end
            else
                a5 := a2
                a5 -= a3                    // (u64)(iv - lv)
                t1 = 0
                t1 -= a4                    // (u64)(-sv)
                if a5 <u t1 then
                    goto _vrf_dispatch
                end
            end
            a2 += a4                        // next_iv = iv + sv
            mem64[a1 + 8] = a2              // init_v.data = next_iv
            t0 = KVAL_INT
            mem64[a1 + 48] = t0             // var_v.tag = INT, aux = 0
            mem64[a1 + 56] = a2             // var_v.data = next_iv
            a5 := a0
            a5 = sext32(a5)
            a5 >>>= 16
            a5 <<= 2
            s_pc += a5
            goto _vrf_dispatch

        // ---- OP_CALL (non-vararg Lua closure fast path!) ----
        _vrf_op_call:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF                      // B
            if a2 == 0 then
                goto _vrf_slow
            end
            a2 -= 1                         // nargs
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF                      // A
            a3 := a1
            a3 <<= 4
            a3 += s_base                    // &R(A) = fn_v
            t0 = mem32[a3 + 0]
            if t0 ~= KVAL_CLOSURE then
                if t0 ~= KVAL_NATIVE then
                    goto _vrf_slow
                end
                t1 := a0
                t1 >>= 24                   // C
                t0 = mem32[a3 + 4]          // nat_id = fn_v.aux
                // Inline pcall(fn, ...) fast path for non-vararg Lua closures (C == 1, 2, or 3!)
                if t0 == NATIVE_PCALL then
                    if a2 == 0 then
                        goto _vrf_slow
                    end
                    if t1 == 0 then
                        goto _vrf_slow
                    end
                    if t1 >u 3 then
                        goto _vrf_slow
                    end
                    t0 = mem32[a3 + 16]     // R(A+1).tag == KVAL_CLOSURE?
                    if t0 ~= KVAL_CLOSURE then
                        goto _vrf_slow
                    end
                    t0 = mem32[s_vm + 140]  // vm.frame_count
                    a4 = mem32[s_vm + 196]  // vm.frame_cap
                    if t0 >=u a4 then
                        goto _vrf_slow
                    end
                    a4 = mem64[a3 + 24]     // ccl = R(A+1).data
                    a5 = mem64[a4 + 16]     // cp = ccl.proto
                    t0 = mem64[a5 + 16]     // cp_imm
                    t1 = mem32[t0 + 44]     // cp_imm.flags
                    t1 &= 1                 // PROTO_VARARG
                    if t1 ~= 0 then
                        goto _vrf_slow
                    end
                    // cbase = caller.base + A + 2, fslot = caller.base + A, nargs_inner = a2 - 1
                    t1 = mem32[s_fr + 20]   // caller.base
                    t1 += a1                // fslot = caller.base + A
                    a3 := t1
                    a3 += 2                 // cbase = fslot + 2
                    t0 = mem32[t0 + 48]     // cms = cp_imm.max_stack
                    a1 := a3
                    a1 += t0
                    a1 += 16
                    t1 = mem32[s_vm + 192]  // stack_cap
                    if a1 >u t1 then
                        goto _vrf_slow
                    end
                    if s_fuel == 0 then
                        goto _vrf_fuel_zero
                    end
                    s_fuel -= 1
                    // Save caller fr.pc
                    t1 = mem64[stack + frame.code_base]
                    a1 := s_pc
                    a1 -= t1
                    a1 >>= 2
                    mem32[s_fr + 16] = a1
                    // Zero-pad [nargs_inner .. cms - 1]
                    s_base := a3
                    s_base <<= 4
                    t1 = mem64[s_vm + 56]
                    s_base += t1
                    a1 := a2
                    a1 -= 1                 // nargs_inner
                    a1 <<= 4
                    a1 += s_base
                    a2 := t0
                    a2 <<= 4
                    a2 += s_base
                    t1 = 0
                    while a1 <u a2 do
                        mem64[a1 + 0] = t1
                        mem64[a1 + 8] = t1
                        a1 += 16
                    end
                    // Push CallFrame with is_pcall = 1, func_slot = cbase - 2, ret_want = C - 1
                    s_fr += 48
                    mem64[s_fr + 0] = a4    // fr.closure
                    t1 = 0
                    mem64[s_fr + 8] = t1    // fr.vararg_tab
                    mem32[s_fr + 16] = t1   // fr.pc = 0
                    mem32[s_fr + 20] = a3   // fr.base = cbase
                    a2 := a3
                    a2 -= 2                 // fslot = cbase - 2
                    mem32[s_fr + 24] = a2   // fr.func_slot
                    a1 := a0
                    a1 >>= 24
                    a1 -= 1                 // ret_want = C - 1 (0, 1, or 2)
                    mem32[s_fr + 28] = a1
                    t1 = 1
                    mem32[s_fr + 32] = t1   // fr.is_pcall = 1
                    mem32[s_fr + 36] = t0   // fr.num_locals = cms
                    t1 = 0
                    mem32[s_fr + 40] = t1   // fr.msgh_slot = 0
                    t1 = mem32[s_vm + 140]
                    t1 += 1
                    mem32[s_vm + 140] = t1
                    a3 += t0
                    mem32[s_vm + 136] = a3  // vm.stack_top = cbase + cms
                    t0 = mem64[a5 + 16]
                    s_pc = mem64[t0 + 0]
                    mem64[stack + frame.code_base] = s_pc
                    t0 = mem64[a5 + 24]
                    mem64[stack + frame.consts] = t0
                    goto _vrf_dispatch
                end
                // Inline direct symmetric coroutine.resume / coroutine.yield (zero nested vm_run_fast!)
                if t0 == NATIVE_CORO_RESUME then
                    a4 = mem64[stack + frame.stop_fc]
                    if a4 == 0 then
                        // Ultra-hot 1-arg/1-ret inline resume(co, val) -> (true, yval) (0 function calls!)
                        if a2 == 2 then
                            if t1 == 3 then
                                t0 = mem16[s_vm + 244]          // vm.c_nny == 0?
                                if t0 == 0 then
                                    t0 = mem32[a3 + 16]         // R(A+1).tag == KVAL_THREAD?
                                    if t0 == KVAL_THREAD then
                                        a4 = mem64[a3 + 24]     // co: *KCoro
                                        t0 = mem32[a4 + 88]     // status=0, started=1, yield_pcall=0, is_main=0
                                        if t0 == 0x100 then
                                            t0 = mem32[a4 + 92] // co.yield_rwant == 1?
                                            if t0 == 1 then
                                                a5 = mem64[s_vm + 248] // caller = vm.running_coro
                                                if a5 ~= 0 then
                                                    t0 = mem64[s_vm + 232] // vm.small_bins
                                                    if t0 ~= 0 then
                                                        t1 = mem64[t0 + 288] // small_bins[VM_EXT_MAX_CORO_DEPTH]
                                                        movi @t0, 65534
                                                        if t1 == 0 then
                                                            t1 := t0
                                                        end
                                                        if t1 >u t0 then
                                                            t1 := t0
                                                        end
                                                        t0 = mem16[s_vm + 246] // vm.coro_depth
                                                        if t0 <u t1 then
                                                            t0 = mem32[a4 + 80] // y_dst = co.yield_base
                                                            t1 = mem32[a4 + 60] // co.stack_cap
                                                            t0 += 17            // y_dst + 1 + 16
                                                            if t0 <=u t1 then
                                                                if s_fuel == 0 then
                                                                    goto _vrf_fuel_zero
                                                                end
                                                                s_fuel -= 1
                                                                // Save caller fr.pc
                                                                t1 = mem64[stack + frame.code_base]
                                                                t0 := s_pc
                                                                t0 -= t1
                                                                t0 >>= 2
                                                                mem32[s_fr + 16] = t0
                                                                // Save caller resume target & mark direct-switched
                                                                t0 = mem32[s_fr + 20]
                                                                t0 += a1        // call_slot = fr.base + A
                                                                mem32[a5 + 80] = t0 // caller.yield_base
                                                                t0 = 2
                                                                mem32[a5 + 92] = t0 // caller.yield_rwant = 2
                                                                mem8[a5 + 88] = t0  // caller.status = CORO_NORMAL
                                                                mem64[a4 + 40] = a5 // co.caller = caller
                                                                t0 = 1
                                                                mem8[a4 + 88] = t0  // co.status = CORO_RUNNING
                                                                mem32[a4 + 12] = t0 // co.gc.aux32 = 1
                                                                // Copy 1 arg R(A+2) -> co.stack[y_dst]
                                                                t0 = mem32[a4 + 80]
                                                                t0 <<= 4
                                                                t1 = mem64[a4 + 16]
                                                                t1 += t0
                                                                t0 = mem64[a3 + 32]
                                                                mem64[t1 + 0] = t0
                                                                t0 = mem64[a3 + 40]
                                                                mem64[t1 + 8] = t0
                                                                // Swap vm <-> caller / co
                                                                t0 = mem64[s_vm + 56]
                                                                mem64[a5 + 16] = t0
                                                                t1 = mem64[a4 + 16]
                                                                mem64[s_vm + 56] = t1
                                                                t0 = mem64[s_vm + 64]
                                                                mem64[a5 + 24] = t0
                                                                t1 = mem64[a4 + 24]
                                                                mem64[s_vm + 64] = t1
                                                                t0 = mem64[s_vm + 88]
                                                                mem64[a5 + 32] = t0
                                                                t1 = mem64[a4 + 32]
                                                                mem64[s_vm + 88] = t1
                                                                t0 = mem32[s_vm + 136]
                                                                mem32[a5 + 56] = t0
                                                                t1 = mem32[a4 + 56]
                                                                mem32[s_vm + 136] = t1
                                                                t0 = mem32[s_vm + 192]
                                                                mem32[a5 + 60] = t0
                                                                t1 = mem32[a4 + 60]
                                                                mem32[s_vm + 192] = t1
                                                                t0 = mem32[s_vm + 140]
                                                                mem32[a5 + 64] = t0
                                                                t1 = mem32[a4 + 64]
                                                                mem32[s_vm + 140] = t1
                                                                t0 = mem32[s_vm + 196]
                                                                mem32[a5 + 68] = t0
                                                                t1 = mem32[a4 + 68]
                                                                mem32[s_vm + 196] = t1
                                                                t0 = mem32[s_vm + 148]
                                                                mem32[a5 + 72] = t0
                                                                t1 = mem32[a4 + 80]
                                                                t1 += 1         // vm.last_nret = y_dst + 1
                                                                mem32[s_vm + 148] = t1
                                                                t0 = mem16[s_vm + 244]
                                                                mem32[a5 + 76] = t0
                                                                t1 = mem32[a4 + 76]
                                                                mem16[s_vm + 244] = t1
                                                                // Zero newly-running co's transferred fields
                                                                t0 = 0
                                                                mem64[a4 + 16] = t0
                                                                mem64[a4 + 24] = t0
                                                                mem64[a4 + 32] = t0
                                                                mem64[a4 + 56] = t0
                                                                mem64[a4 + 64] = t0
                                                                mem64[s_vm + 248] = a4 // vm.running_coro = co
                                                                t0 = mem16[s_vm + 246]
                                                                t0 += 1
                                                                mem16[s_vm + 246] = t0 // vm.coro_depth += 1
                                                                // Tri-color backward barriers (strict == GC_BLACK; reload gc_gray!)
                                                                t0 = mem8[s_vm + 204]
                                                                if t0 == 1 then
                                                                    t1 = mem8[a5 + 9]
                                                                    if t1 == 3 then
                                                                        t0 = 2
                                                                        mem8[a5 + 9] = t0
                                                                        t1 = mem64[s_vm + 184]
                                                                        mem64[a5 + 48] = t1
                                                                        mem64[s_vm + 184] = a5
                                                                    end
                                                                    t1 = mem8[a4 + 9]
                                                                    if t1 == 3 then
                                                                        t0 = 2
                                                                        mem8[a4 + 9] = t0
                                                                        t1 = mem64[s_vm + 184]
                                                                        mem64[a4 + 48] = t1
                                                                        mem64[s_vm + 184] = a4
                                                                    end
                                                                end
                                                                goto _vrf_reload_frame
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        if s_fuel == 0 then
                            goto _vrf_fuel_zero
                        end
                        s_fuel -= 1
                        // Save caller fr.pc & vm.fuel before swap
                        t1 = mem64[stack + frame.code_base]
                        a4 := s_pc
                        a4 -= t1
                        a4 >>= 2
                        mem32[s_fr + 16] = a4
                        mem64[s_vm + 120] = s_fuel
                        a3 := a0
                        a3 >>= 24           // C
                        if a3 == 0 then
                            a3 = 0xFFFF
                        else
                            a3 -= 1
                        end
                        a4 = mem32[s_fr + 20]
                        a4 += a1            // call_slot = base + A
                        a1 := a4            // arg1 = call_slot (a2 already = nargs, a3 = ret_want)
                        a0 := s_vm          // arg0 = vm
                        invoke vm.vm_coro_resume_swap
                        if r0 ~= 0 then
                            goto _vrf_reload_frame
                        end
                        // Fallback: restore s_fuel & a0 and take _vrf_slow
                        s_fuel += 1
                        a0 = mem32[s_pc - 4]
                    end
                    goto _vrf_slow
                end
                if t0 == NATIVE_CORO_YIELD then
                    a4 = mem64[stack + frame.stop_fc]
                    if a4 == 0 then
                        // Ultra-hot 1-arg/1-ret inline yield(val) -> xval (0 function calls!)
                        if a2 == 1 then
                            if t1 == 2 then
                                t0 = mem16[s_vm + 244]          // vm.c_nny == 0?
                                if t0 == 0 then
                                    a4 = mem64[s_vm + 248]      // co = vm.running_coro
                                    if a4 ~= 0 then
                                        t0 = mem32[a4 + 12]     // co.gc.aux32 != 0 (direct-switched)?
                                        if t0 ~= 0 then
                                            a5 = mem64[a4 + 40] // caller = co.caller
                                            if a5 ~= 0 then
                                                t0 = mem8[a5 + 88] // caller.status == CORO_NORMAL (2)?
                                                if t0 == 2 then
                                                    t0 = mem32[a5 + 92] // caller.yield_rwant == 2?
                                                    if t0 == 2 then
                                                        t0 = mem32[a5 + 80] // out_slot = caller.yield_base
                                                        t1 = mem32[a5 + 60] // caller.stack_cap
                                                        t0 += 4             // out_slot + 1 + 1 + 2
                                                        if t0 <=u t1 then
                                                            if s_fuel == 0 then
                                                                goto _vrf_fuel_zero
                                                            end
                                                            s_fuel -= 1
                                                            // Save co fr.pc
                                                            t1 = mem64[stack + frame.code_base]
                                                            t0 := s_pc
                                                            t0 -= t1
                                                            t0 >>= 2
                                                            mem32[s_fr + 16] = t0
                                                            // Save co yield state
                                                            t0 = mem32[s_fr + 20]
                                                            t0 += a1        // call_slot = fr.base + A
                                                            mem32[a4 + 80] = t0 // co.yield_base
                                                            t0 = 1
                                                            mem32[a4 + 84] = t0 // co.yield_nret = 1
                                                            mem32[a4 + 92] = t0 // co.yield_rwant = 1
                                                            t0 = 0
                                                            mem8[a4 + 90] = t0  // co.yield_pcall = 0
                                                            mem32[a4 + 12] = t0 // co.gc.aux32 = 0
                                                            mem8[a4 + 88] = t0  // co.status = CORO_SUSPENDED
                                                            mem64[a4 + 40] = t0 // co.caller = nil
                                                            // Write (true, R(A+1)) -> caller.stack[out_slot..out_slot+1]
                                                            t0 = mem32[a5 + 80]
                                                            t0 <<= 4
                                                            t1 = mem64[a5 + 16]
                                                            t1 += t0
                                                            t0 = 1
                                                            mem32[t1 + 0] = t0  // tag = KVAL_BOOL
                                                            mem32[t1 + 4] = t0  // aux = 1 (true)
                                                            t0 = 0
                                                            mem64[t1 + 8] = t0  // data = 0
                                                            t0 = mem64[a3 + 16]
                                                            mem64[t1 + 16] = t0
                                                            t0 = mem64[a3 + 24]
                                                            mem64[t1 + 24] = t0
                                                            // Swap vm <-> co / caller
                                                            t0 = mem64[s_vm + 56]
                                                            mem64[a4 + 16] = t0
                                                            t1 = mem64[a5 + 16]
                                                            mem64[s_vm + 56] = t1
                                                            t0 = mem64[s_vm + 64]
                                                            mem64[a4 + 24] = t0
                                                            t1 = mem64[a5 + 24]
                                                            mem64[s_vm + 64] = t1
                                                            t0 = mem64[s_vm + 88]
                                                            mem64[a4 + 32] = t0
                                                            t1 = mem64[a5 + 32]
                                                            mem64[s_vm + 88] = t1
                                                            t0 = mem32[s_vm + 136]
                                                            mem32[a4 + 56] = t0
                                                            t1 = mem32[a5 + 56]
                                                            mem32[s_vm + 136] = t1
                                                            t0 = mem32[s_vm + 192]
                                                            mem32[a4 + 60] = t0
                                                            t1 = mem32[a5 + 60]
                                                            mem32[s_vm + 192] = t1
                                                            t0 = mem32[s_vm + 140]
                                                            mem32[a4 + 64] = t0
                                                            t1 = mem32[a5 + 64]
                                                            mem32[s_vm + 140] = t1
                                                            t0 = mem32[s_vm + 196]
                                                            mem32[a4 + 68] = t0
                                                            t1 = mem32[a5 + 68]
                                                            mem32[s_vm + 196] = t1
                                                            t0 = mem32[s_vm + 148]
                                                            mem32[a4 + 72] = t0
                                                            t1 = mem32[a5 + 80]
                                                            t1 += 2         // vm.last_nret = out_slot + 2
                                                            mem32[s_vm + 148] = t1
                                                            t0 = mem16[s_vm + 244]
                                                            mem32[a4 + 76] = t0
                                                            t1 = mem32[a5 + 76]
                                                            mem16[s_vm + 244] = t1
                                                            // Zero newly-running caller's transferred fields
                                                            t0 = 0
                                                            mem64[a5 + 16] = t0
                                                            mem64[a5 + 24] = t0
                                                            mem64[a5 + 32] = t0
                                                            mem64[a5 + 56] = t0
                                                            mem64[a5 + 64] = t0
                                                            mem64[s_vm + 248] = a5 // vm.running_coro = caller
                                                            t0 = 1
                                                            mem8[a5 + 88] = t0     // caller.status = CORO_RUNNING
                                                            t0 = mem16[s_vm + 246]
                                                            t0 -= 1
                                                            mem16[s_vm + 246] = t0 // vm.coro_depth -= 1
                                                            // Tri-color backward barriers (strict == GC_BLACK; reload gc_gray!)
                                                            t0 = mem8[s_vm + 204]
                                                            if t0 == 1 then
                                                                t1 = mem8[a4 + 9]
                                                                if t1 == 3 then
                                                                    t0 = 2
                                                                    mem8[a4 + 9] = t0
                                                                    t1 = mem64[s_vm + 184]
                                                                    mem64[a4 + 48] = t1
                                                                    mem64[s_vm + 184] = a4
                                                                end
                                                                t1 = mem8[a5 + 9]
                                                                if t1 == 3 then
                                                                    t0 = 2
                                                                    mem8[a5 + 9] = t0
                                                                    t1 = mem64[s_vm + 184]
                                                                    mem64[a5 + 48] = t1
                                                                    mem64[s_vm + 184] = a5
                                                                end
                                                            end
                                                            goto _vrf_reload_frame
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        if s_fuel == 0 then
                            goto _vrf_fuel_zero
                        end
                        s_fuel -= 1
                        t1 = mem64[stack + frame.code_base]
                        a4 := s_pc
                        a4 -= t1
                        a4 >>= 2
                        mem32[s_fr + 16] = a4
                        mem64[s_vm + 120] = s_fuel
                        a3 := a0
                        a3 >>= 24           // C
                        if a3 == 0 then
                            a3 = 0xFFFF
                        else
                            a3 -= 1
                        end
                        a4 = mem32[s_fr + 20]
                        a4 += a1            // call_slot = base + A
                        a1 := a4            // arg1 = call_slot (a2 = nargs, a3 = ret_want)
                        a0 := s_vm          // arg0 = vm
                        invoke vm.vm_coro_yield_swap
                        if r0 ~= 0 then
                            goto _vrf_reload_frame
                        end
                        s_fuel += 1
                        a0 = mem32[s_pc - 4]
                    end
                    goto _vrf_slow
                end
                if t1 == 0 then
                    goto _vrf_slow
                end
                if t1 >u 2 then
                    goto _vrf_slow              // fast-path C == 1 (ret_want=0) and C == 2 (ret_want=1)
                end
                t1 -= 1                     // ret_want (0 or 1)
                mem64[stack + frame.entry_fuel] = t1
                // Inline 2-arg table.insert(t, v) fast path using O(1) self-validating border hint (t.gc.aux32)!
                if t0 == NATIVE_TABLE_INSERT then
                    if a2 == 2 then
                        t1 = mem32[a3 + 16] // tbl.tag
                        if t1 == KVAL_TABLE then
                            a4 = mem64[a3 + 24] // tbl: *KTable
                            a5 = mem32[a4 + 12] // h = tbl.gc.aux32
                            t1 = mem32[a4 + 32] // tbl.arr_cap
                            if a5 <u t1 then
                                t0 = mem64[a4 + 16] // tbl.arr
                                t1 := a5
                                t1 <<= 4
                                t1 += t0            // &tbl.arr[h]
                                t0 = mem32[t1 + 0]  // tbl.arr[h].tag (must be NIL!)
                                if t0 == KVAL_NIL then
                                    if a5 ~= 0 then
                                        t0 = mem32[t1 - 16] // tbl.arr[h - 1].tag (must be non-NIL!)
                                        if t0 == KVAL_NIL then
                                            goto _vrf_ti_slow
                                        end
                                    end
                                    if s_fuel == 0 then
                                        goto _vrf_fuel_zero
                                    end
                                    s_fuel -= 1
                                    t0 = mem64[a3 + 32] // v[0..7]
                                    a0 = mem64[a3 + 40] // v[8..15]
                                    mem64[t1 + 0] = t0
                                    mem64[t1 + 8] = a0
                                    t0 = mem32[a3 + 32] // v.tag
                                    if t0 ~= KVAL_NIL then
                                        a5 += 1
                                        mem32[a4 + 12] = a5 // tbl.gc.aux32 = h + 1
                                        if t0 >=u KVAL_STR then
                                            t0 = mem8[a4 + 9]
                                            if t0 == 3 then
                                                t1 = mem8[s_vm + 204]
                                                if t1 == 1 then
                                                    t0 = 2
                                                    mem8[a4 + 9] = t0
                                                    t1 = mem64[s_vm + 184]
                                                    mem64[a4 + 48] = t1
                                                    mem64[s_vm + 184] = a4
                                                end
                                            end
                                        end
                                    end
                                    t1 = mem64[stack + frame.entry_fuel]
                                    if t1 ~= 0 then
                                        t0 = 0
                                        mem64[a3 + 0] = t0
                                        mem64[a3 + 8] = t0
                                    end
                                    a4 = mem32[s_fr + 20]
                                    a4 += a1
                                    a4 += t1
                                    mem32[s_vm + 148] = a4
                                    goto _vrf_dispatch
                                end
                            end
                        end
                    _vrf_ti_slow:
                        t0 = NATIVE_TABLE_INSERT
                    end
                end
                // Inline 1-arg table.remove(t) fast path using O(1) self-validating border hint (t.gc.aux32)!
                if t0 == NATIVE_TABLE_REMOVE then
                    if a2 == 1 then
                        t1 = mem32[a3 + 16] // tbl.tag
                        if t1 == KVAL_TABLE then
                            a4 = mem64[a3 + 24] // tbl: *KTable
                            a5 = mem32[a4 + 12] // h = tbl.gc.aux32
                            if a5 ~= 0 then
                                t1 = mem32[a4 + 32] // tbl.arr_cap
                                if a5 <=u t1 then
                                    if a5 <u t1 then
                                        t0 = mem64[a4 + 16]
                                        t1 := a5
                                        t1 <<= 4
                                        t1 += t0        // &tbl.arr[h]
                                        t0 = mem32[t1 + 0]
                                        if t0 ~= KVAL_NIL then
                                            goto _vrf_tr_slow
                                        end
                                    else
                                        // h == arr_cap: must have no hash part
                                        t0 = mem32[a4 + 36]
                                        if t0 ~= 0 then
                                            goto _vrf_tr_slow
                                        end
                                    end
                                    t0 = mem64[a4 + 16]
                                    a5 -= 1             // h - 1
                                    t1 := a5
                                    t1 <<= 4
                                    t1 += t0            // &tbl.arr[h - 1]
                                    t0 = mem32[t1 + 0]
                                    if t0 == KVAL_NIL then
                                        goto _vrf_tr_slow
                                    end
                                    if s_fuel == 0 then
                                        goto _vrf_fuel_zero
                                    end
                                    s_fuel -= 1
                                    t0 = mem64[stack + frame.entry_fuel]
                                    if t0 ~= 0 then
                                        a0 = mem64[t1 + 0]
                                        mem64[a3 + 0] = a0
                                        a0 = mem64[t1 + 8]
                                        mem64[a3 + 8] = a0
                                    end
                                    a0 = 0
                                    mem64[t1 + 0] = a0
                                    mem64[t1 + 8] = a0
                                    mem32[a4 + 12] = a5 // tbl.gc.aux32 = h - 1
                                    a4 = mem32[s_fr + 20]
                                    a4 += a1
                                    a4 += t0
                                    mem32[s_vm + 148] = a4
                                    goto _vrf_dispatch
                                end
                            end
                        end
                    _vrf_tr_slow:
                        t0 = NATIVE_TABLE_REMOVE
                    end
                end
                // Inline 1-arg math.sin / math.cos direct to rt_f64_sin / rt_f64_cos (zero kahlua_call_native!)
                if a2 == 1 then
                    t1 = mem64[stack + frame.entry_fuel]
                    if t1 == 1 then
                        if t0 == NATIVE_MATH_SIN then
                            t1 = mem32[a3 + 16]
                            if t1 == KVAL_FLOAT then
                                if s_fuel == 0 then
                                    goto _vrf_fuel_zero
                                end
                                s_fuel -= 1
                                mem64[stack + frame.nat_slot] = a3
                                mem64[stack + frame.entry_fuel] = a1
                                a0 = mem64[a3 + 24]
                                invoke rt.rt_f64_sin
                                a3 = mem64[stack + frame.nat_slot]
                                t1 = KVAL_FLOAT
                                mem64[a3 + 0] = t1
                                mem64[a3 + 8] = r0
                                a4 = mem32[s_fr + 20]
                                a1 = mem64[stack + frame.entry_fuel]
                                a4 += a1
                                a4 += 1
                                mem32[s_vm + 148] = a4
                                goto _vrf_dispatch
                            end
                        end
                        if t0 == NATIVE_MATH_COS then
                            t1 = mem32[a3 + 16]
                            if t1 == KVAL_FLOAT then
                                if s_fuel == 0 then
                                    goto _vrf_fuel_zero
                                end
                                s_fuel -= 1
                                mem64[stack + frame.nat_slot] = a3
                                mem64[stack + frame.entry_fuel] = a1
                                a0 = mem64[a3 + 24]
                                invoke rt.rt_f64_cos
                                a3 = mem64[stack + frame.nat_slot]
                                t1 = KVAL_FLOAT
                                mem64[a3 + 0] = t1
                                mem64[a3 + 8] = r0
                                a4 = mem32[s_fr + 20]
                                a1 = mem64[stack + frame.entry_fuel]
                                a4 += a1
                                a4 += 1
                                mem32[s_vm + 148] = a4
                                goto _vrf_dispatch
                            end
                        end
                    end
                end
                // Inline setmetatable(tbl, mt) fast path (2 args, no existing __metatable!)
                if t0 == NATIVE_SETMETATABLE then
                    if a2 == 2 then
                        t1 = mem32[a3 + 16] // tbl.tag
                        if t1 == KVAL_TABLE then
                            a4 = mem64[a3 + 24] // tbl: *KTable
                            t1 = mem64[a4 + 56] // old tbl.metatable
                            if t1 == 0 then
                                t1 = mem32[a3 + 32] // mt.tag
                                if t1 == KVAL_TABLE then
                                    if s_fuel == 0 then
                                        goto _vrf_fuel_zero
                                    end
                                    s_fuel -= 1
                                    a5 = mem64[a3 + 40] // mt: *KTable
                                    mem64[a4 + 56] = a5 // tbl.metatable = mt
                                    // Backward GC barrier on tbl (a4)
                                    t0 = mem8[a4 + 9]
                                    if t0 == 3 then
                                        t1 = mem8[s_vm + 204]
                                        if t1 == 1 then
                                            t0 = 2
                                            mem8[a4 + 9] = t0
                                            t1 = mem64[s_vm + 184]
                                            mem64[a4 + 48] = t1
                                            mem64[s_vm + 184] = a4
                                        end
                                    end
                                    t1 = mem64[stack + frame.entry_fuel]
                                    if t1 ~= 0 then
                                        t0 = KVAL_TABLE
                                        mem64[a3 + 0] = t0
                                        mem64[a3 + 8] = a4
                                    end
                                    a4 = mem32[s_fr + 20]
                                    a4 += a1
                                    a4 += t1
                                    mem32[s_vm + 148] = a4
                                    goto _vrf_dispatch
                                end
                            end
                        end
                    end
                end
                // Inline 1-arg math.sqrt / math.abs / math.floor fast paths (C == 2, zero call overhead!)
                if a2 == 1 then
                    if t1 == 1 then
                        if t0 == NATIVE_MATH_FLOOR then
                            t1 = mem32[a3 + 16]
                            if t1 == KVAL_INT then
                                if s_fuel == 0 then
                                    goto _vrf_fuel_zero
                                end
                                s_fuel -= 1
                                a4 = mem64[a3 + 24]
                                t1 = KVAL_INT
                                mem64[a3 + 0] = t1
                                mem64[a3 + 8] = a4
                                a4 = mem32[s_fr + 20]
                                a4 += a1
                                a4 += 1
                                mem32[s_vm + 148] = a4
                                goto _vrf_dispatch
                            end
                            if t1 == KVAL_FLOAT then
                                a4 = mem64[a3 + 24]
                                a5 := a4
                                a5 >>= 52
                                a5 &= 0x7FF
                                if a5 <u 1075 then // |x| < 2^52 -> exact i64 floor!
                                    if s_fuel == 0 then
                                        goto _vrf_fuel_zero
                                    end
                                    s_fuel -= 1
                                    if_arch x86
                                        movq xmm0, @a4
                                        cvttsd2si @a5, xmm0
                                        cvtsi2sd xmm1, @a5
                                        ucomisd xmm1, xmm0
                                        ja _vrf_fl_dec_x64
                                        jmp _vrf_fl_done_x64
                                    _vrf_fl_dec_x64:
                                        sub @a5, 1
                                    _vrf_fl_done_x64:
                                    elseif_arch aarch64
                                        fmov d0, @a4
                                        fcvtms @a5, d0
                                    end
                                    t1 = KVAL_INT
                                    mem64[a3 + 0] = t1
                                    mem64[a3 + 8] = a5
                                    a4 = mem32[s_fr + 20]
                                    a4 += a1
                                    a4 += 1
                                    mem32[s_vm + 148] = a4
                                    goto _vrf_dispatch
                                end
                            end
                        end
                    end
                end
                if a2 == 1 then
                    t1 = mem64[stack + frame.entry_fuel]
                    if t1 == 1 then
                    if t0 == NATIVE_MATH_SQRT then
                        t1 = mem32[a3 + 16] // arg0.tag
                        if t1 == KVAL_FLOAT then
                            if s_fuel == 0 then
                                goto _vrf_fuel_zero
                            end
                            s_fuel -= 1
                            a4 = mem64[a3 + 24]
                            if_arch x86
                                movq xmm0, @a4
                                sqrtsd xmm0, xmm0
                                movq @a4, xmm0
                            elseif_arch aarch64
                                fmov d0, @a4
                                fsqrt d0, d0
                                fmov @a4, d0
                            end
                            t1 = KVAL_FLOAT
                            mem64[a3 + 0] = t1
                            mem64[a3 + 8] = a4
                            a4 = mem32[s_fr + 20]
                            a4 += a1
                            a4 += 1
                            mem32[s_vm + 148] = a4
                            goto _vrf_dispatch
                        end
                        if t1 == KVAL_INT then
                            if s_fuel == 0 then
                                goto _vrf_fuel_zero
                            end
                            s_fuel -= 1
                            a4 = mem64[a3 + 24]
                            if_arch x86
                                cvtsi2sd xmm0, @a4
                                sqrtsd xmm0, xmm0
                                movq @a4, xmm0
                            elseif_arch aarch64
                                scvtf d0, @a4
                                fsqrt d0, d0
                                fmov @a4, d0
                            end
                            t1 = KVAL_FLOAT
                            mem64[a3 + 0] = t1
                            mem64[a3 + 8] = a4
                            a4 = mem32[s_fr + 20]
                            a4 += a1
                            a4 += 1
                            mem32[s_vm + 148] = a4
                            goto _vrf_dispatch
                        end
                    end
                    if t0 == NATIVE_MATH_ABS then
                        t1 = mem32[a3 + 16]
                        if t1 == KVAL_INT then
                            if s_fuel == 0 then
                                goto _vrf_fuel_zero
                            end
                            s_fuel -= 1
                            a4 = mem64[a3 + 24]
                            if a4 <s 0 then
                                a5 = 0
                                a5 -= a4
                                a4 := a5
                            end
                            t1 = KVAL_INT
                            mem64[a3 + 0] = t1
                            mem64[a3 + 8] = a4
                            a4 = mem32[s_fr + 20]
                            a4 += a1
                            a4 += 1
                            mem32[s_vm + 148] = a4
                            goto _vrf_dispatch
                        end
                        if t1 == KVAL_FLOAT then
                            if s_fuel == 0 then
                                goto _vrf_fuel_zero
                            end
                            s_fuel -= 1
                            a4 = mem64[a3 + 24]
                            movi @a5, 0x7FFFFFFFFFFFFFFF
                            a4 &= a5
                            t1 = KVAL_FLOAT
                            mem64[a3 + 0] = t1
                            mem64[a3 + 8] = a4
                            a4 = mem32[s_fr + 20]
                            a4 += a1
                            a4 += 1
                            mem32[s_vm + 148] = a4
                            goto _vrf_dispatch
                        end
                    end
                    end
                end
                if t0 == NATIVE_PCALL then
                    goto _vrf_slow
                end
                if t0 == NATIVE_XPCALL then
                    goto _vrf_slow
                end
                if t0 == NATIVE_PRINT then
                    goto _vrf_slow
                end
                if t0 == NATIVE_TOSTRING then
                    goto _vrf_slow
                end
                if t0 == NATIVE_TABLE_SORT then
                    if a2 >=u 2 then
                        goto _vrf_slow
                    end
                end
                if t0 == NATIVE_STRING_GSUB then
                    goto _vrf_slow
                end
                if t0 == NATIVE_LOAD then
                    goto _vrf_slow
                end
                if t0 == NATIVE_CORO_CREATE then
                    goto _vrf_slow
                end
                if t0 == NATIVE_CORO_RESUME then
                    goto _vrf_slow
                end
                if t0 == NATIVE_CORO_YIELD then
                    goto _vrf_slow
                end
                if t0 == NATIVE_CORO_WRAP then
                    goto _vrf_slow
                end
                if t0 == NATIVE_REQUIRE then
                    goto _vrf_slow
                end
                if t0 == NATIVE_STRING_DUMP then
                    goto _vrf_slow
                end
                if s_fuel == 0 then
                    goto _vrf_fuel_zero
                end
                s_fuel -= 1

                // Sync fr.pc = (s_pc - code_base) >> 2 and vm.fuel = s_fuel
                t1 = mem64[stack + frame.code_base]
                a4 := s_pc
                a4 -= t1
                a4 >>= 2
                mem32[s_fr + 16] = a4
                mem64[s_vm + 120] = s_fuel

                // call_slot = fr.base + A; arg_base = call_slot + 1
                a4 = mem32[s_fr + 20]       // fr.base
                a4 += a1                    // call_slot = fr.base + A
                mem64[stack + frame.nat_slot] = a4
                a3 := a2                    // arg3 = nargs
                a2 := a4
                a2 += 1                     // arg2 = arg_base = call_slot + 1
                a1 := t0                    // arg1 = nat_id
                a0 := s_vm                  // arg0 = vm
                invoke std.kahlua_call_native
                s_fuel = mem64[s_vm + 120]
                if r0 <s 0 then
                    t0 = -2
                    if r0 == t0 then
                        a0 := s_vm
                        a1 = mem64[stack + frame.nat_slot]
                        a2 = mem64[stack + frame.entry_fuel]
                        invoke vm.vm_on_host_yield
                        if r0 ~= 0 then
                            goto _vrf_done
                        end
                        goto _vrf_reload_frame
                    end
                    a0 := s_vm
                    invoke vm.vm_on_native_err
                    if r0 ~= 0 then
                        goto _vrf_done
                    end
                    goto _vrf_reload_frame
                end

                // Success (r0 = nret >= 0): recompute s_base in case stack grew
                t0 = mem32[s_fr + 20]       // fr.base
                s_base := t0
                s_base <<= 4
                t1 = mem64[s_vm + 56]       // vm.stack
                s_base += t1

                a1 = mem64[stack + frame.nat_slot]  // call_slot
                a5 = mem64[stack + frame.entry_fuel] // ret_want (0 or 1)
                if a5 ~= 0 then
                    a2 := a1
                    a2 <<= 4
                    a2 += t1                // dst = &vm.stack[call_slot]
                    if r0 >=s 1 then
                        a3 = mem64[a2 + 16]
                        a4 = mem64[a2 + 24]
                        mem64[a2 + 0] = a3
                        mem64[a2 + 8] = a4
                    else
                        a3 = 0
                        mem64[a2 + 0] = a3
                        mem64[a2 + 8] = a3
                    end
                    a1 += 1
                end
                mem32[s_vm + 148] = a1      // vm.last_nret = call_slot + ret_want
                goto _vrf_dispatch
            end
            t0 = mem32[s_vm + 140]          // vm.frame_count
            t1 = mem32[s_vm + 196]          // vm.frame_cap
            if t0 >=u t1 then
                goto _vrf_slow
            end
            a4 = mem64[a3 + 8]              // ccl: *KClosure
            a5 = mem64[a4 + 16]             // cp: *KProto
            t0 = mem64[a5 + 16]             // cp_imm: *KProtoImm
            t1 = mem32[t0 + 44]             // cp_imm.flags
            t1 &= 1                         // PROTO_VARARG
            if t1 ~= 0 then
                // Fast unnamed 0-param vararg call (e.g. function f(...) ... end)
                t1 = mem32[t0 + 44]
                t1 &= 2                     // PROTO_NAMED_VARARG
                if t1 ~= 0 then
                    goto _vrf_slow
                end
                t1 = mem32[t0 + 40]         // cp_imm.num_params
                if t1 ~= 0 then
                    goto _vrf_slow
                end
                t1 = mem32[s_fr + 20]       // caller fr.base
                t1 += a1                    // call_slot = caller.base + A
                a3 := t1
                a3 += 1
                a3 += a2                    // cbase = call_slot + 1 + nargs (varargs sit right below cbase!)
                t0 = mem32[t0 + 48]         // cms = cp_imm.max_stack
                a1 := a3
                a1 += t0
                a1 += 16
                t1 = mem32[s_vm + 192]      // stack_cap
                if a1 >u t1 then
                    goto _vrf_slow
                end
                if s_fuel == 0 then
                    goto _vrf_fuel_zero
                end
                s_fuel -= 1
                // Save caller fr.pc
                t1 = mem64[stack + frame.code_base]
                a1 := s_pc
                a1 -= t1
                a1 >>= 2
                mem32[s_fr + 16] = a1
                // Zero-fill callee locals [0 .. cms - 1]
                s_base := a3
                s_base <<= 4
                t1 = mem64[s_vm + 56]
                s_base += t1
                a1 := s_base
                t1 := t0
                t1 <<= 4
                t1 += s_base
                mem64[stack + frame.nat_slot] = a2 // save extra = nargs
                a2 = 0
                while a1 <u t1 do
                    mem64[a1 + 0] = a2
                    mem64[a1 + 8] = a2
                    a1 += 16
                end
                a2 = mem64[stack + frame.nat_slot]
                // Push CallFrame with tagged vararg_tab = (nargs << 1) | 1
                s_fr += 48
                mem64[s_fr + 0] = a4        // fr.closure
                t1 := a2
                t1 <<= 1
                t1 |= 1
                mem64[s_fr + 8] = t1        // fr.vararg_tab = (nargs << 1) | 1
                t1 = 0
                mem32[s_fr + 16] = t1       // fr.pc = 0
                mem32[s_fr + 20] = a3       // fr.base = cbase
                a1 := a3
                a1 -= a2
                a1 -= 1                     // call_slot = cbase - nargs - 1
                mem32[s_fr + 24] = a1       // fr.func_slot
                a1 := a0
                a1 >>= 24                   // C
                if a1 == 0 then
                    a1 = 0xFFFF
                else
                    a1 -= 1
                end
                mem32[s_fr + 28] = a1       // fr.ret_want
                t1 = 0
                mem32[s_fr + 32] = t1       // fr.is_pcall = 0
                mem32[s_fr + 36] = t0       // fr.num_locals = cms
                mem32[s_fr + 40] = t1       // fr.msgh_slot = 0
                t1 = mem32[s_vm + 140]
                t1 += 1
                mem32[s_vm + 140] = t1
                a3 += t0
                mem32[s_vm + 136] = a3      // vm.stack_top = cbase + cms
                t0 = mem64[a5 + 16]
                s_pc = mem64[t0 + 0]
                mem64[stack + frame.code_base] = s_pc
                t0 = mem64[a5 + 24]
                mem64[stack + frame.consts] = t0
                goto _vrf_dispatch
            end
            // Check stack headroom: cbase + cms + 16 <= vm.stack_cap
            t1 = mem32[s_fr + 20]           // caller fr.base
            t1 += a1                        // call_slot = caller.base + A
            a3 := t1
            a3 += 1                         // cbase = call_slot + 1
            t0 = mem32[t0 + 48]             // cms = cp_imm.max_stack
            a1 := a3
            a1 += t0
            a1 += 16
            t1 = mem32[s_vm + 192]          // vm.stack_cap
            if a1 >u t1 then
                goto _vrf_slow
            end
            if s_fuel == 0 then
                goto _vrf_fuel_zero
            end
            s_fuel -= 1

            // Save caller fr.pc = (s_pc - code_base) >> 2
            t1 = mem64[stack + frame.code_base]
            a1 := s_pc
            a1 -= t1
            a1 >>= 2
            mem32[s_fr + 16] = a1

            // Zero-pad registers [nargs .. cms - 1] in callee frame (a3 = cbase, a2 = nargs, t0 = cms)
            // Compute new s_base = old s_base + ((A + 1) << 4) (zero vm.stack reload!)
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            s_base += a1
            s_base += 16
            a1 := a2                        // i = nargs
            a1 <<= 4
            a1 += s_base                    // ptr = &R(nargs)
            a2 := t0
            a2 <<= 4
            a2 += s_base                    // end_ptr = &R(cms)
            t1 = 0
            while a1 <u a2 do
                mem64[a1 + 0] = t1
                a1 += 16
            end

            // Push new CallFrame at s_fr + 48 (packed 64-bit stores for adjacent 32-bit fields!)
            a2 = mem64[s_fr + 0]            // caller closure (for self-recursion fast path!)
            s_fr += 48
            mem64[s_fr + 0] = a4            // fr.closure = ccl
            mem64[s_fr + 8] = t1            // fr.vararg_tab = nil (t1 == 0)
            a1 := a3
            a1 <<= 32
            mem64[s_fr + 16] = a1           // fr.pc = 0, fr.base = cbase
            a3 -= 1                         // call_slot
            mem32[s_fr + 24] = a3           // fr.func_slot = call_slot
            a1 := a0
            a1 >>= 24                       // C
            if a1 == 0 then
                a1 = 0xFFFF
            else
                a1 -= 1
            end
            mem32[s_fr + 28] = a1           // fr.ret_want
            a1 := t0
            a1 <<= 32
            mem64[s_fr + 32] = a1           // fr.is_pcall = 0, fr.num_locals = cms

            // vm.frame_count += 1; vm.stack_top = cbase + cms
            t1 = mem32[s_vm + 140]
            t1 += 1
            mem32[s_vm + 140] = t1
            a3 += 1                         // cbase
            a3 += t0                        // cbase + cms
            mem32[s_vm + 136] = a3

            // Switch s_pc, code_base, consts to callee proto (skip pointer chases on self-recursion!)
            if a2 == a4 then
                s_pc = mem64[stack + frame.code_base]
            else
                t0 = mem64[a5 + 16]         // cp.imm
                s_pc = mem64[t0 + 0]        // cp.imm.code
                mem64[stack + frame.code_base] = s_pc
                t0 = mem64[a5 + 24]         // cp.consts
                mem64[stack + frame.consts] = t0
            end

            // Tier 1 JIT function-entry trigger (opt-in via vm.jit_seal_fn)
        _vrf_op_call_jit_check:
            t0 = mem64[s_vm + 216]
            if t0 ~= 0 then
                t1 = mem32[a5 + 72]         // cp.hot_count
                t0 = -1
                t0 >>= 32                   // 0xFFFFFFFF
                if t1 ~= t0 then
                    a1 = mem64[a5 + 64]     // cp.jit_code
                    if a1 ~= 0 then
                        a5 = 0              // entry_pc = 0
                        goto _vrf_enter_jit
                    end
                    t0 := t1
                    t0 &= 7
                    if t0 <u 4 then
                        t1 += 1
                        mem32[a5 + 72] = t1
                        t0 += 1
                        if t0 == 4 then
                            mem64[s_vm + 120] = s_fuel
                            a0 := s_vm
                            a1 := a5
                            invoke vm_jit_compile
                            a1 := r0
                            if a1 ~= 0 then
                                a5 = 0
                                goto _vrf_enter_jit
                            end
                        end
                    end
                end
            end
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- Tier 1 JIT Invocation & OSR Deopt Handoff (a1=jit_code, a5=entry_pc) ----
        _vrf_enter_jit:
            mem64[stack + frame.entry_fuel] = s_fuel
            mem64[stack + frame.nat_slot] = a5 // save entry_pc for per-loop strike tracking
            mem64[s_vm + 120] = s_fuel      // sync vm.fuel for 4-arg jit_invoke
            // O(1) LRU touch when bounded code-cache slab is active
            t0 = mem64[s_vm + 232]          // vm.small_bins
            if t0 ~= 0 then
                t0 = mem64[t0 + 264]        // slab = small_bins[33]
                if t0 ~= 0 then
                    t1 = mem64[s_fr + 0]    // cl
                    t1 = mem64[t1 + 16]     // p
                    a2 = mem32[t1 + 76]     // p.jit_size (node_idx + 1)
                    if a2 ~= 0 then
                        a2 -= 1
                        a3 = mem32[t0 + 68] // slab.node_len
                        if a2 <u a3 then
                            a3 = mem64[t0 + 24] // slab.lru_clock
                            a3 += 1
                            mem64[t0 + 24] = a3
                            t1 := a2
                            a2 <<= 5        // idx * 32
                            t1 <<= 4        // idx * 16
                            a2 += t1        // idx * 48
                            t1 = mem64[t0 + 48] // slab.nodes
                            a2 += t1
                            mem64[a2 + 16] = a3 // node.last_used = lru_clock
                        end
                    end
                end
            end
            a0 := a1                        // fn_ptr = jit_code
            a1 := s_vm                      // vm
            a2 := s_fr                      // fr
            a3 := a5                        // entry_pc
            invoke jrt.jit_invoke
            s_fuel := r1
            if r0 == 0 then
                // Clean single-value OP_RETURN from JIT: value is at [s_base - 16] (func_slot)
                a2 = mem32[s_fr + 24]       // fslot
                a2 += 1
                mem32[s_vm + 148] = a2      // vm.last_nret = fslot + 1
                t1 = mem32[s_vm + 140]      // vm.frame_count
                t1 -= 1
                mem32[s_vm + 140] = t1
                if t1 >u 0 then
                    s_fr -= 48
                    a3 = mem32[s_fr + 20]   // caller.base
                    a4 = mem32[s_fr + 36]   // caller.num_locals
                    a4 += a3
                    if a4 >u a2 then
                        a2 := a4
                    end
                end
                mem32[s_vm + 136] = a2      // vm.stack_top
                goto _vrf_reload_frame
            end
            t0 = -1
            if r0 == t0 then
                goto _vrf_fuel_zero
            end
            t0 = -2
            if r0 == t0 then
                // JIT already materialized CallFrames & updated fr.pc / vm.frame_count / vm.stack_top
                goto _vrf_reload_frame
            end
            // OSR deopt at bytecode PC (r0 - 1)
            r0 -= 1
            mem32[s_fr + 16] = r0           // fr.pc = deopt_pc
            // Smart anti-thrashing blacklist: only strike when JIT did <= 2 fuel of work (true thrashing)
            t0 = mem64[stack + frame.entry_fuel]
            t0 -= s_fuel
            if t0 >u 2 then
                goto _vrf_reload_frame
            end
            // Per-entry_pc 8-strike + 64-total OSR deopt blacklist in p.hot_count:
            //   bits 0..2: calls/compiled(0..4) | bits 3..15: bad_pc(13b) | bits 16..19: pc_strikes | bits 20..27: tot_strikes
            a1 = mem64[s_fr + 0]            // cl
            a1 = mem64[a1 + 16]             // p = cl.proto
            a2 = mem32[a1 + 72]             // hc = p.hot_count
            t0 = -1
            t0 >>= 32                       // 0xFFFFFFFF
            if a2 ~= t0 then
                a3 = mem64[stack + frame.nat_slot] // entry_pc
                a3 &= 0x1FFF
                a4 := a2
                a4 >>= 3
                a4 &= 0x1FFF                // old bad_pc
                a5 := a2
                a5 >>= 16
                a5 &= 0xF                   // pc_strikes
                t1 := a2
                t1 >>= 20
                t1 &= 0xFF                  // tot_strikes
                t1 += 1
                if t1 >=u 64 then
                    mem32[a1 + 72] = t0     // hard global blacklist; demote LRU to 0 so slab reclaims it first
                    t0 = mem64[s_vm + 232]
                    if t0 ~= 0 then
                        t0 = mem64[t0 + 264]
                        if t0 ~= 0 then
                            a3 = mem32[a1 + 76]
                            if a3 ~= 0 then
                                a3 -= 1
                                a4 = mem32[t0 + 68]
                                if a3 <u a4 then
                                    t1 := a3
                                    a3 <<= 5
                                    t1 <<= 4
                                    a3 += t1
                                    t1 = mem64[t0 + 48]
                                    a3 += t1
                                    t1 = 0
                                    mem64[a3 + 16] = t1
                                end
                            end
                        end
                    end
                else
                    if a3 == a4 then
                        if a5 <u 15 then
                            a5 += 1
                        end
                    else
                        a5 = 1
                    end
                    a2 &= 7
                    a3 <<= 3
                    a2 |= a3
                    a5 <<= 16
                    a2 |= a5
                    t1 <<= 20
                    a2 |= t1
                    mem32[a1 + 72] = a2
                end
            end
            goto _vrf_reload_frame

        // ---- OP_TAILCALL (non-vararg Lua closure fast path!) ----
        _vrf_op_tailcall:
            t0 = mem64[s_vm + 88]           // vm.open_upvals
            if t0 ~= 0 then
                // If current frame's proto has no child protos (proto_len == 0), it cannot have open upvals in its own frame!
                t1 = mem64[s_fr + 0]        // cur cl
                t1 = mem64[t1 + 16]         // cur p
                t1 = mem64[t1 + 16]         // cur p.imm
                t1 = mem32[t1 + 32]         // cur imm.proto_len
                if t1 ~= 0 then
                    goto _vrf_slow
                end
            end
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF                      // B
            if a2 == 0 then
                goto _vrf_slow
            end
            a2 -= 1                         // nargs
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF                      // A
            a3 := a1
            a3 <<= 4
            a3 += s_base                    // &R(A) = fn_v
            t0 = mem32[a3 + 0]
            if t0 ~= KVAL_CLOSURE then
                // Fast inline tailcall `return setmetatable(tbl, mt)` (2 args, non-pcall, ret_want == 1)
                if t0 == KVAL_NATIVE then
                    if a2 == 2 then
                        t1 = mem32[a3 + 4]
                        if t1 == NATIVE_SETMETATABLE then
                            t0 = mem32[s_fr + 32]   // fr.is_pcall
                            t1 = mem32[s_fr + 28]   // fr.ret_want
                            if t0 == 0 then
                                if t1 == 1 then
                                    t0 = mem32[a3 + 16] // tbl.tag
                                    t1 = mem32[a3 + 32] // mt.tag
                                    if t0 == KVAL_TABLE then
                                        if t1 == KVAL_TABLE then
                                            a4 = mem64[a3 + 24] // tbl
                                            t0 = mem64[a4 + 56] // old metatable
                                            if t0 == 0 then
                                                if s_fuel == 0 then
                                                    goto _vrf_fuel_zero
                                                end
                                                s_fuel -= 1
                                                a5 = mem64[a3 + 40] // mt
                                                mem64[a4 + 56] = a5
                                                // Backward GC barrier on tbl (a4)
                                                t0 = mem8[a4 + 9]
                                                if t0 == 3 then
                                                    t1 = mem8[s_vm + 204]
                                                    if t1 == 1 then
                                                        t0 = 2
                                                        mem8[a4 + 9] = t0
                                                        t1 = mem64[s_vm + 184]
                                                        mem64[a4 + 48] = t1
                                                        mem64[s_vm + 184] = a4
                                                    end
                                                end
                                                // Write tbl to vm.stack[fr.func_slot] and pop frame!
                                                a2 = mem32[s_fr + 24] // fslot
                                                a3 := a2
                                                a3 <<= 4
                                                t0 = mem64[s_vm + 56] // vm.stack
                                                a3 += t0
                                                t1 = KVAL_TABLE
                                                mem64[a3 + 0] = t1
                                                mem64[a3 + 8] = a4
                                                a2 += 1
                                                mem32[s_vm + 148] = a2
                                                goto _vrf_op_ret_pop
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                goto _vrf_slow
            end
            a4 = mem64[a3 + 8]              // ccl
            a5 = mem64[a4 + 16]             // cp
            t0 = mem64[a5 + 16]             // cp.imm
            t1 = mem32[t0 + 44]             // cp.imm.flags
            t1 &= 1
            if t1 ~= 0 then
                goto _vrf_slow
            end
            t0 = mem32[t0 + 48]             // cms = cp.imm.max_stack
            t1 = mem32[s_fr + 20]           // base
            t1 += t0
            t1 += 16
            a1 = mem32[s_vm + 192]          // stack_cap
            if t1 >u a1 then
                goto _vrf_slow
            end
            if s_fuel == 0 then
                goto _vrf_fuel_zero
            end
            s_fuel -= 1

            // Copy nargs args from (a3 + 16) down to s_base
            a3 += 16                        // src = &R(A+1)
            a1 := s_base                    // dst = &R(0)
            t1 = 0                          // i = 0
            while t1 <u a2 do
                // Use stack-free copy via a0? Wait: we don't need a0 anymore!
                a0 = mem64[a3 + 0]
                mem64[a1 + 0] = a0
                a0 = mem64[a3 + 8]
                mem64[a1 + 8] = a0
                a3 += 16
                a1 += 16
                t1 += 1
            end
            // Zero-pad [nargs .. cms - 1]
            while t1 <u t0 do
                a0 = 0
                mem64[a1 + 0] = a0
                mem64[a1 + 8] = a0
                a1 += 16
                t1 += 1
            end
            // Reuse s_fr in place (preserves base, func_slot, ret_want, is_pcall!)
            mem64[s_fr + 0] = a4            // fr.closure = ccl
            t1 = 0
            mem64[s_fr + 8] = t1             // fr.vararg_tab = nil
            t1 = 0
            mem32[s_fr + 16] = t1            // fr.pc = 0
            mem32[s_fr + 36] = t0           // fr.num_locals = cms
            t1 = mem32[s_fr + 20]           // base
            t1 += t0
            mem32[s_vm + 136] = t1          // vm.stack_top = base + cms

            t0 = mem64[a5 + 16]             // cp.imm
            s_pc = mem64[t0 + 0]            // cp.imm.code
            mem64[stack + frame.code_base] = s_pc
            t0 = mem64[a5 + 24]
            mem64[stack + frame.consts] = t0

            // Tier 1 JIT trigger on hot tailcalls (e.g. tail-recursive loops!)
            t0 = mem64[s_vm + 216]
            if t0 ~= 0 then
                t1 = mem32[a5 + 72]         // cp.hot_count
                t0 = -1
                t0 >>= 32                   // 0xFFFFFFFF
                if t1 ~= t0 then
                    a1 = mem64[a5 + 64]     // cp.jit_code
                    if a1 ~= 0 then
                        a5 = 0
                        goto _vrf_enter_jit
                    end
                    t0 := t1
                    t0 &= 7
                    if t0 <u 4 then
                        t1 += 1
                        mem32[a5 + 72] = t1
                        t0 += 1
                        if t0 == 4 then
                            mem64[s_vm + 120] = s_fuel
                            a0 := s_vm
                            a1 := a5
                            invoke vm_jit_compile
                            a1 := r0
                            if a1 ~= 0 then
                                a5 = 0
                                goto _vrf_enter_jit
                            end
                        end
                    end
                end
            end
            goto _vrf_dispatch

        // ---- OP_VARARG: copy C-1 unnamed stack-backed varargs into R(A..) ----
        _vrf_op_vararg:
            a2 := a0
            a2 >>= 24                       // C
            if a2 == 0 then
                goto _vrf_slow                  // MULTRET handled in slow path
            end
            a2 -= 1                         // count = C - 1
            a3 = mem64[s_fr + 8]            // fr.vararg_tab
            t0 := a3
            t0 &= 1
            if t0 == 0 then
                goto _vrf_slow                  // named vararg KTable -> slow path
            end
            a3 >>= 1                        // extra = n
            if s_fuel <u a2 then
                goto _vrf_slow
            end
            s_fuel -= a2
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF                      // A
            t0 = mem32[s_fr + 20]           // fr.base
            t0 += a1                        // dst_s = base + A
            t0 += a2                        // dst_s + count
            t1 = mem32[s_vm + 192]          // stack_cap
            if t0 >=u t1 then
                goto _vrf_slow
            end
            mem32[s_vm + 148] = t0          // vm.last_nret = dst_s + count
            t1 = mem32[s_vm + 136]          // vm.stack_top
            if t0 >u t1 then
                mem32[s_vm + 136] = t0
            end
            a1 <<= 4
            a1 += s_base                    // dst = &R(A)
            a4 := a3
            a4 <<= 4
            a5 := s_base
            a5 -= a4                        // src = &vm.stack[base - extra]
            a4 = 0                          // i = 0
            while a4 <u a2 do
                if a4 <u a3 then
                    t0 = mem64[a5 + 0]
                    t1 = mem64[a5 + 8]
                    mem64[a1 + 0] = t0
                    mem64[a1 + 8] = t1
                    a5 += 16
                else
                    t0 = 0
                    mem64[a1 + 0] = t0
                    mem64[a1 + 8] = t0
                end
                a1 += 16
                a4 += 1
            end
            goto _vrf_dispatch

        // ---- OP_RETURN (single return, non-pcall/pcall, sorted open_upvals fast path!) ----
        _vrf_op_return:
            t0 = mem64[s_vm + 88]           // vm.open_upvals (sorted descending)
            if t0 ~= 0 then
                t0 = mem64[t0 + 16]         // head uv.v
                if t0 >=u s_base then
                    goto _vrf_slow
                end
            end
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF                      // B
            if a2 ~= 2 then
                goto _vrf_slow
            end
            t0 = mem32[s_fr + 32]           // fr.is_pcall
            t1 = mem32[s_fr + 28]           // fr.ret_want
            if t0 ~= 0 then
                // Fast pcall single-return path (is_pcall == 1, ret_want <= 2)
                if t0 ~= 1 then
                    goto _vrf_slow
                end
                if t1 >u 2 then
                    goto _vrf_slow
                end
                a1 := a0
                a1 >>= 8
                a1 &= 0xFF
                a1 <<= 4
                a1 += s_base                // &R(A)
                a2 = mem32[s_fr + 24]       // fslot
                a3 := a2
                a3 <<= 4
                t0 = mem64[s_vm + 56]       // vm.stack
                a3 += t0                    // &vm.stack[fslot]
                if t1 >=u 1 then
                    a4 = KVAL_BOOL
                    mem32[a3 + 0] = a4
                    a4 = 1
                    mem32[a3 + 4] = a4
                    a4 = 0
                    mem64[a3 + 8] = a4
                end
                if t1 == 2 then
                    a4 = mem64[a1 + 0]
                    a5 = mem64[a1 + 8]
                    mem64[a3 + 16] = a4
                    mem64[a3 + 24] = a5
                end
                a2 += t1                    // fslot + ret_want
                mem32[s_vm + 148] = a2
                goto _vrf_op_ret_pop
            end
            if t1 ~= 1 then
                goto _vrf_slow
            end

            // Copy R(A) -> vm.stack[fr.func_slot]
            a1 := a0
            a1 >>= 4
            a1 &= 0xFF0
            a1 += s_base                    // &R(A)
            a2 = mem32[s_fr + 24]           // fslot
            a3 := a2
            a3 <<= 4
            t0 = mem64[s_vm + 56]           // vm.stack
            a3 += t0                        // &vm.stack[fslot]
            a4 = mem64[a1 + 0]
            a5 = mem64[a1 + 8]
            mem64[a3 + 0] = a4
            mem64[a3 + 8] = a5

            a2 += 1
            mem32[s_vm + 148] = a2          // vm.last_nret = fslot + 1

        _vrf_op_ret_pop:
            // Pop frame
            t1 = mem32[s_vm + 140]
            t1 -= 1
            mem32[s_vm + 140] = t1
            a1 = mem64[stack + frame.stop_fc]
            if t1 <=u a1 then
                mem32[s_vm + 136] = a2
                mem64[s_vm + 120] = s_fuel
                r0 = 0
                goto _vrf_done
            end

            // Restore caller frame directly into pinned regs (skip 4 pointer chases on self-recursive return!)
            a1 = mem64[s_fr + 0]            // callee cl
            s_fr -= 48
            a3 = mem32[s_fr + 20]           // caller.base
            a4 = mem32[s_fr + 36]           // caller.num_locals
            a4 += a3                        // caller_top
            if a4 >u a2 then
                a2 := a4
            end
            mem32[s_vm + 136] = a2          // vm.stack_top

            s_base := a3
            s_base <<= 4
            s_base += t0                    // caller s_base = vm.stack + (caller.base << 4)
            a5 = mem64[s_fr + 0]            // caller cl
            if a5 == a1 then
                t0 = mem64[stack + frame.code_base]
            else
                a5 = mem64[a5 + 16]         // caller p
                t1 = mem64[a5 + 24]         // caller p.consts
                mem64[stack + frame.consts] = t1
                t0 = mem64[a5 + 16]         // caller p.imm
                t0 = mem64[t0 + 0]          // caller imm.code
                mem64[stack + frame.code_base] = t0
            end
            a1 = mem32[s_fr + 16]           // caller fr.pc
            a1 <<= 2
            s_pc := t0
            s_pc += a1
            a0 = mem32[s_pc]
            s_pc += 4
            t0 := a0
            t0 &= 0x3F
            t1 = smem32[s_jt + t0 * 4]
            t1 += s_jt
            if_arch x86
                jmp @t1 // advise:jumptable vm_run_fast__jt
            elseif_arch aarch64
                br @t1 // advise:jumptable vm_run_fast__jt
            end

        // ---- Slow Path Bridge to Hydro vm.vm_step_slow ----
        _vrf_slow:
            if s_fuel == 0 then
                goto _vrf_fuel_zero
            end
            s_fuel -= 1
            // Sync fr.pc and vm.fuel, call vm.vm_step_slow(s_vm, a0=instr)
            t1 = mem64[stack + frame.code_base]
            a2 := s_pc
            a2 -= t1
            a2 >>= 2
            mem32[s_fr + 16] = a2
            mem64[s_vm + 120] = s_fuel

            a1 := a0                        // arg1 = instr
            a0 := s_vm                      // arg0 = vm
            invoke vm.vm_step_slow
            s_fuel = mem64[s_vm + 120]
            if r0 ~= 0 then
                goto _vrf_done
            end
            goto _vrf_reload_frame

        _vrf_fuel_zero:
            t1 = mem64[stack + frame.code_base]
            t0 := s_pc
            t0 -= t1
            t0 >>= 2
            mem32[s_fr + 16] = t0
            t0 = 0
            mem64[s_vm + 120] = t0
            a0 := s_vm
            invoke vm.vm_fuel_err
            // r0 = -1

        _vrf_done:
            t1 = mem64[stack + frame.stop_fc]
            if t1 == 0 then
                t0 = mem64[s_vm + 248]      // vm.running_coro
                if t0 ~= 0 then
                    t1 = mem32[t0 + 12]     // co.gc.aux32 (direct-switch flag)
                    if t1 ~= 0 then
                        mem64[s_vm + 120] = s_fuel
                        a1 := r0            // err_rc (0 or -1)
                        a0 := s_vm
                        invoke vm.vm_coro_finish_direct
                        s_fuel = mem64[s_vm + 120]
                        if r0 == 1 then
                            goto _vrf_reload_frame
                        end
                    end
                end
            end
        end
        ret
    end

align 4
vm_run_fast__jt:
    dword _vrf_dispatch - vm_run_fast__jt
    dword _vrf_op_move - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_load_bool - vm_run_fast__jt
    dword _vrf_op_load_i - vm_run_fast__jt
    dword _vrf_op_load_k - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_get_upval - vm_run_fast__jt
    dword _vrf_op_set_upval - vm_run_fast__jt
    dword _vrf_op_close - vm_run_fast__jt
    dword _vrf_op_get_global - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_new_table - vm_run_fast__jt
    dword _vrf_op_get_table - vm_run_fast__jt
    dword _vrf_op_set_table - vm_run_fast__jt
    dword _vrf_op_get_field - vm_run_fast__jt
    dword _vrf_op_set_field - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_self - vm_run_fast__jt
    dword _vrf_op_add - vm_run_fast__jt
    dword _vrf_op_sub - vm_run_fast__jt
    dword _vrf_op_mul - vm_run_fast__jt
    dword _vrf_op_div - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_mod - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_addi - vm_run_fast__jt
    dword _vrf_op_band - vm_run_fast__jt
    dword _vrf_op_bor - vm_run_fast__jt
    dword _vrf_op_bxor - vm_run_fast__jt
    dword _vrf_op_shl - vm_run_fast__jt
    dword _vrf_op_shr - vm_run_fast__jt
    dword _vrf_op_unm - vm_run_fast__jt
    dword _vrf_op_bnot - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_len - vm_run_fast__jt
    dword _vrf_op_concat - vm_run_fast__jt
    dword _vrf_op_eq - vm_run_fast__jt
    dword _vrf_op_neq - vm_run_fast__jt
    dword _vrf_op_lt - vm_run_fast__jt
    dword _vrf_op_le - vm_run_fast__jt
    dword _vrf_op_jmp - vm_run_fast__jt
    dword _vrf_op_jmp_false - vm_run_fast__jt
    dword _vrf_op_jmp_true - vm_run_fast__jt
    dword _vrf_op_test_lti - vm_run_fast__jt
    dword _vrf_op_closure - vm_run_fast__jt
    dword _vrf_op_call - vm_run_fast__jt
    dword _vrf_op_tailcall - vm_run_fast__jt
    dword _vrf_op_return - vm_run_fast__jt
    dword _vrf_op_vararg - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_for_loop - vm_run_fast__jt
    dword _vrf_op_tfor_call - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_op_for_loop_i1 - vm_run_fast__jt
    dword _vrf_op_concat_n - vm_run_fast__jt
    dword _vrf_op_shli - vm_run_fast__jt
    dword _vrf_op_shri - vm_run_fast__jt
    dword _vrf_op_bandk - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt
    dword _vrf_slow - vm_run_fast__jt

// kahlua_vm_eval(a0=vm, a1=src, a2=len, a3=fuel, a4=out_buf, a5=out_cap) -> (r0=out_len, r1=err)
align 16
kahlua_vm_eval:
    do
        let s_vm @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, align 16
            s_vm := a0
            invoke vm.vm_eval_setup
            if r0 ~= 0 then
                r1 := r0
                r0 = mem64[s_vm + 112]      // vm.out_len
            else
                a0 := s_vm
                a1 = 0
                invoke vm_run_fast
                a1 := r0
                a0 := s_vm
                invoke vm.vm_eval_finish
            end
        end
        ret
    end

// kahlua_vm_call_global(a0=vm, a1=name_ptr, a2=name_len, a3=args, a4=nargs, a5=fuel) -> r0=err_kind
align 16
kahlua_vm_call_global:
    do
        let s_vm @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, align 16
            s_vm := a0
            invoke vm.vm_call_global_setup
            if r0 ~= 0 then
                if r0 == 5 then
                    a1 = 2
                else
                    a1 := r0
                end
                a0 := s_vm
                invoke vm.vm_eval_finish
                r0 := r1
            else
                a0 := s_vm
                a1 = 0
                invoke vm_run_fast
                a1 := r0
                a0 := s_vm
                invoke vm.vm_eval_finish
                r0 := r1
            end
        end
        ret
    end

// kahlua_vm_call_val(a0=vm, a1=fn_val, a2=args, a3=nargs, a4=fuel) -> r0=err_kind
align 16
kahlua_vm_call_val:
    do
        let s_vm @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, align 16
            s_vm := a0
            invoke vm.vm_call_val_setup
            if r0 ~= 0 then
                if r0 == 5 then
                    a1 = 2
                else
                    a1 := r0
                end
                a0 := s_vm
                invoke vm.vm_eval_finish
                r0 := r1
            else
                a0 := s_vm
                a1 = 0
                invoke vm_run_fast
                a1 := r0
                a0 := s_vm
                invoke vm.vm_eval_finish
                r0 := r1
            end
        end
        ret
    end

// kahlua_vm_call_ref(a0=vm, a1=ref_id, a2=args, a3=nargs, a4=fuel) -> r0=err_kind
align 16
kahlua_vm_call_ref:
    do
        let s_vm @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, align 16
            s_vm := a0
            invoke vm.vm_call_ref_setup
            if r0 ~= 0 then
                if r0 == 5 then
                    a1 = 2
                else
                    a1 := r0
                end
                a0 := s_vm
                invoke vm.vm_eval_finish
                r0 := r1
            else
                a0 := s_vm
                a1 = 0
                invoke vm_run_fast
                a1 := r0
                a0 := s_vm
                invoke vm.vm_eval_finish
                r0 := r1
            end
        end
        ret
    end

// kahlua_vm_resume(a0=vm, a1=yield_id, a2=args, a3=nargs, a4=fuel) -> r0=err_kind
align 16
kahlua_vm_resume:
    do
        let s_vm @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0

        frame save abi.lr, abi.s0, align 16
            s_vm := a0
            invoke vm.vm_resume_setup
            t0 = -2
            if r0 == t0 then
                r0 = mem32[s_vm + 52]       // vm.err_kind
            elseif r0 ~= 0 then
                if r0 == 1 then
                    a1 = 2                  // VM_YIELD
                else
                    a1 := r0
                end
                a0 := s_vm
                invoke vm.vm_resume_finish
            else
                a0 := s_vm
                a1 = 0
                invoke vm_run_fast
                a1 := r0
                a0 := s_vm
                invoke vm.vm_resume_finish
            end
        end
        ret
    end

// kahlua_vm_resume_err(a0=vm, a1=yield_id, a2=err_val, a3=fuel) -> r0=err_kind
align 16
kahlua_vm_resume_err:
    do
        let s_vm @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0

        frame save abi.lr, abi.s0, align 16
            s_vm := a0
            invoke vm.vm_resume_err_setup
            t0 = -2
            if r0 == t0 then
                r0 = mem32[s_vm + 52]       // vm.err_kind
            elseif r0 ~= 0 then
                a1 := r0
                a0 := s_vm
                invoke vm.vm_resume_finish
            else
                a0 := s_vm
                a1 = 0
                invoke vm_run_fast
                a1 := r0
                a0 := s_vm
                invoke vm.vm_resume_finish
            end
        end
        ret
    end

// kahlua_vm_coro_resume(a0=vm, a1=coro_val, a2=args, a3=nargs, a4=fuel) -> r0=err_kind
align 16
kahlua_vm_coro_resume:
    do
        let s_vm @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0

        frame save abi.lr, abi.s0, align 16
            s_vm := a0
            invoke vm.vm_coro_resume_host_setup
            t0 = -2
            if r0 == t0 then
                r0 = mem32[s_vm + 52]       // vm.err_kind
            elseif r0 ~= 0 then
                if r0 == 1 then
                    a1 = 2                  // VM_YIELD
                else
                    a1 := r0
                end
                a0 := s_vm
                invoke vm.vm_resume_finish
            else
                a0 := s_vm
                a1 = 0
                invoke vm_run_fast
                a1 := r0
                a0 := s_vm
                invoke vm.vm_resume_finish
            end
        end
        ret
    end

// vm_jit_compile(a0=vm, a1=proto) -> r0=jit_code (or 0)
align 16
vm_jit_compile:
    do
        frame save abi.lr, align 16
            invoke jit.jit_compile_proto
        end
        ret
    end

end
