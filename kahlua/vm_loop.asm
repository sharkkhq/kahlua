// kahlua/vm_loop.asm — Pinned-Register Portable Dual-Arch (sysv_x64 + aapcs64) Register VM Hot Loop
// Pins vm, pc_ptr, base_ptr, frame_ptr, and fuel in abi.s0..s4 with zero stack spills in hot opcodes.
// Delegates cold/complex opcodes (tables, GC, closures, floats, natives, errors) to vm.vm_step_slow.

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
assert core.VmState.jit_alloc_fn == 208
assert core.VmState.jit_seal_fn == 216
assert core.VmState.small_bins == 232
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
assert core.KClosure.env == 48
assert core.KProtoImm.code == 0
assert core.KProtoImm.proto_len == 32
assert core.KProtoImm.num_params == 40
assert core.KProtoImm.flags == 44
assert core.KProtoImm.max_stack == 48
assert core.KProto.imm == 16
assert core.KProto.consts == 24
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
assert core.KTable.SIZE == 72
assert core.KStr.len == 16
assert core.KStr.hash == 20
assert core.KStr.ptr == 24

KVAL_NIL     = 0
KVAL_BOOL    = 1
KVAL_INT     = 2
KVAL_STR     = 4
KVAL_TABLE   = 5
KVAL_CLOSURE = 6
KVAL_NATIVE  = 7
NATIVE_PRINT      = 1
NATIVE_TOSTRING   = 2
NATIVE_PCALL      = 10
NATIVE_XPCALL     = 52
NATIVE_TABLE_SORT  = 27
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
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract kahlua_vm_eval
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract kahlua_vm_call_global
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract kahlua_vm_call_val
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract kahlua_vm_call_ref
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract kahlua_vm_resume
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract kahlua_vm_resume_err
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract kahlua_vm_coro_resume
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract vm_jit_compile
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

region text

// vm_run_fast(a0=vm, a1=stop_fc) -> r0 (0=OK, -1=ERR)
align 16
vm_run_fast:
    do
        let s_vm @ abi.s0, s_pc @ abi.s1, s_base @ abi.s2, s_fr @ abi.s3, s_fuel @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stop_fc: u64, code_base: u64, consts: u64, nat_slot: u64), align 16
            s_vm := a0
            mem64[stack + frame.stop_fc] = a1
            s_fuel = mem64[s_vm + 120]

        .reload_frame:
            t0 = mem32[s_vm + 140]          // vm.frame_count
            t1 = mem64[stack + frame.stop_fc]
            if t0 <=u t1 then
                mem64[s_vm + 120] = s_fuel
                r0 = 0
                goto .done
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

        .dispatch:
            a0 = mem32[s_pc]                // instr
            s_pc += 4
            t0 := a0
            t0 &= 0xFF                      // op

            match t0
            when 57 goto .op_for_loop_i1    // OP_FOR_LOOP_I1 (hottest!)
            when 21 goto .op_add            // OP_ADD
            when 48 goto .op_call           // OP_CALL
            when 50 goto .op_return         // OP_RETURN
            when 17 goto .op_get_field      // OP_GET_FIELD
            when 18 goto .op_set_field      // OP_SET_FIELD
            when 20 goto .op_self           // OP_SELF
            when 28 goto .op_addi           // OP_ADDI
            when 8  goto .op_get_upval      // OP_GET_UPVAL
            when 46 goto .op_test_lti       // OP_TEST_LTI
            when 43 goto .op_jmp            // OP_JMP
            when 49 goto .op_tailcall       // OP_TAILCALL
            when 1  goto .op_move           // OP_MOVE
            when 14 goto .op_new_table      // OP_NEW_TABLE
            when 47 goto .op_closure        // OP_CLOSURE
            when 10 goto .op_close          // OP_CLOSE
            when 15 goto .op_get_table      // OP_GET_TABLE
            when 16 goto .op_set_table      // OP_SET_TABLE
            when 41 goto .op_lt             // OP_LT
            when 44 goto .op_jmp_false      // OP_JMP_FALSE
            when 53 goto .op_for_loop       // OP_FOR_LOOP
            when 4  goto .op_load_i         // OP_LOAD_I
            when 5  goto .op_load_k         // OP_LOAD_K
            when 22 goto .op_sub            // OP_SUB
            when 23 goto .op_mul            // OP_MUL
            when 26 goto .op_mod            // OP_MOD
            when 11 goto .op_get_global     // OP_GET_GLOBAL
            when 39 goto .op_eq             // OP_EQ
            when 40 goto .op_neq            // OP_NEQ
            when 42 goto .op_le             // OP_LE
            when 45 goto .op_jmp_true       // OP_JMP_TRUE
            when 3  goto .op_load_bool      // OP_LOAD_BOOL
            when 0  goto .dispatch          // OP_NOP
            else goto .slow
            end

        // ---- OP_MOVE: R(A) = R(B) ----
        .op_move:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A)
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base                    // &R(B)
            t0 = mem64[a2 + 0]
            t1 = mem64[a2 + 8]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            goto .dispatch

        // ---- OP_LOAD_BOOL: R(A) = (B != 0); if C != 0 then pc++ ----
        .op_load_bool:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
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
            goto .dispatch

        // ---- OP_LOAD_I: R(A) = sext16(sBx) ----
        .op_load_i:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            a2 := a0
            a2 = sext32(a2)
            a2 >>>= 16                      // sext16(sBx) as i64!
            t0 = KVAL_INT
            mem64[a1 + 0] = t0              // tag=2, aux=0
            mem64[a1 + 8] = a2
            goto .dispatch

        // ---- OP_LOAD_K: R(A) = K(Bx) ----
        .op_load_k:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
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
            goto .dispatch

        // ---- OP_GET_UPVAL: R(A) = *upval(Bx) ----
        .op_get_upval:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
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
            goto .dispatch

        // ---- OP_CLOSE: close open upvals >= R(Bx) (0 or 1 open upval fast path!) ----
        .op_close:
            a3 = mem64[s_vm + 88]           // uv = vm.open_upvals
            if a3 == 0 then
                goto .dispatch
            end
            t0 = mem64[a3 + 24]             // uv.next_open
            if t0 ~= 0 then
                goto .slow
            end
            a1 := a0
            a1 >>= 16                       // Bx
            a1 <<= 4
            a1 += s_base                    // lvl_ptr = &R(Bx)
            a4 = mem64[a3 + 16]             // uv.v: *KVal
            if a4 <u a1 then
                goto .dispatch
            end
            t0 = mem64[a4 + 0]
            t1 = mem64[a4 + 8]
            mem64[a3 + 32] = t0             // uv.closed[0..7]
            mem64[a3 + 40] = t1             // uv.closed[8..15]
            t1 := a3
            t1 += 32                        // &uv.closed
            mem64[a3 + 16] = t1             // uv.v = &uv.closed
            t1 = 0
            mem64[s_vm + 88] = t1           // vm.open_upvals = nil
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
            goto .dispatch

        // ---- OP_GET_GLOBAL: R(A) = _ENV[K(Bx)] (1-probe string hash fast path!) ----
        .op_get_global:
            a1 := a0
            a1 >>= 16                       // Bx
            a1 <<= 4
            a2 = mem64[stack + frame.consts]
            a1 += a2                        // &K(Bx)
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_STR then
                goto .slow
            end
            a2 = mem64[a1 + 8]              // kstr: *KStr
            a3 = mem64[s_fr + 0]            // cl: *KClosure
            a3 = mem64[a3 + 48]             // cl.env: *KTable
            if a3 == 0 then
                a3 = mem64[s_vm + 80]       // fallback vm.env
            end
            t0 = mem32[a3 + 36]             // env.hash_cap
            if t0 == 0 then
                goto .slow
            end
            t1 = mem32[a2 + 20]             // kh = kstr.hash
            t0 -= 1                         // mask = hcap - 1
            a4 := t1
            a4 &= t0                        // idx = kh & mask
            a4 <<= 5                        // idx * 32
            a5 = mem64[a3 + 24]             // env.entries
            a4 += a5                        // ent = &env.entries[idx]
            t0 = mem32[a4 + 0]              // ent.key.tag
            if t0 ~= KVAL_STR then
                goto .slow
            end
            a5 = mem64[a4 + 8]              // ek: *KStr
            if a5 ~= a2 then
                t0 = mem32[a5 + 20]         // ek.hash
                if t0 ~= t1 then
                    goto .slow
                end
                t0 = mem32[a5 + 16]         // ek.len
                t1 = mem32[a2 + 16]         // kstr.len
                if t0 ~= t1 then
                    goto .slow
                end
                if t0 >u 8 then
                    goto .slow
                end
                a5 = mem64[a5 + 24]         // ek.ptr
                a2 = mem64[a2 + 24]         // kstr.ptr
                a1 = 0
                while a1 <u t0 do
                    a3 = mem8[a5 + a1]
                    t1 = mem8[a2 + a1]
                    if a3 ~= t1 then
                        goto .slow
                    end
                    a1 += 1
                end
            end
            t0 = mem32[a4 + 16]             // ent.val.tag
            if t0 == KVAL_NIL then
                goto .slow
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A)
            t0 = mem64[a4 + 16]
            t1 = mem64[a4 + 24]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            goto .dispatch

        // ---- OP_GET_TABLE (1-based integer array fast path!) ----
        .op_get_table:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base                    // &R(B) = tbl
            t0 = mem32[a2 + 0]
            if t0 ~= KVAL_TABLE then
                goto .slow
            end
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base                    // &R(C) = key
            t1 = mem32[a3 + 0]
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a3 + 8]              // key_i64
            a4 -= 1                         // 0-based index (unsigned wrap catches <= 0!)
            a5 = mem64[a2 + 8]              // tbl: *KTable
            t0 = mem32[a5 + 32]             // tbl.arr_cap
            if a4 >=u t0 then
                goto .slow
            end
            t1 = mem64[a5 + 16]             // tbl.arr
            a4 <<= 4
            a4 += t1                        // &tbl.arr[key - 1]
            t0 = mem32[a4 + 0]              // slot tag
            if t0 == KVAL_NIL then
                t1 = mem64[a5 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto .slow
                end
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A)
            t0 = mem64[a4 + 0]
            t1 = mem64[a4 + 8]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            goto .dispatch

        // ---- OP_SET_TABLE (1-based integer array fast path!) ----
        .op_set_table:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A) = tbl
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_TABLE then
                goto .slow
            end
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base                    // &R(B) = key
            t1 = mem32[a2 + 0]
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a2 + 8]              // key_i64
            a4 -= 1
            a5 = mem64[a1 + 8]              // tbl: *KTable
            t0 = mem32[a5 + 32]             // tbl.arr_cap
            if a4 >=u t0 then
                goto .slow
            end
            t1 = mem64[a5 + 16]             // tbl.arr
            a4 <<= 4
            a4 += t1                        // &tbl.arr[key - 1]
            t0 = mem32[a4 + 0]              // existing slot tag
            if t0 == KVAL_NIL then
                t1 = mem64[a5 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto .slow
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
            goto .dispatch

        // ---- OP_NEW_TABLE: R(A) = ktable_new(vm, B, C) ----
        .op_new_table:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF                      // A
            mem64[stack + frame.nat_slot] = a1
            a1 := a0
            a1 >>= 16
            a1 &= 0xFF                      // nseq = B
            a2 := a0
            a2 >>= 24                       // nrec = C
            a0 := s_vm
            mem64[s_vm + 120] = s_fuel
            invoke core.ktable_new
            if r0 == 0 then
                a0 := s_vm
                invoke vm.vm_on_native_err
                goto .done
            end
            a1 = mem64[stack + frame.nat_slot]
            a1 <<= 4
            a1 += s_base                    // &R(A)
            t0 = KVAL_TABLE
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = r0
            goto .dispatch

        // ---- OP_CLOSURE: R(A) = closure(proto[Bx]) ----
        .op_closure:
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
                goto .done
            end
            goto .dispatch

        // ---- OP_GET_FIELD: R(A) = R(B)[K(C)] (1-probe string hash fast path!) ----
        .op_get_field:
            a1 := a0
            a1 >>= 16
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(B) = tbl_v
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_TABLE then
                goto .slow
            end
            a3 = mem64[a1 + 8]              // tbl: *KTable
            t0 = mem32[a3 + 36]             // tbl.hash_cap
            if t0 == 0 then
                goto .slow
            end
            a2 := a0
            a2 >>= 24                       // C = const idx
            a2 <<= 4
            a4 = mem64[stack + frame.consts]
            a2 += a4                        // &K(C)
            a2 = mem64[a2 + 8]              // kstr: *KStr
            t1 = mem32[a2 + 20]             // kh = kstr.hash
            t0 -= 1                         // mask = hcap - 1
            a4 := t1
            a4 &= t0                        // idx = kh & mask
            a4 <<= 5                        // idx * 32
            a5 = mem64[a3 + 24]             // tbl.entries
            a4 += a5                        // ent = &tbl.entries[idx]
            t0 = mem32[a4 + 0]              // ent.key.tag
            if t0 ~= KVAL_STR then
                goto .slow
            end
            a5 = mem64[a4 + 8]              // ek: *KStr
            if a5 ~= a2 then
                t0 = mem32[a5 + 20]         // ek.hash
                if t0 ~= t1 then
                    goto .slow
                end
                t0 = mem32[a5 + 16]         // ek.len
                t1 = mem32[a2 + 16]         // kstr.len
                if t0 ~= t1 then
                    goto .slow
                end
                if t0 >u 8 then
                    goto .slow
                end
                a5 = mem64[a5 + 24]         // ek.ptr
                a2 = mem64[a2 + 24]         // kstr.ptr
                a1 = 0
                while a1 <u t0 do
                    a3 = mem8[a5 + a1]
                    t1 = mem8[a2 + a1]
                    if a3 ~= t1 then
                        goto .slow
                    end
                    a1 += 1
                end
            end
            t0 = mem32[a4 + 16]             // ent.val.tag
            if t0 == KVAL_NIL then
                a1 := a0
                a1 >>= 16
                a1 &= 0xFF
                a1 <<= 4
                a1 += s_base                // &R(B) = tbl_v
                t1 = mem64[a1 + 8]          // tbl: *KTable
                t1 = mem64[t1 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto .slow
                end
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A)
            t0 = mem64[a4 + 16]
            t1 = mem64[a4 + 24]
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = t1
            goto .dispatch

        // ---- OP_SET_FIELD: R(A)[K(B)] = R(C) (1-probe string hash fast path!) ----
        .op_set_field:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A) = tbl_v
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_TABLE then
                goto .slow
            end
            a5 := a0
            a5 >>= 24
            a5 <<= 4
            a5 += s_base                    // &R(C) = val_v
            t1 = mem32[a5 + 0]
            if t1 == KVAL_NIL then
                goto .slow
            end
            a3 = mem64[a1 + 8]              // tbl: *KTable
            t0 = mem32[a3 + 36]             // hcap = tbl.hash_cap
            if t0 == 0 then
                goto .slow
            end
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a4 = mem64[stack + frame.consts]
            a2 += a4                        // &K(B)
            a2 = mem64[a2 + 8]              // kstr: *KStr
            t1 = mem32[a2 + 20]             // kh = kstr.hash
            a1 := t0
            a1 -= 1                         // mask = hcap - 1
            a4 := t1
            a4 &= a1                        // idx = kh & mask
            a4 <<= 5                        // idx * 32
            a1 = mem64[a3 + 24]             // tbl.entries
            a4 += a1                        // ent = &tbl.entries[idx]
            t1 = mem32[a4 + 0]              // etag = ent.key.tag
            if t1 == KVAL_NIL then
                // Empty slot: if tbl has metatable, slow path must check __newindex
                t1 = mem64[a3 + 56]         // tbl.metatable
                if t1 ~= 0 then
                    goto .slow
                end
                // Check load factor (hused < hcap - (hcap >> 2))
                a1 := t0
                a1 >>= 2
                t0 -= a1                    // max_load = hcap - (hcap >> 2)
                a1 = mem32[a3 + 40]         // hused = tbl.hash_used
                if a1 >=u t0 then
                    goto .slow
                end
                t0 = KVAL_STR
                mem64[a4 + 0] = t0          // ent.key.tag = KVAL_STR, aux = 0
                mem64[a4 + 8] = a2          // ent.key.data = kstr
                t0 = mem64[a5 + 0]
                t1 = mem64[a5 + 8]
                mem64[a4 + 16] = t0
                mem64[a4 + 24] = t1
                a1 += 1
                mem32[a3 + 40] = a1         // tbl.hash_used += 1
                a1 = mem32[a3 + 44]
                a1 += 1
                mem32[a3 + 44] = a1         // tbl.hash_live += 1
                // Incremental GC backward barrier on tbl (a3) for fresh string key + val insert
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
                goto .dispatch
            end
            if t1 == KVAL_STR then
                a1 = mem64[a4 + 8]          // ek
                if a1 ~= a2 then
                    goto .slow
                end
                a1 = mem32[a4 + 16]         // old ent.val.tag (keep in a1 for barrier check)
                if a1 == KVAL_NIL then
                    t1 = mem64[a3 + 56]     // tbl.metatable
                    if t1 ~= 0 then
                        goto .slow
                    end
                    t0 = mem32[a3 + 44]
                    t0 += 1
                    mem32[a3 + 44] = t0     // tbl.hash_live += 1
                end
                t0 = mem64[a5 + 0]
                t1 = mem64[a5 + 8]
                mem64[a4 + 16] = t0
                mem64[a4 + 24] = t1
                // Backward barrier on soft-deleted revival (old tag == NIL) OR storing GC val (tag >= 4)
                t0 = mem32[a5 + 0]
                if a1 == KVAL_NIL then
                    goto .set_field_bar
                end
                if t0 <u KVAL_STR then
                    goto .dispatch
                end
            .set_field_bar:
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
                goto .dispatch
            end
            goto .slow

        // ---- OP_SELF: R(A+1) = R(B); R(A) = R(B)[K(C)] ----
        .op_self:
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
                goto .dispatch
            end
            if r0 <s 0 then
                goto .done
            end
            // r0 == 1 (pcall-unwound) or r0 == 2 (__index function ran -> stack/frames may have moved)
            goto .reload_frame

        // ---- OP_ADD / OP_SUB / OP_MUL (KVAL_INT fast path!) ----
        .op_add:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base                    // &R(B)
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base                    // &R(C)
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 += a5
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A)
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            goto .dispatch

        .op_sub:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 -= a5
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            goto .dispatch

        .op_mul:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            a4 *= a5
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            goto .dispatch

        // ---- OP_MOD (non-negative lhs, positive rhs KVAL_INT fast path!) ----
        .op_mod:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base                    // &R(B)
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base                    // &R(C)
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a1 = mem64[a2 + 8]              // lhs
            a3 = mem64[a3 + 8]              // rhs
            if a1 <s 0 then
                goto .slow
            end
            if a3 <=s 0 then
                goto .slow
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
            a2 >>= 8
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base                    // &R(A)
            t0 = KVAL_INT
            mem64[a2 + 0] = t0
            mem64[a2 + 8] = a1
            goto .dispatch

        // ---- OP_ADDI: R(A) = R(B) + sext8(C) ----
        .op_addi:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base
            t0 = mem32[a2 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            a3 := a0
            a3 = sext32(a3)
            a3 >>>= 24                      // sext8(C) as i64!
            a4 = mem64[a2 + 8]
            a4 += a3
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = KVAL_INT
            mem64[a1 + 0] = t0
            mem64[a1 + 8] = a4
            goto .dispatch

        // ---- OP_EQ / OP_NEQ / OP_LT / OP_LE (KVAL_INT fast path!) ----
        .op_eq:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            if a4 == a5 then
                t1 = 1
            else
                t1 = 0
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            goto .dispatch

        .op_neq:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            if a4 ~= a5 then
                t1 = 1
            else
                t1 = 0
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            goto .dispatch

        .op_lt:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            if a4 <s a5 then
                t1 = 1
            else
                t1 = 0
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            goto .dispatch

        .op_le:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF
            a2 <<= 4
            a2 += s_base
            a3 := a0
            a3 >>= 24
            a3 <<= 4
            a3 += s_base
            t0 = mem32[a2 + 0]
            t1 = mem32[a3 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if t1 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a2 + 8]
            a5 = mem64[a3 + 8]
            if a4 <=s a5 then
                t1 = 1
            else
                t1 = 0
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = KVAL_BOOL
            mem32[a1 + 0] = t0
            mem32[a1 + 4] = t1
            t0 = 0
            mem64[a1 + 8] = t0
            goto .dispatch

        // ---- OP_JMP: s_pc += sext24(sJ) << 2 (fuel check on backedges) ----
        .op_jmp:
            a1 := a0
            a1 = sext32(a1)
            a1 >>>= 8
            if a1 <s 0 then
                if s_fuel == 0 then
                    goto .fuel_zero
                end
                s_fuel -= 1
            end
            a1 <<= 2
            s_pc += a1
            goto .dispatch

        // ---- OP_JMP_FALSE / OP_JMP_TRUE ----
        .op_jmp_false:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = mem32[a1 + 0]
            if t0 == KVAL_NIL then
                goto .do_jmp_sbx
            end
            if t0 == KVAL_BOOL then
                t1 = mem32[a1 + 4]
                if t1 == 0 then
                    goto .do_jmp_sbx
                end
            end
            goto .dispatch

        .op_jmp_true:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = mem32[a1 + 0]
            if t0 == KVAL_NIL then
                goto .dispatch
            end
            if t0 == KVAL_BOOL then
                t1 = mem32[a1 + 4]
                if t1 == 0 then
                    goto .dispatch
                end
            end
        .do_jmp_sbx:
            a2 := a0
            a2 = sext32(a2)
            a2 >>>= 16
            if a2 <s 0 then
                if s_fuel == 0 then
                    goto .fuel_zero
                end
                s_fuel -= 1
            end
            a2 <<= 2
            s_pc += a2
            goto .dispatch

        // ---- OP_TEST_LTI: if (R(A) < sext8(B)) == (C != 0) then s_pc += 4 ----
        .op_test_lti:
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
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
            goto .dispatch

        // ---- OP_FOR_LOOP_I1 (quickened step==1 integer loop!) ----
        .op_for_loop_i1:
            t0 = mem64[s_vm + 88]           // vm.open_upvals
            if t0 ~= 0 then
                goto .slow
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A) = init_v
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            a4 = mem64[a1 + 40]             // sv
            if a4 ~= 1 then
                t1 = 53
                mem8[s_pc - 4] = t1         // de-quicken back to OP_FOR_LOOP
                goto .slow
            end
            if s_fuel == 0 then
                goto .fuel_zero
            end
            s_fuel -= 1
            a2 = mem64[a1 + 8]              // iv
            a3 = mem64[a1 + 24]             // lv
            if a2 >=s a3 then
                goto .dispatch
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
            // Tier 1 JIT OSR re-entry (safe with 3-strike deopt blacklist)
            t0 = mem64[s_vm + 216]          // vm.jit_seal_fn
            if t0 ~= 0 then
                a4 = mem64[s_fr + 0]        // cl
                a4 = mem64[a4 + 16]         // p
                t1 = mem32[a4 + 72]         // p.hot_count
                t0 = -1
                t0 >>= 32                   // 0xFFFFFFFF
                if t1 ~= t0 then
                    a1 = mem64[a4 + 64]     // p.jit_code
                    if a1 == 0 then
                        t0 := t1
                        t0 &= 0xFFFF
                        if t0 <=u 1 then
                            t1 += 2
                            mem32[a4 + 72] = t1
                            mem64[s_vm + 120] = s_fuel
                            a0 := s_vm
                            a1 := a4
                            invoke vm_jit_compile
                            a1 := r0
                        end
                    end
                    if a1 ~= 0 then
                        t1 = mem64[stack + frame.code_base]
                        a5 := s_pc
                        a5 -= t1
                        a5 >>= 2            // entry_pc = loop body PC
                        goto .enter_jit
                    end
                end
            end
            goto .dispatch

        // ---- OP_FOR_LOOP (KVAL_INT & no open_upvals fast path + self-quickening to I1!) ----
        .op_for_loop:
            t0 = mem64[s_vm + 88]           // vm.open_upvals
            if t0 ~= 0 then
                goto .slow
            end
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
            a1 += s_base                    // &R(A) = init_v
            t0 = mem32[a1 + 0]
            if t0 ~= KVAL_INT then
                goto .slow
            end
            if s_fuel == 0 then
                goto .fuel_zero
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
                    goto .dispatch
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
                // Tier 1 JIT OSR trigger: if host registered W^X hooks or slab, compile & enter loop body!
                t0 = mem64[s_vm + 216]      // vm.jit_seal_fn
                if t0 ~= 0 then
                    a4 = mem64[s_fr + 0]    // cl
                    a4 = mem64[a4 + 16]     // p
                    t1 = mem32[a4 + 72]     // p.hot_count
                    t0 = -1
                    t0 >>= 32               // 0xFFFFFFFF
                    if t1 ~= t0 then
                        a1 = mem64[a4 + 64] // p.jit_code
                        if a1 == 0 then
                            mem64[s_vm + 120] = s_fuel
                            a0 := s_vm
                            a1 := a4
                            invoke vm_jit_compile
                            a1 := r0
                        end
                        if a1 ~= 0 then
                            t1 = mem64[stack + frame.code_base]
                            a5 := s_pc
                            a5 -= t1
                            a5 >>= 2        // entry_pc = loop body PC
                            goto .enter_jit
                        end
                    end
                end
                goto .dispatch
            end
            if a4 >s 0 then
                a5 := a3
                a5 -= a2                    // (u64)(lv - iv)
                if a5 <u a4 then
                    goto .dispatch
                end
            else
                a5 := a2
                a5 -= a3                    // (u64)(iv - lv)
                t1 = 0
                t1 -= a4                    // (u64)(-sv)
                if a5 <u t1 then
                    goto .dispatch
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
            goto .dispatch

        // ---- OP_CALL (non-vararg Lua closure fast path!) ----
        .op_call:
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF                      // B
            if a2 == 0 then
                goto .slow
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
                    goto .slow
                end
                t1 := a0
                t1 >>= 24                   // C
                if t1 ~= 2 then
                    goto .slow              // only fast-path C == 2 (ret_want == 1)
                end
                t0 = mem32[a3 + 4]          // nat_id = fn_v.aux
                if t0 == NATIVE_PCALL then
                    goto .slow
                end
                if t0 == NATIVE_XPCALL then
                    goto .slow
                end
                if t0 == NATIVE_PRINT then
                    goto .slow
                end
                if t0 == NATIVE_TOSTRING then
                    goto .slow
                end
                if t0 == NATIVE_TABLE_SORT then
                    if a2 >=u 2 then
                        goto .slow
                    end
                end
                if t0 == NATIVE_STRING_GSUB then
                    goto .slow
                end
                if t0 == NATIVE_LOAD then
                    goto .slow
                end
                if t0 == NATIVE_CORO_CREATE then
                    goto .slow
                end
                if t0 == NATIVE_CORO_RESUME then
                    goto .slow
                end
                if t0 == NATIVE_CORO_YIELD then
                    goto .slow
                end
                if t0 == NATIVE_CORO_WRAP then
                    goto .slow
                end
                if t0 == NATIVE_REQUIRE then
                    goto .slow
                end
                if t0 == NATIVE_STRING_DUMP then
                    goto .slow
                end
                if s_fuel == 0 then
                    goto .fuel_zero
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
                        a2 = 1
                        invoke vm.vm_on_host_yield
                        if r0 ~= 0 then
                            goto .done
                        end
                        goto .reload_frame
                    end
                    a0 := s_vm
                    invoke vm.vm_on_native_err
                    if r0 ~= 0 then
                        goto .done
                    end
                    goto .reload_frame
                end

                // Success (r0 = nret >= 0): recompute s_base in case stack grew
                t0 = mem32[s_fr + 20]       // fr.base
                s_base := t0
                s_base <<= 4
                t1 = mem64[s_vm + 56]       // vm.stack
                s_base += t1

                a1 = mem64[stack + frame.nat_slot]  // call_slot
                a2 := a1
                a2 <<= 4
                a2 += t1                    // dst = &vm.stack[call_slot]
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
                mem32[s_vm + 148] = a1      // vm.last_nret = call_slot + 1
                goto .dispatch
            end
            t0 = mem32[s_vm + 140]          // vm.frame_count
            t1 = mem32[s_vm + 196]          // vm.frame_cap
            if t0 >=u t1 then
                goto .slow
            end
            a4 = mem64[a3 + 8]              // ccl: *KClosure
            a5 = mem64[a4 + 16]             // cp: *KProto
            t0 = mem64[a5 + 16]             // cp_imm: *KProtoImm
            t1 = mem32[t0 + 44]             // cp_imm.flags
            t1 &= 1                         // PROTO_VARARG
            if t1 ~= 0 then
                goto .slow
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
                goto .slow
            end
            if s_fuel == 0 then
                goto .fuel_zero
            end
            s_fuel -= 1

            // Save caller fr.pc = (s_pc - code_base) >> 2
            t1 = mem64[stack + frame.code_base]
            a1 := s_pc
            a1 -= t1
            a1 >>= 2
            mem32[s_fr + 16] = a1

            // Zero-pad registers [nargs .. cms - 1] in callee frame (a3 = cbase, a2 = nargs, t0 = cms)
            // Compute new s_base = vm.stack + (cbase << 4)
            s_base := a3
            s_base <<= 4
            t1 = mem64[s_vm + 56]
            s_base += t1
            a1 := a2                        // i = nargs
            a1 <<= 4
            a1 += s_base                    // ptr = &R(nargs)
            a2 := t0
            a2 <<= 4
            a2 += s_base                    // end_ptr = &R(cms)
            t1 = 0
            while a1 <u a2 do
                mem64[a1 + 0] = t1
                mem64[a1 + 8] = t1
                a1 += 16
            end

            // Push new CallFrame at s_fr + 48
            s_fr += 48
            mem64[s_fr + 0] = a4            // fr.closure = ccl
            t1 = 0
            mem64[s_fr + 8] = t1             // fr.vararg_tab = nil
            t1 = 0
            mem32[s_fr + 16] = t1            // fr.pc = 0
            mem32[s_fr + 20] = a3           // fr.base = cbase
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
            t1 = 0
            mem32[s_fr + 32] = t1            // fr.is_pcall = 0
            mem32[s_fr + 36] = t0           // fr.num_locals = cms
            mem32[s_fr + 40] = t1            // fr.msgh_slot = 0

            // vm.frame_count += 1; vm.stack_top = cbase + cms
            t1 = mem32[s_vm + 140]
            t1 += 1
            mem32[s_vm + 140] = t1
            a3 += 1                         // cbase
            a3 += t0                        // cbase + cms
            mem32[s_vm + 136] = a3

            // Switch s_pc, code_base, consts to callee proto (a5)
            t0 = mem64[a5 + 16]             // cp.imm
            s_pc = mem64[t0 + 0]            // cp.imm.code
            mem64[stack + frame.code_base] = s_pc
            t0 = mem64[a5 + 24]             // cp.consts
            mem64[stack + frame.consts] = t0

            // Tier 1 JIT function-entry trigger (opt-in via vm.jit_seal_fn)
            t0 = mem64[s_vm + 216]
            if t0 ~= 0 then
                t1 = mem32[a5 + 72]         // cp.hot_count
                t0 = -1
                t0 >>= 32                   // 0xFFFFFFFF
                if t1 ~= t0 then
                    a1 = mem64[a5 + 64]     // cp.jit_code
                    if a1 ~= 0 then
                        a5 = 0              // entry_pc = 0
                        goto .enter_jit
                    end
                    t0 := t1
                    t0 &= 0xFFFF
                    if t0 <u 4 then
                        t1 += 1
                        mem32[a5 + 72] = t1
                        if t1 == 4 then
                            mem64[s_vm + 120] = s_fuel
                            a0 := s_vm
                            a1 := a5
                            invoke vm_jit_compile
                            a1 := r0
                            if a1 ~= 0 then
                                a5 = 0
                                goto .enter_jit
                            end
                        end
                    end
                end
            end
            goto .dispatch

        // ---- Tier 1 JIT Invocation & OSR Deopt Handoff (a1=jit_code, a5=entry_pc) ----
        .enter_jit:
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
                goto .reload_frame
            end
            t0 = -1
            if r0 == t0 then
                goto .fuel_zero
            end
            t0 = -2
            if r0 == t0 then
                // JIT already materialized CallFrames & updated fr.pc / vm.frame_count / vm.stack_top
                goto .reload_frame
            end
            // OSR deopt at bytecode PC (r0 - 1)
            r0 -= 1
            mem32[s_fr + 16] = r0           // fr.pc = deopt_pc
            // 3-strike OSR deopt blacklist in upper 16 bits of p.hot_count
            a1 = mem64[s_fr + 0]            // cl
            a1 = mem64[a1 + 16]             // p = cl.proto
            a2 = mem32[a1 + 72]             // hc = p.hot_count
            t0 = -1
            t0 >>= 32                       // 0xFFFFFFFF
            if a2 ~= t0 then
                t1 = 1
                t1 <<= 16                   // 0x10000
                a2 += t1
                t1 = 3
                t1 <<= 16                   // 0x30000
                if a2 >=u t1 then
                    mem32[a1 + 72] = t0     // blacklisted; demote LRU to 0 so slab reclaims it first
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
                    mem32[a1 + 72] = a2
                end
            end
            goto .reload_frame

        // ---- OP_TAILCALL (non-vararg Lua closure fast path!) ----
        .op_tailcall:
            t0 = mem64[s_vm + 88]           // vm.open_upvals
            if t0 ~= 0 then
                // If current frame's proto has no child protos (proto_len == 0), it cannot have open upvals in its own frame!
                t1 = mem64[s_fr + 0]        // cur cl
                t1 = mem64[t1 + 16]         // cur p
                t1 = mem64[t1 + 16]         // cur p.imm
                t1 = mem32[t1 + 32]         // cur imm.proto_len
                if t1 ~= 0 then
                    goto .slow
                end
            end
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF                      // B
            if a2 == 0 then
                goto .slow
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
                goto .slow
            end
            a4 = mem64[a3 + 8]              // ccl
            a5 = mem64[a4 + 16]             // cp
            t0 = mem64[a5 + 16]             // cp.imm
            t1 = mem32[t0 + 44]             // cp.imm.flags
            t1 &= 1
            if t1 ~= 0 then
                goto .slow
            end
            t0 = mem32[t0 + 48]             // cms = cp.imm.max_stack
            t1 = mem32[s_fr + 20]           // base
            t1 += t0
            t1 += 16
            a1 = mem32[s_vm + 192]          // stack_cap
            if t1 >u a1 then
                goto .slow
            end
            if s_fuel == 0 then
                goto .fuel_zero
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
                        goto .enter_jit
                    end
                    t0 := t1
                    t0 &= 0xFFFF
                    if t0 <u 4 then
                        t1 += 1
                        mem32[a5 + 72] = t1
                        if t1 == 4 then
                            mem64[s_vm + 120] = s_fuel
                            a0 := s_vm
                            a1 := a5
                            invoke vm_jit_compile
                            a1 := r0
                            if a1 ~= 0 then
                                a5 = 0
                                goto .enter_jit
                            end
                        end
                    end
                end
            end
            goto .dispatch

        // ---- OP_RETURN (single return, non-pcall, no frame-local open_upvals fast path!) ----
        .op_return:
            t0 = mem64[s_vm + 88]           // vm.open_upvals
            if t0 ~= 0 then
                // If current frame's proto has no child protos (proto_len == 0), it cannot have open upvals in its own frame!
                t1 = mem64[s_fr + 0]        // cur cl
                t1 = mem64[t1 + 16]         // cur p
                t1 = mem64[t1 + 16]         // cur p.imm
                t1 = mem32[t1 + 32]         // cur imm.proto_len
                if t1 ~= 0 then
                    goto .slow
                end
            end
            a2 := a0
            a2 >>= 16
            a2 &= 0xFF                      // B
            if a2 ~= 2 then
                goto .slow
            end
            t0 = mem32[s_fr + 32]           // fr.is_pcall
            if t0 ~= 0 then
                goto .slow
            end
            t1 = mem32[s_fr + 28]           // fr.ret_want
            if t1 ~= 1 then
                goto .slow
            end

            // Copy R(A) -> vm.stack[fr.func_slot]
            a1 := a0
            a1 >>= 8
            a1 &= 0xFF
            a1 <<= 4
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

            // Pop frame
            t1 = mem32[s_vm + 140]
            t1 -= 1
            mem32[s_vm + 140] = t1
            a1 = mem64[stack + frame.stop_fc]
            if t1 <=u a1 then
                mem32[s_vm + 136] = a2
                mem64[s_vm + 120] = s_fuel
                r0 = 0
                goto .done
            end

            // Restore caller frame directly into pinned regs!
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
            a5 = mem64[a5 + 16]             // caller p
            t1 = mem64[a5 + 24]             // caller p.consts
            mem64[stack + frame.consts] = t1
            t0 = mem64[a5 + 16]             // caller p.imm
            t0 = mem64[t0 + 0]              // caller imm.code
            mem64[stack + frame.code_base] = t0
            a1 = mem32[s_fr + 16]           // caller fr.pc
            a1 <<= 2
            s_pc := t0
            s_pc += a1
            goto .dispatch

        // ---- Slow Path Bridge to Hydro vm.vm_step_slow ----
        .slow:
            if s_fuel == 0 then
                goto .fuel_zero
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
                goto .done
            end
            goto .reload_frame

        .fuel_zero:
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

        .done:
        end
        ret
    end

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
