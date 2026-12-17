// tests/host_test.asm — Portable Dual-Arch + macOS (sysv_x64, aapcs64, darwin_a64) Verification Suite for Kahlua Lua 5.5 VM

if_abi darwin_a64
    org 0x100000000
    import "std/macho64_exe.asm" as mo_exe
    import "std/abi/darwin.asm" as dsys
else
    org 0x400000
    import "std/elf64_exe.asm" as elf_exe
    import "std/abi/linux.asm" as lsys
end
import "std/os/io.asm" as osio
import "std/os/vm.asm" as osvm
import "kahlua/lib.asm" as kahlua
if_abi sysv_x64
    import "kahlua/jit_x64.asm" as jit_x64_mod
end

HEAP_BYTES = 131072   // Exact 128 KiB heap (proves GC stress test inside 128 KiB!)
OUT_CAP    = 1024

ehdr:
if_abi darwin_a64
    emit mo_exe.hdr_minimal_bss(entry=_start, base=ehdr, text_end=text_end, file_end=file_end, bss_size=bss_end - bss_start)
else
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)
end

// ---- Contracts ----

contract print_str
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract run_test_ok
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_err
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_7
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_11
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_12
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_13
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_14
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_15
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_16
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_17
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract t18_jit_write_begin
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract t18_jit_seal
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

if_abi sysv_x64
    contract t18_win64_jit_cb
        callback
        inputs    rcx, rdx, r8, r9
        outputs   rax, rdx
        clobbers  rax, rcx, rdx, r8, r9, r10, r11, flags
        stack_net 0
    end

    contract t18_win64_trampoline
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
        outputs   abi.ret0, abi.ret1
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end

    contract run_test_18_win64
        inputs    none
        outputs   abi.ret0
        clobbers  abi.volatile, flags
        stack_net 0
    end
else
    contract run_test_18_win64
        inputs    none
        outputs   abi.ret0
        clobbers  abi.volatile, flags
        stack_net 0
    end
end

contract run_test_18
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_19
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract run_test_20
    inputs    none
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract host_fn_dispatch
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract host_main
    inputs    none
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

// ---- Entry Point ----

align 16
_start:
if_abi darwin_a64
    bl host_main
    mov x16, dsys.SYS_EXIT
    svc 0x80
    brk 0
elseif_arch aarch64
    bl host_main
    mov x8, lsys.SYS_EXIT_GROUP
    svc 0
    brk 0
else
    and rsp, -16
    call host_main
    mov rdi, rax
    mov eax, lsys.SYS_EXIT_GROUP
    syscall
    ud2
end

// ---- Helpers ----

// print_str(arg0=ptr, arg1=len)
align 16
print_str:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        frame save abi.lr, align 16
            a2 := a1
            a1 := a0
            a0 = osio.STDOUT_FD
            invoke osio.write_all
        end
        ret
    end

// run_test_ok(arg0=name, arg1=name_len, arg2=src, arg3=src_len, arg4=exp, arg5=exp_len)
align 16
run_test_ok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_name @ abi.s0, s_nlen @ abi.s1, s_src @ abi.s2, s_slen @ abi.s3, s_exp @ abi.s4, s_elen @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_name := a0
            s_nlen := a1
            s_src  := a2
            s_slen := a3
            s_exp  := a4
            s_elen := a5

            // Init fresh VM
            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0 ~= 0 then
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                a0 := s_name
                a1 := s_nlen
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                // Eval
                addr @a0, test_vm
                a1 := s_src
                a2 := s_slen
                movi @a3, 2000000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                // r0 = out_len, r1 = err
                if r1:32 ~= 0 then
                    s_src := r0
                    addr @a0, s_fail
                    a1 = 7
                    invoke print_str
                    a0 := s_name
                    a1 := s_nlen
                    invoke print_str
                    addr @a0, s_got_err
                    a1 = 11
                    invoke print_str
                    addr @a0, test_out
                    a1 := s_src
                    invoke print_str
                    addr @a0, s_nl
                    a1 = 1
                    invoke print_str
                    addr @t0, n_fail
                    t1 = mem64[t0]
                    t1 += 1
                    mem64[t0] = t1
                else
                    // Compare length & bytes
                    s_src := r0
                    s_slen = 1
                    if s_src ~= s_elen then
                        s_slen = 0
                    else
                        t0 = 0
                        addr @a0, test_out
                        while t0 <u s_elen do
                            a1 = mem8[a0 + t0]
                            a2 = mem8[s_exp + t0]
                            if a1 ~= a2 then
                                s_slen = 0
                                break
                            end
                            t0 += 1
                        end
                    end

                    if s_slen ~= 0 then
                        addr @a0, s_pass
                        a1 = 7
                        invoke print_str
                        a0 := s_name
                        a1 := s_nlen
                        invoke print_str
                        addr @a0, s_nl
                        a1 = 1
                        invoke print_str
                        addr @t0, n_pass
                        t1 = mem64[t0]
                        t1 += 1
                        mem64[t0] = t1
                    else
                        addr @a0, s_fail
                        a1 = 7
                        invoke print_str
                        a0 := s_name
                        a1 := s_nlen
                        invoke print_str
                        addr @a0, s_got_out
                        a1 = 7
                        invoke print_str
                        addr @a0, test_out
                        a1 := s_src
                        invoke print_str
                        addr @a0, s_exp_out
                        a1 = 7
                        invoke print_str
                        a0 := s_exp
                        a1 := s_elen
                        invoke print_str
                        addr @a0, s_nl
                        a1 = 1
                        invoke print_str
                        addr @t0, n_fail
                        t1 = mem64[t0]
                        t1 += 1
                        mem64[t0] = t1
                    end
                end
            end
        end
        ret
    end

// run_test_err(arg0=name, arg1=name_len, arg2=src, arg3=src_len, arg4=expected_err_code, arg5=fuel)
align 16
run_test_err:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_name @ abi.s0, s_nlen @ abi.s1, s_src @ abi.s2, s_slen @ abi.s3, s_exp @ abi.s4, s_fuel @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_name := a0
            s_nlen := a1
            s_src  := a2
            s_slen := a3
            s_exp  := a4
            s_fuel := a5

            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0 == 0 then
                addr @a0, test_vm
                a1 := s_src
                a2 := s_slen
                a3 := s_fuel
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 == s_exp:32 then
                    addr @a0, s_pass
                    a1 = 7
                    invoke print_str
                    a0 := s_name
                    a1 := s_nlen
                    invoke print_str
                    addr @a0, s_nl
                    a1 = 1
                    invoke print_str
                    addr @t0, n_pass
                    t1 = mem64[t0]
                    t1 += 1
                    mem64[t0] = t1
                else
                    addr @a0, s_fail
                    a1 = 7
                    invoke print_str
                    a0 := s_name
                    a1 := s_nlen
                    invoke print_str
                    addr @a0, s_nl
                    a1 = 1
                    invoke print_str
                    addr @t0, n_fail
                    t1 = mem64[t0]
                    t1 += 1
                    mem64[t0] = t1
                end
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                a0 := s_name
                a1 := s_nlen
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 7: External zero-copy string (equality + table key lookup both ways)
align 16
run_test_7:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_ok = 0
            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0 == 0 then
                addr @a0, test_vm
                addr @a1, ext_ro_val
                movi @a2, ext_ro_val_e - ext_ro_val
                invoke kahlua.kahlua_new_ext_str
                a3 := r0
                addr @a0, test_vm
                addr @a1, ext_name
                a2 = 3
                invoke kahlua.kahlua_set_global_str
                addr @a0, test_vm
                addr @a1, tc_7
                movi @a2, tc_7_e - tc_7
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 == 0 then
                    movi @t1, te_7_e - te_7
                    if r0 == t1 then
                        s_ok = 1
                        t0 = 0
                        addr @a0, test_out
                        addr @a1, te_7
                        while t0 <u t1 do
                            a2 = mem8[a0 + t0]
                            a3 = mem8[a1 + t0]
                            if a2 ~= a3 then
                                s_ok = 0
                                break
                            end
                            t0 += 1
                        end
                    end
                end
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_7
                movi @a1, tn_7_e - tn_7
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_7
                movi @a1, tn_7_e - tn_7
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 11: Host native registration & dispatch
align 16
run_test_11:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_ok = 0
            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0 == 0 then
                addr @a0, test_vm
                addr @a1, host_fn_dispatch
                invoke kahlua.kahlua_set_host_dispatch

                addr @a0, test_vm
                addr @a1, host_fn_name
                a2 = 8
                a3 = 101
                invoke kahlua.kahlua_register_native

                addr @a0, test_vm
                addr @a1, host_add2_name
                a2 = 9
                a3 = 102
                invoke kahlua.kahlua_register_native

                addr @a0, test_vm
                addr @a1, host_sum6_name
                a2 = 9
                a3 = 103
                invoke kahlua.kahlua_register_native

                addr @a0, test_vm
                addr @a1, host_gc_name
                a2 = 7
                a3 = 104
                invoke kahlua.kahlua_register_native

                addr @a0, test_vm
                addr @a1, tc_11
                movi @a2, tc_11_e - tc_11
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 == 0 then
                    movi @t1, te_11_e - te_11
                    if r0 == t1 then
                        s_ok = 1
                        t0 = 0
                        addr @a0, test_out
                        addr @a1, te_11
                        while t0 <u t1 do
                            a2 = mem8[a0 + t0]
                            a3 = mem8[a1 + t0]
                            if a2 ~= a3 then
                                s_ok = 0
                                break
                            end
                            t0 += 1
                        end
                    end
                end
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_11
                movi @a1, tn_11_e - tn_11
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_11
                movi @a1, tn_11_e - tn_11
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 12: Public Host FFI (kahlua_call_global, zero-alloc kahlua_table_get_cstr, traceback, kahlua_destroy)
align 16
run_test_12:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ok = 1

            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0:32 ~= 0 then
                s_ok = 0
            end

            // Define on_event, boom, and cfg table via kahlua_eval
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_12
                movi @a2, tc_12_e - tc_12
                movi @a3, 100000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Set output buffer & prepare args [21, "ok"]
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, test_out
                movi @a2, OUT_CAP
                invoke kahlua.kahlua_set_output

                addr @a0, t12_args
                a1 = 21
                invoke kahlua.kahlua_val_set_int

                addr @a0, test_vm
                addr @a1, t12_args
                a1 += kahlua.KAHLUA_VAL_SIZE
                addr @a2, t12_arg_ok
                a3 = 2
                invoke kahlua.kahlua_val_set_str
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end

            // Call on_event(21, "ok") -> 42, "ok!"
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_fn_on_event
                a2 = 8
                addr @a3, t12_args
                a4 = 2
                movi @a5, 100000
                invoke kahlua.kahlua_call_global
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Verify kahlua_get_last_nret == 2
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_get_last_nret
                if r0:32 ~= 2 then
                    s_ok = 0
                end
            end

            // Verify result 0 == 42 (KAHLUA_TAG_INT)
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_tag
                if r0:32 ~= kahlua.KAHLUA_TAG_INT then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 42 then
                    s_ok = 0
                end
            end

            // Verify result 1 == "ok!" (KAHLUA_TAG_STR)
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 1
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_tag
                if r0:32 ~= kahlua.KAHLUA_TAG_STR then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_str
                if r1 ~= 3 then
                    s_ok = 0
                else
                    t0 = mem8[r0 + 0]
                    if t0 ~= 'o' then
                        s_ok = 0
                    end
                    t0 = mem8[r0 + 1]
                    if t0 ~= 'k' then
                        s_ok = 0
                    end
                    t0 = mem8[r0 + 2]
                    if t0 ~= '!' then
                        s_ok = 0
                    end
                end
            end

            // Verify out-of-range result 2 returns false and sets nil
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 2
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                r0 &= 0xff
                if r0 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_tag
                if r0:32 ~= kahlua.KAHLUA_TAG_NIL then
                    s_ok = 0
                end
            end

            // Verify kahlua_get_global("cfg") -> table
            s_tbl = 0
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_k_cfg
                a2 = 3
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_table
                if r0 == 0 then
                    s_ok = 0
                else
                    s_tbl := r0
                end
            end

            // kahlua_table_get_cstr(tbl, "count", 5, &v) -> 7
            if s_ok ~= 0 then
                a0 := s_tbl
                addr @a1, t12_k_count
                a2 = 5
                addr @a3, t12_val1
                invoke kahlua.kahlua_table_get_cstr
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val1
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 7 then
                    s_ok = 0
                end
            end

            // kahlua_table_get_cstr(tbl, "title", 5, &v) -> "hi"
            if s_ok ~= 0 then
                a0 := s_tbl
                addr @a1, t12_k_title
                a2 = 5
                addr @a3, t12_val1
                invoke kahlua.kahlua_table_get_cstr
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val1
                invoke kahlua.kahlua_val_as_str
                if r1 ~= 2 then
                    s_ok = 0
                else
                    t0 = mem8[r0 + 0]
                    if t0 ~= 'h' then
                        s_ok = 0
                    end
                    t0 = mem8[r0 + 1]
                    if t0 ~= 'i' then
                        s_ok = 0
                    end
                end
            end

            // kahlua_table_get_cstr(tbl, "missing", 7, &v) -> false
            if s_ok ~= 0 then
                a0 := s_tbl
                addr @a1, t12_k_missing
                a2 = 7
                addr @a3, t12_val1
                invoke kahlua.kahlua_table_get_cstr
                r0 &= 0xff
                if r0 ~= 0 then
                    s_ok = 0
                end
            end

            // Call throwing Lua function boom() -> KAHLUA_ERR_RT & traceback in test_out
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_fn_boom
                a2 = 4
                a3 = 0
                a4 = 0
                movi @a5, 100000
                invoke kahlua.kahlua_call_global
                if r0:32 ~= kahlua.KAHLUA_ERR_RT then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_get_out_len
                if r0 <u 16 then
                    s_ok = 0
                end
            end

            // Verify kahlua_destroy is clean and idempotent
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_destroy
                addr @a0, test_vm
                invoke kahlua.kahlua_destroy
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_12
                movi @a1, tn_12_e - tn_12
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_12
                movi @a1, tn_12_e - tn_12
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 13: Issue #13 — host_ctx, kahlua_ref/unref/get_ref/call_ref/call_val, KVAL_HANDLE + mt, kahlua_load_buffer
align 16
run_test_13:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_ref @ abi.s1, s_mt @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ok = 1
            s_ref = 0
            s_mt = 0

            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0:32 ~= 0 then
                s_ok = 0
            end

            // Register host dispatch, host_ctx, and natives (105=get_ctx, 106=reg_cb, 107=handle_get_id)
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, host_fn_dispatch
                invoke kahlua.kahlua_set_host_dispatch

                addr @t0, t13_ctx_val
                movi @t1, 7777
                mem64[t0] = t1
                addr @a0, test_vm
                addr @a1, t13_ctx_val
                invoke kahlua.kahlua_set_host_ctx

                addr @a0, test_vm
                addr @a1, t13_fn_get_ctx
                a2 = 7
                a3 = 105
                invoke kahlua.kahlua_register_native

                addr @a0, test_vm
                addr @a1, t13_fn_reg_cb
                a2 = 6
                a3 = 106
                invoke kahlua.kahlua_register_native

                addr @a0, test_vm
                addr @a1, t13_fn_h_get_id
                a2 = 13
                a3 = 107
                invoke kahlua.kahlua_register_native
            end

            // Step 1: Lua verifies host_ctx, registers local closure via reg_cb, runs GC churn, builds h_mt
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_13a
                movi @a2, tc_13a_e - tc_13a
                movi @a3, 400000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Read saved_ref_id global -> s_ref
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t13_k_ref_id
                a2 = 12
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_int
                if r0 <=s 0 then
                    s_ok = 0
                else
                    s_ref := r0
                end
            end

            // Step 2a: kahlua_call_ref(vm, s_ref, [23], 1, 100000) -> 123
            if s_ok ~= 0 then
                addr @a0, t12_args
                a1 = 23
                invoke kahlua.kahlua_val_set_int

                addr @a0, test_vm
                a1 := s_ref
                addr @a2, t12_args
                a3 = 1
                movi @a4, 100000
                invoke kahlua.kahlua_call_ref
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 123 then
                    s_ok = 0
                end
            end

            // Step 2b: kahlua_get_ref + kahlua_call_val(vm, &fn_val, [23], 1, 100000) -> 123
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 := s_ref
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_ref
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                addr @a2, t12_args
                a3 = 1
                movi @a4, 100000
                invoke kahlua.kahlua_call_val
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val1
                invoke kahlua.kahlua_get_result
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val1
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 123 then
                    s_ok = 0
                end
            end

            // Step 2b2: invalid ref call resets last_nret to 0 and returns KAHLUA_ERR_RT
            if s_ok ~= 0 then
                addr @a0, test_vm
                movi @a1, 9999
                a2 = 0
                a3 = 0
                movi @a4, 10000
                invoke kahlua.kahlua_call_ref
                if r0:32 ~= kahlua.KAHLUA_ERR_RT then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_get_last_nret
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Step 2c: Double kahlua_unref + verify get_ref==false + reuse s_ref + next ref distinct
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 := s_ref
                invoke kahlua.kahlua_unref
                addr @a0, test_vm
                a1 := s_ref
                invoke kahlua.kahlua_unref

                addr @a0, test_vm
                a1 := s_ref
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_ref
                r0 &= 0xff
                if r0 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_tag
                if r0:32 ~= kahlua.KAHLUA_TAG_NIL then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                movi @a1, 555
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm
                addr @a1, t12_val0
                invoke kahlua.kahlua_ref
                if r0 ~= s_ref then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                movi @a1, 666
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm
                addr @a1, t12_val0
                invoke kahlua.kahlua_ref
                if r0 <=s 0 then
                    s_ok = 0
                end
                if r0 == s_ref then
                    s_ok = 0
                end
            end

            // Step 3: KVAL_HANDLE + per-aux handle metatable
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t13_k_h_mt
                a2 = 4
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_table
                if r0 == 0 then
                    s_ok = 0
                else
                    s_mt := r0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 7
                a2 := s_mt
                invoke kahlua.kahlua_set_handle_mt
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 7
                invoke kahlua.kahlua_get_handle_mt
                if r0 ~= s_mt then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                a1 = 7
                movi @a2, 0x1234
                invoke kahlua.kahlua_val_set_handle

                addr @a0, test_vm
                addr @a1, t13_k_h
                a2 = 1
                addr @a3, t12_val0
                invoke kahlua.kahlua_set_global
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                a1 = 7
                movi @a2, 0x2234
                invoke kahlua.kahlua_val_set_handle

                addr @a0, test_vm
                addr @a1, t13_k_h2
                a2 = 2
                addr @a3, t12_val0
                invoke kahlua.kahlua_set_global
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                a1 = 7
                movi @a2, 0x9999
                invoke kahlua.kahlua_val_set_handle

                addr @a0, test_vm
                addr @a1, t13_k_h3
                a2 = 2
                addr @a3, t12_val0
                invoke kahlua.kahlua_set_global
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            // Issue #17 regression: KVAL_HANDLE with non-zero 24-bit generation bits in v.aux[8..31]
            if s_ok ~= 0 then
                addr @a0, t12_val0
                movi @a1, 0x0003A507
                movi @a2, 0x5678
                invoke kahlua.kahlua_val_set_handle

                addr @a0, test_vm
                addr @a1, t13_k_hgen
                a2 = 5
                addr @a3, t12_val0
                invoke kahlua.kahlua_set_global
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                movi @a1, 0xFF000007
                movi @a2, 0x1234
                invoke kahlua.kahlua_val_set_handle

                addr @a0, test_vm
                addr @a1, t13_k_hgen2
                a2 = 6
                addr @a3, t12_val0
                invoke kahlua.kahlua_set_global
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_13b
                movi @a2, tc_13b_e - tc_13b
                movi @a3, 100000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Step 4: kahlua_load_buffer valid ("return 99") -> call_val -> 99
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t13_buf_ok
                movi @a2, t13_buf_ok_e - t13_buf_ok
                addr @a3, t13_buf_name
                movi @a4, t13_buf_name_e - t13_buf_name
                addr @a5, t12_val0
                invoke kahlua.kahlua_load_buffer
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 = 0
                a3 = 0
                movi @a4, 100000
                invoke kahlua.kahlua_call_val
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val1
                invoke kahlua.kahlua_get_result
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val1
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 99 then
                    s_ok = 0
                end
            end

            // Step 5: kahlua_load_buffer syntax error ("return +") -> KAHLUA_ERR_COMP, err str in out_val, VM unpoisoned
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t13_buf_bad
                movi @a2, t13_buf_bad_e - t13_buf_bad
                addr @a3, t13_buf_bad_name
                movi @a4, t13_buf_bad_name_e - t13_buf_bad_name
                addr @a5, t12_val0
                invoke kahlua.kahlua_load_buffer
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_tag
                if r0:32 ~= kahlua.KAHLUA_TAG_STR then
                    s_ok = 0
                end
            end
            // Confirm VM still runs cleanly after load_buffer compile error
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t13_buf_ok
                movi @a2, t13_buf_ok_e - t13_buf_ok
                addr @a3, t13_buf_name
                movi @a4, t13_buf_name_e - t13_buf_name
                addr @a5, t12_val0
                invoke kahlua.kahlua_load_buffer
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 = 0
                a3 = 0
                movi @a4, 100000
                invoke kahlua.kahlua_call_val
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_13
                movi @a1, tn_13_e - tn_13
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_13
                movi @a1, tn_13_e - tn_13
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 14: Issue #21 — Per-VM seeded SipHash-1-3 vectors, determinism & live re-seeding
align 16
run_test_14:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_h1 @ abi.s1, s_h2 @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ok = 1

            // 1. Default deterministic seed matches canonical SipHash-1-3 vectors
            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0:32 ~= 0 then
                s_ok = 0
            end

            // Empty string -> 0x050fc4dc
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t14_s_hello
                a2 = 0
                invoke kahlua.kahlua_hash_bytes
                movi @t0, 0x050fc4dc
                if r0:32 ~= t0:32 then
                    s_ok = 0
                end
            end

            // "hello" -> 0xd61385b7
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t14_s_hello
                a2 = 5
                invoke kahlua.kahlua_hash_bytes
                s_h1 := r0
                movi @t0, 0xd61385b7
                if r0:32 ~= t0:32 then
                    s_ok = 0
                end
            end

            // 15-byte canonical vector 00..0e -> 0x2a519956
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t14_s_vec15
                a2 = 15
                invoke kahlua.kahlua_hash_bytes
                movi @t0, 0x2a519956
                if r0:32 ~= t0:32 then
                    s_ok = 0
                end
            end

            // 300-byte vector (len >= 256, verifies (orig_len & 0xFF) << 56 & multi-block + tail) -> 0x7b99e255
            if s_ok ~= 0 then
                addr @a1, test_out
                a2 = 0
                while a2 <u 300 do
                    t0 := a2
                    t1 = 7
                    t0 *= t1
                    t0 += 3
                    mem8[a1 + a2] = t0
                    a2 += 1
                end
                addr @a0, test_vm
                addr @a1, test_out
                movi @a2, 300
                invoke kahlua.kahlua_hash_bytes
                movi @t0, 0x7b99e255
                if r0:32 ~= t0:32 then
                    s_ok = 0
                end
            end

            // NULL ptr with len == 0 -> exact empty vector 0x050fc4dc (must not dereference NULL)
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                a2 = 0
                invoke kahlua.kahlua_hash_bytes
                movi @t0, 0x050fc4dc
                if r0:32 ~= t0:32 then
                    s_ok = 0
                end
            end

            // 2. Populate Lua tables & strings, then re-seed live via kahlua_set_hash_seed
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_14a
                movi @a2, tc_14a_e - tc_14a
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            if s_ok ~= 0 then
                addr @a0, test_vm
                movi @a1, 0xDEADBEEFCAFEBABE
                movi @a2, 0x0123456789ABCDEF
                invoke kahlua.kahlua_set_hash_seed
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Hash under new seed must differ from default seed
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t14_s_hello
                a2 = 5
                invoke kahlua.kahlua_hash_bytes
                s_h2 := r0
                if s_h2:32 == s_h1:32 then
                    s_ok = 0
                end
            end

            // Verify all populated Lua keys + host kahlua_table_get_cstr survive re-seeding
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_14b
                movi @a2, tc_14b_e - tc_14b
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t14_k_tbl
                a2 = 3
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_table
                if r0 == 0 then
                    s_ok = 0
                else
                    a0 := r0
                    addr @a1, t14_k_alpha
                    a2 = 5
                    addr @a3, t12_val1
                    invoke kahlua.kahlua_table_get_cstr
                    r0 &= 0xff
                    if r0 == 0 then
                        s_ok = 0
                    end
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val1
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 111 then
                    s_ok = 0
                end
            end

            // 3. Re-init with kahlua_init_seeded using same key -> deterministic identical hash!
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, test_heap
                movi @a2, HEAP_BYTES
                movi @a3, 0xDEADBEEFCAFEBABE
                movi @a4, 0x0123456789ABCDEF
                invoke kahlua.kahlua_init_seeded
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t14_s_hello
                a2 = 5
                invoke kahlua.kahlua_hash_bytes
                if r0:32 ~= s_h2:32 then
                    s_ok = 0
                end
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_14
                movi @a1, tn_14_e - tn_14
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_14
                movi @a1, tn_14_e - tn_14
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 15: Issue #22 — Budget-paced tri-color incremental GC (kahlua_gc_step) in tight 128 KiB heap
align 16
run_test_15:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_tick @ abi.s1, s_cycles @ abi.s2, s_steps @ abi.s3, s_maxw @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ok = 1
            s_cycles = 0
            s_steps = 0
            s_maxw = 0

            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0:32 ~= 0 then
                s_ok = 0
            end

            // Setup live graph + suspended coroutine
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_15_setup
                movi @a2, tc_15_setup_e - tc_15_setup
                movi @a3, 400000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // First verify explicit multi-step incremental cycle with small budget = 12
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_gc_collect
                s_steps = 0
                while s_steps <u 2000 do
                    addr @a0, test_vm
                    a1 = 12
                    invoke kahlua.kahlua_gc_step
                    s_steps += 1
                    if r0:32 ~= 0 then
                        break
                    end
                end
                if s_steps <u 3 then
                    s_ok = 0
                end
                if s_steps >=u 2000 then
                    s_ok = 0
                end
            end

            // Interleave 80 real-time ticks (table mutation + coro yield/resume + churn) with kahlua_gc_step(24)
            s_tick = 1
            while s_tick <=u 80 do
                if s_ok == 0 then
                    break
                end
                addr @a0, t12_args
                a1 := s_tick
                invoke kahlua.kahlua_val_set_int

                addr @a0, test_vm
                addr @a1, t15_fn_tick
                a2 = 4
                addr @a3, t12_args
                a4 = 1
                movi @a5, 200000
                invoke kahlua.kahlua_call_global
                if r0:32 ~= 0 then
                    s_ok = 0
                    break
                end

                addr @a0, test_vm
                a1 = 24
                invoke kahlua.kahlua_gc_step
                if r0:32 ~= 0 then
                    s_cycles += 1
                end
                addr @a0, test_vm
                invoke kahlua.kahlua_gc_last_work
                if r0 >u s_maxw then
                    s_maxw := r0
                end
                // Pause bound: every step must do bounded work (never unbounded)
                if r0 == 0 then
                    s_ok = 0
                    break
                end
                if r0 >u 1024 then
                    s_ok = 0
                    break
                end
                s_tick += 1
            end

            // Confirm at least 1 incremental cycle completed across the 80 ticks
            if s_ok ~= 0 then
                if s_cycles == 0 then
                    // Drive remaining steps to complete cycle
                    s_steps = 0
                    while s_steps <u 2000 do
                        addr @a0, test_vm
                        a1 = 24
                        invoke kahlua.kahlua_gc_step
                        s_steps += 1
                        if r0:32 ~= 0 then
                            s_cycles += 1
                            break
                        end
                    end
                    if s_cycles == 0 then
                        s_ok = 0
                    end
                end
            end

            // Verify zero dangling references across all surviving objects
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_15_verify
                movi @a2, tc_15_verify_e - tc_15_verify
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_15
                movi @a1, tn_15_e - tn_15
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_15
                movi @a1, tn_15_e - tn_15
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 16: Issue #19 — Host-driven async coroutine yield (KAHLUA_ERR_YIELD=5 & VM_EXT_YIELD_QUEUE)
align 16
run_test_16:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_yid1 @ abi.s1, s_yid2 @ abi.s2, s_fuel @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_ok = 1
            s_yid1 = 0
            s_yid2 = 0
            s_fuel = 0

            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0:32 ~= 0 then
                s_ok = 0
            end

            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, host_fn_dispatch
                invoke kahlua.kahlua_set_host_dispatch

                addr @a0, test_vm
                addr @a1, t16_fn_wait
                a2 = 10
                a3 = 108
                invoke kahlua.kahlua_register_native
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_16_setup
                movi @a2, tc_16_setup_e - tc_16_setup
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // 1. Call quest(4): expects suspend #1 with KAHLUA_ERR_YIELD (5), payload 40, fuel < 50000
            if s_ok ~= 0 then
                addr @a0, t12_args
                a1 = 4
                invoke kahlua.kahlua_val_set_int

                addr @a0, test_vm
                addr @a1, t16_fn_quest
                a2 = 5
                addr @a3, t12_args
                a4 = 1
                movi @a5, 50000
                invoke kahlua.kahlua_call_global
                if r0:32 ~= kahlua.KAHLUA_ERR_YIELD then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_last_yield_id
                s_yid1 := r0
                if s_yid1 <=s 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 40 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_get_fuel
                s_fuel := r0
                if s_fuel == 0 then
                    s_ok = 0
                end
                movi @t0, 50000
                if s_fuel >=u t0 then
                    s_ok = 0
                end
            end

            // Run full GC while main coroutine is suspended (proves VM_EXT_YIELD_QUEUE roots stack/upvals)
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_gc_collect
            end

            // Resume #1 with (100, 23) and remaining fuel -> expects suspend #2 with payload 20
            if s_ok ~= 0 then
                addr @a0, t12_args
                a1 = 100
                invoke kahlua.kahlua_val_set_int
                addr @a0, t12_args + 16
                a1 = 23
                invoke kahlua.kahlua_val_set_int

                addr @a0, test_vm
                a1 := s_yid1
                addr @a2, t12_args
                a3 = 2
                a4 := s_fuel
                invoke kahlua.kahlua_resume
                if r0:32 ~= kahlua.KAHLUA_ERR_YIELD then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_last_yield_id
                s_yid2 := r0
                if s_yid2 <=s s_yid1 then
                    s_ok = 0
                end
            end
            // Double-resume of consumed s_yid1 must fail cleanly with ERR_RT
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 := s_yid1
                a2 = 0
                a3 = 0
                movi @a4, 10000
                invoke kahlua.kahlua_resume
                if r0:32 ~= kahlua.KAHLUA_ERR_RT then
                    s_ok = 0
                end
            end
            // Resume #2 with (7) -> quest(4) returns (4+5) + 100 + 23 + 7 = 139!
            if s_ok ~= 0 then
                addr @a0, t12_args
                a1 = 7
                invoke kahlua.kahlua_val_set_int

                addr @a0, test_vm
                a1 := s_yid2
                addr @a2, t12_args
                a3 = 1
                a4 := s_fuel
                invoke kahlua.kahlua_resume
                if r0:32 ~= kahlua.KAHLUA_ERR_OK then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 139 then
                    s_ok = 0
                end
            end

            // 2. Error propagation caught by pcall: quest_pcall() -> kahlua_resume_err("rpc_timeout") -> (false, "rpc_timeout")
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t16_fn_qpcall
                a2 = 11
                a3 = 0
                a4 = 0
                movi @a5, 50000
                invoke kahlua.kahlua_call_global
                if r0:32 ~= kahlua.KAHLUA_ERR_YIELD then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_last_yield_id
                s_yid1 := r0

                addr @a0, test_vm
                addr @a1, t12_val0
                addr @a2, t16_err_msg
                a3 = 11
                invoke kahlua.kahlua_val_set_str
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 := s_yid1
                addr @a2, t12_val0
                movi @a3, 50000
                invoke kahlua.kahlua_resume_err
                if r0:32 ~= kahlua.KAHLUA_ERR_OK then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                // Result 0 == false
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_bool
                r0 &= 0xff
                if r0 ~= 0 then
                    s_ok = 0
                end
                // Result 1 == "rpc_timeout" (len 11)
                addr @a0, test_vm
                a1 = 1
                addr @a2, t12_val1
                invoke kahlua.kahlua_get_result
                addr @a0, t12_val1
                invoke kahlua.kahlua_val_as_str
                if r1 ~= 11 then
                    s_ok = 0
                end
            end

            // 3. Uncaught error propagation: quest_uncaught() -> kahlua_resume_err -> KAHLUA_ERR_RT
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t16_fn_quncaught
                a2 = 14
                a3 = 0
                a4 = 0
                movi @a5, 50000
                invoke kahlua.kahlua_call_global
                if r0:32 ~= kahlua.KAHLUA_ERR_YIELD then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_last_yield_id
                s_yid1 := r0

                addr @a0, test_vm
                addr @a1, t12_val0
                addr @a2, t16_err_msg
                a3 = 11
                invoke kahlua.kahlua_val_set_str

                addr @a0, test_vm
                a1 := s_yid1
                addr @a2, t12_val0
                movi @a3, 50000
                invoke kahlua.kahlua_resume_err
                if r0:32 ~= kahlua.KAHLUA_ERR_RT then
                    s_ok = 0
                end
            end

            // 4. Out-of-order concurrent multi-coroutine scheduling via kahlua_coro_resume + kahlua_resume
            if s_ok ~= 0 then
                // Start coA(3) -> yields 30 (yid1)
                addr @a0, test_vm
                addr @a1, t16_k_coA
                a2 = 3
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                addr @a0, t12_args
                a1 = 3
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm
                addr @a1, t12_val0
                addr @a2, t12_args
                a3 = 1
                movi @a4, 50000
                invoke kahlua.kahlua_coro_resume
                if r0:32 ~= kahlua.KAHLUA_ERR_YIELD then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_last_yield_id
                s_yid1 := r0
                // Start coB(5) -> yields 50 (yid2)
                addr @a0, test_vm
                addr @a1, t16_k_coB
                a2 = 3
                addr @a3, t12_val1
                invoke kahlua.kahlua_get_global
                addr @a0, t12_args
                a1 = 5
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm
                addr @a1, t12_val1
                addr @a2, t12_args
                a3 = 1
                movi @a4, 50000
                invoke kahlua.kahlua_coro_resume
                if r0:32 ~= kahlua.KAHLUA_ERR_YIELD then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_last_yield_id
                s_yid2 := r0
                // Resume coB FIRST with 17 -> 5*100 + 17 = 517
                addr @a0, t12_args
                a1 = 17
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm
                a1 := s_yid2
                addr @a2, t12_args
                a3 = 1
                movi @a4, 50000
                invoke kahlua.kahlua_resume
                if r0:32 ~= kahlua.KAHLUA_ERR_OK then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 517 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                // Resume coA SECOND with 42 -> 3*100 + 42 = 342
                addr @a0, t12_args
                a1 = 42
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm
                a1 := s_yid1
                addr @a2, t12_args
                a3 = 1
                movi @a4, 50000
                invoke kahlua.kahlua_resume
                if r0:32 ~= kahlua.KAHLUA_ERR_OK then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 342 then
                    s_ok = 0
                end
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_16
                movi @a1, tn_16_e - tn_16
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_16
                movi @a1, tn_16_e - tn_16
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 17: Issue #20 — Shared PROT_READ KBC1 zero-copy across 2 VMs (different SipHash keys) + strict verifier
align 16
run_test_17:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_page @ abi.s1, s_len @ abi.s2, s_i @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_ok = 1
            s_page = 0
            s_len = 0

            // 1. Compile source in VM1 (Seed A) & serialize to OS page-aligned KBC1 buffer
            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            movi @a3, 0x1111222233334444
            movi @a4, 0x5555666677778888
            invoke kahlua.kahlua_init_seeded
            if r0:32 ~= 0 then
                s_ok = 0
            end

            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_17_src
                movi @a2, tc_17_src_e - tc_17_src
                addr @a3, t17_name
                movi @a4, t17_name_e - t17_name
                addr @a5, t12_val0
                invoke kahlua.kahlua_load_buffer
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Query exact KBC1 serialized size
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 = 0
                a3 = 0
                invoke kahlua.kahlua_dump_kbc1
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                s_len := r0
                if s_len <u 64 then
                    s_ok = 0
                end
                movi @t0, 4096
                if s_len >u t0 then
                    s_ok = 0
                end
            end

            // Allocate OS page (16 KiB — page-aligned on both 4 KiB x64/arm64 and 16 KiB Apple Silicon)
            if s_ok ~= 0 then
                movi @a0, 16384
                invoke osvm.alloc_rw
                s_page := r0
                if s_page == 0 then
                    s_ok = 0
                end
            end

            // Serialize KBC1 into s_page
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 := s_page
                movi @a3, 16384
                invoke kahlua.kahlua_dump_kbc1
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                if r0 ~= s_len then
                    s_ok = 0
                end
            end

            // Copy KBC1 into mutable t17_bad_buf for adversarial corruption tests later
            if s_ok ~= 0 then
                s_i = 0
                addr @a0, t17_bad_buf
                while s_i <u s_len do
                    t0 = mem8[s_page + s_i]
                    mem8[a0 + s_i] = t0
                    s_i += 1
                end
            end

            // Hardware-protect s_page as strictly READ-ONLY (PROT_READ)! Any write -> SIGSEGV!
            if s_ok ~= 0 then
                a0 := s_page
                movi @a1, 16384
                a2 = osvm.PROT_READ
                invoke osvm.protect
                if r0 <s 0 then
                    s_ok = 0
                end
            end

            // 2. Re-init VM1 (Seed A) and VM2 (Seed B — completely different 128-bit SipHash key!)
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, test_heap
                movi @a2, HEAP_BYTES
                movi @a3, 0xAAAA1111BBBB2222
                movi @a4, 0xCCCC3333DDDD4444
                invoke kahlua.kahlua_init_seeded
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm2
                addr @a1, test_heap2
                movi @a2, HEAP_BYTES
                movi @a3, 0x9999888877776666
                movi @a4, 0x5555444433332222
                invoke kahlua.kahlua_init_seeded
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Both VMs zero-copy load the EXACT SAME PROT_READ KBC1 buffer!
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 := s_page
                a2 := s_len
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm2
                a1 := s_page
                a2 := s_len
                addr @a3, t12_val1
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Interleave execution on VM1 (base=10 -> 85) and VM2 (base=20 -> 240) + GC!
            if s_ok ~= 0 then
                addr @a0, t12_args
                a1 = 10
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm
                addr @a1, t12_val0
                addr @a2, t12_args
                a3 = 1
                movi @a4, 100000
                invoke kahlua.kahlua_call_val
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_args + 16
                invoke kahlua.kahlua_get_result
                addr @a0, t12_args + 16
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 85 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, t12_args
                a1 = 20
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm2
                addr @a1, t12_val1
                addr @a2, t12_args
                a3 = 1
                movi @a4, 100000
                invoke kahlua.kahlua_call_val
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm2
                a1 = 0
                addr @a2, t12_args + 16
                invoke kahlua.kahlua_get_result
                addr @a0, t12_args + 16
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 240 then
                    s_ok = 0
                end
            end

            // Run GC on VM1 (sweeping VM1's proto MUST NOT free s_page!) then re-run VM2 from s_page!
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_gc_collect

                addr @a0, t12_args
                a1 = 5
                invoke kahlua.kahlua_val_set_int
                addr @a0, test_vm2
                addr @a1, t12_val1
                addr @a2, t12_args
                a3 = 1
                movi @a4, 100000
                invoke kahlua.kahlua_call_val
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm2
                a1 = 0
                addr @a2, t12_args + 16
                invoke kahlua.kahlua_get_result
                addr @a0, t12_args + 16
                invoke kahlua.kahlua_val_as_int
                if r0 ~= 45 then
                    s_ok = 0
                end
            end

            // 3. Test Lua load(KBC_BIN, ..., "b") succeeds and mode "t" rejects cleanly
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 := s_page
                a2 := s_len
                invoke kahlua.kahlua_new_ext_str
                if r0 == 0 then
                    s_ok = 0
                else
                    a3 := r0
                    addr @a0, test_vm
                    addr @a1, t17_k_bin
                    a2 = 7
                    invoke kahlua.kahlua_set_global_str
                    if r0:32 ~= 0 then
                        s_ok = 0
                    end
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_17_load_ok
                movi @a2, tc_17_load_ok_e - tc_17_load_ok
                movi @a3, 100000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // 4. Adversarial malformed KBC1 verification tests (must reject cleanly with ERR_COMP)
            // 4a. Truncated buffer
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t17_bad_buf
                a2 := s_len
                a2 -= 4
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end
            // 4b. Invalid opcode (0xFF) in first instruction (offset 16 + 36 = 52)
            if s_ok ~= 0 then
                addr @t0, t17_bad_buf
                t1 = mem8[t0 + 52]
                s_i := t1
                t1 = 0xFF
                mem8[t0 + 52] = t1
                addr @a0, test_vm
                addr @a1, t17_bad_buf
                a2 := s_len
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
                addr @t0, t17_bad_buf
                mem8[t0 + 52] = s_i
            end
            // 4c. Bad magic byte
            if s_ok ~= 0 then
                addr @t0, t17_bad_buf
                t1 = 0x58
                mem8[t0 + 0] = t1
                addr @a0, test_vm
                addr @a1, t17_bad_buf
                a2 := s_len
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end

            // Cleanup OS page
            if s_page ~= 0 then
                a0 := s_page
                movi @a1, 16384
                invoke osvm.free
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_17
                movi @a1, tn_17_e - tn_17
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_17
                movi @a1, tn_17_e - tn_17
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 18: Issue #18 — Bounded LRU W^X Code-Cache Slab (4 KiB), True LRU vs FIFO,
// GC Sweep Unlink, W^X Co-Tenancy Seal-Failure Flush & Live Win64 x64 JIT Execution!
align 16
t18_jit_write_begin:
    do
        let a2 @ abi.arg2
        frame save abi.lr, align 16
            a2 = 0
            invoke osvm.jit_write_begin
        end
        ret
    end

align 16
t18_jit_seal:
    do
        let a0 @ abi.arg0, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, s_ptr @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_ptr := a0
            addr @t0, t18_fail_seal
            t0 = mem64[t0]
            if t0 ~= 0 then
                r0 = 0
            else
                a2 = 0
                invoke osvm.jit_seal
                if r0 == 0 then
                    r0 := s_ptr
                else
                    r0 = 0
                end
            end
        end
        ret
    end

if_abi sysv_x64
    align 16
    t18_win64_trampoline:
        // Incoming SysV: rdi=fn_ptr, rsi=vm, rdx=base_ptr, rcx=fuel, r8=fr, r9d=entry_pc
        // Calls Win64 x64 JIT with (rcx=vm, rdx=base_ptr, r8=fuel, r9=fr, [rsp+32]=entry_pc)
        // and verifies Win64 callee-saved rdi & rsi sentinels survive bit-for-bit!
        sub rsp, 40
        mov r10, rdi
        mov eax, r9d
        mov [rsp + 32], rax
        mov r9, r8
        mov r8, rcx
        mov rcx, rsi
        mov rdi, 0xCAFEBABE11223344
        mov rsi, 0xDEADBEEF55667788
        call r10 // advise:contract t18_win64_jit_cb
        mov r10, 0xCAFEBABE11223344
        cmp rdi, r10
        jne .t18_w64_bad
        mov r10, 0xDEADBEEF55667788
        cmp rsi, r10
        jne .t18_w64_bad
        mov edx, 1
        add rsp, 40
        ret
    .t18_w64_bad:
        xor edx, edx
        add rsp, 40
        ret

    align 16
    run_test_18_win64:
        do
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
            let r0 @ abi.ret0, r1 @ abi.ret1
            let t0 @ abi.t0, t1 @ abi.t1
            let s_ok @ abi.s0, s_p1 @ abi.s1, s_p2 @ abi.s2, s_tmp @ abi.s3
            frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
                s_ok = 1
                addr @a0, test_vm
                addr @a1, tc_18_win64_setup
                movi @a2, tc_18_win64_setup_e - tc_18_win64_setup
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                // Compile wh and wm with is_win64 = 1
                if s_ok ~= 0 then
                    addr @a0, test_vm
                    addr @a1, t18_k_wh
                    a2 = 2
                    addr @a3, t12_val0
                    invoke kahlua.kahlua_get_global
                    addr @t0, t12_val0
                    t0 = mem64[t0 + 8]
                    s_p1 = mem64[t0 + 16]
                    addr @a0, test_vm
                    a1 := s_p1
                    a2 = 1
                    invoke jit_x64_mod.jit_compile_proto_abi
                    if r0 == 0 then
                        s_ok = 0
                    end
                end
                if s_ok ~= 0 then
                    addr @a0, test_vm
                    addr @a1, t18_k_wm
                    a2 = 2
                    addr @a3, t12_val1
                    invoke kahlua.kahlua_get_global
                    addr @t0, t12_val1
                    s_tmp = mem64[t0 + 8]
                    s_p2 = mem64[s_tmp + 16]
                    addr @a0, test_vm
                    a1 := s_p2
                    a2 = 1
                    invoke jit_x64_mod.jit_compile_proto_abi
                    if r0 == 0 then
                        s_ok = 0
                    end
                end
                // Invoke wm(5) via Win64 x64 trampoline (cross-proto Win64 JIT call -> 50, rdi/rsi preserved!)
                if s_ok ~= 0 then
                    addr @t0, test_vm
                    t1 = mem64[t0 + 56]
                    a0 = 6
                    mem32[t1 + 0] = a0:32
                    mem64[t1 + 8] = s_tmp
                    a0 = 2
                    mem32[t1 + 16] = a0:32
                    a0 = 5
                    mem64[t1 + 24] = a0
                    a0 = 0
                    mem64[t1 + 32] = a0
                    mem64[t1 + 48] = a0
                    mem64[t1 + 64] = a0
                    mem64[t1 + 80] = a0
                    mem64[t1 + 96] = a0
                    mem64[t1 + 112] = a0
                    a4 = mem64[t0 + 64]
                    mem64[a4 + 0] = s_tmp
                    mem64[a4 + 8] = a0
                    mem32[a4 + 16] = a0:32
                    a1 = 1
                    mem32[a4 + 20] = a1:32
                    mem32[a4 + 24] = a0:32
                    mem32[a4 + 28] = a1:32
                    mem32[a4 + 32] = a0:32
                    a2 = 12
                    mem32[a4 + 36] = a2:32
                    mem32[t0 + 140] = a1:32
                    a2 = 13
                    mem32[t0 + 136] = a2:32

                    a0 = mem64[s_p2 + 64]
                    a1 := t0
                    a2 := t1
                    a2 += 16
                    movi @a3, 100000
                    a5 = 0
                    invoke t18_win64_trampoline
                    if r0 ~= 0 then
                        s_ok = 0
                    end
                    if r1 ~= 1 then
                        s_ok = 0
                    end
                    addr @t0, test_vm
                    t1 = mem64[t0 + 56]
                    a0 = mem32[t1 + 0]
                    if a0 ~= 2 then
                        s_ok = 0
                    end
                    a0 = mem64[t1 + 8]
                    if a0 ~= 50 then
                        s_ok = 0
                    end
                end
                // Compile wr with is_win64 = 1
                if s_ok ~= 0 then
                    addr @a0, test_vm
                    addr @a1, t18_k_wr
                    a2 = 2
                    addr @a3, t12_val1
                    invoke kahlua.kahlua_get_global
                    addr @t0, t12_val1
                    s_tmp = mem64[t0 + 8]
                    s_p2 = mem64[s_tmp + 16]
                    addr @a0, test_vm
                    a1 := s_p2
                    a2 = 1
                    invoke jit_x64_mod.jit_compile_proto_abi
                    if r0 == 0 then
                        s_ok = 0
                    end
                end
                // Invoke wr(4) cleanly (self-recursion depth 4 -> 10, rdi/rsi preserved!)
                if s_ok ~= 0 then
                    addr @t0, test_vm
                    t1 = mem64[t0 + 56]
                    a0 = 6
                    mem32[t1 + 0] = a0:32
                    mem64[t1 + 8] = s_tmp
                    a0 = 2
                    mem32[t1 + 16] = a0:32
                    a0 = 4
                    mem64[t1 + 24] = a0
                    a0 = 0
                    mem64[t1 + 32] = a0
                    mem64[t1 + 48] = a0
                    mem64[t1 + 64] = a0
                    a4 = mem64[t0 + 64]
                    mem64[a4 + 0] = s_tmp
                    mem64[a4 + 8] = a0
                    mem32[a4 + 16] = a0:32
                    a1 = 1
                    mem32[a4 + 20] = a1:32
                    mem32[a4 + 24] = a0:32
                    mem32[a4 + 28] = a1:32
                    mem32[a4 + 32] = a0:32
                    a2 = 8
                    mem32[a4 + 36] = a2:32
                    mem32[t0 + 140] = a1:32
                    a2 = 9
                    mem32[t0 + 136] = a2:32

                    a0 = mem64[s_p2 + 64]
                    a1 := t0
                    a2 := t1
                    a2 += 16
                    movi @a3, 100000
                    a5 = 0
                    invoke t18_win64_trampoline
                    if r0 ~= 0 then
                        s_ok = 0
                    end
                    if r1 ~= 1 then
                        s_ok = 0
                    end
                    addr @t0, test_vm
                    t1 = mem64[t0 + 56]
                    a0 = mem64[t1 + 8]
                    if a0 ~= 10 then
                        s_ok = 0
                    end
                end
                // Invoke wr(-3) -> 3 non-tail recursive calls + tostring() -> nested mat_loop deopt!
                // Must return status == -2, rdx == 1 (rdi/rsi preserved AFTER mat_loop!), vm.frame_count == 4!
                if s_ok ~= 0 then
                    addr @t0, test_vm
                    t1 = mem64[t0 + 56]
                    a0 = 6
                    mem32[t1 + 0] = a0:32
                    mem64[t1 + 8] = s_tmp
                    a0 = 2
                    mem32[t1 + 16] = a0:32
                    a0 = 100
                    mem64[t1 + 24] = a0
                    a0 = 0
                    mem64[t1 + 32] = a0
                    mem64[t1 + 48] = a0
                    mem64[t1 + 64] = a0
                    a4 = mem64[t0 + 64]
                    mem64[a4 + 0] = s_tmp
                    mem64[a4 + 8] = a0
                    mem32[a4 + 16] = a0:32
                    a1 = 1
                    mem32[a4 + 20] = a1:32
                    mem32[a4 + 24] = a0:32
                    mem32[a4 + 28] = a1:32
                    mem32[a4 + 32] = a0:32
                    a2 = 8
                    mem32[a4 + 36] = a2:32
                    mem32[t0 + 140] = a1:32
                    a2 = 9
                    mem32[t0 + 136] = a2:32

                    a0 = mem64[s_p2 + 64]
                    a1 := t0
                    a2 := t1
                    a2 += 16
                    movi @a3, 100000
                    a5 = 0
                    invoke t18_win64_trampoline
                    t0 = -2
                    if r0 ~= t0 then
                        s_ok = 0
                    end
                    if r1 ~= 1 then
                        s_ok = 0
                    end
                    addr @t0, test_vm
                    a0 = mem32[t0 + 140]
                    if a0 ~= 4 then
                        s_ok = 0
                    end
                end
                r0 := s_ok
            end
            ret
        end
else
    align 16
    run_test_18_win64:
        do
            let r0 @ abi.ret0
            r0 = 1
            ret
        end
end

align 16
run_test_18:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_slab @ abi.s1, s_p1 @ abi.s2, s_p2 @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st_used: u64, st_cap: u64, st_ev: u64), align 16
            s_ok = 1
            s_slab = 0
            addr @t0, t18_fail_seal
            t1 = 0
            mem64[t0] = t1

            // 1. Allocate tiny 4 KiB W^X code-cache slab (forces deterministic LRU evictions!)
            movi @a0, 4096
            invoke osvm.jit_alloc
            s_slab := r0
            if s_slab == 0 then
                s_ok = 0
            end

            // Initialize VM and configure caller-owned 4 KiB bounded LRU slab
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, test_heap
                movi @a2, HEAP_BYTES
                invoke kahlua.kahlua_init
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 := s_slab
                movi @a2, 4096
                addr @a3, t18_jit_write_begin
                addr @a4, t18_jit_seal
                invoke kahlua.kahlua_set_jit_slab
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end

            // 2. Define 6 hot functions (each ~600-900B native code > 4096B total!),
            //    keep touching f1 while f2..f6 compile -> f1 MUST stay resident (true LRU, NOT FIFO!)
            //    and cold f2 MUST be evicted!
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_18_lru
                movi @a2, tc_18_lru_e - tc_18_lru
                movi @a3, 500000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Check stats: cap == 4096, 0 < used <= 4096, evictions > 0
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr_stack @a1, frame.st_used
                addr_stack @a2, frame.st_cap
                addr_stack @a3, frame.st_ev
                invoke kahlua.kahlua_jit_cache_stats
                t0 = mem64[stack + frame.st_cap]
                movi @t1, 4096
                if t0 ~= t1 then
                    s_ok = 0
                end
                t0 = mem64[stack + frame.st_used]
                if t0 == 0 then
                    s_ok = 0
                end
                if t0 >u t1 then
                    s_ok = 0
                end
                t0 = mem64[stack + frame.st_ev]
                if t0 == 0 then
                    s_ok = 0
                end
            end

            // Verify TRUE LRU: f1.proto.jit_code != 0 (touched!) AND f2.proto.jit_code == 0 (evicted!)
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t18_k_f1
                a2 = 2
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                else
                    addr @t0, t12_val0
                    t0 = mem64[t0 + 8]     // KClosure*
                    t0 = mem64[t0 + 16]    // KProto*
                    t1 = mem64[t0 + 64]    // jit_code
                    if t1 == 0 then
                        s_ok = 0
                    end
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t18_k_f2
                a2 = 2
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                else
                    addr @t0, t12_val0
                    t0 = mem64[t0 + 8]     // KClosure*
                    t0 = mem64[t0 + 16]    // KProto*
                    t1 = mem64[t0 + 64]    // jit_code (must be 0 = evicted!)
                    if t1 ~= 0 then
                        s_ok = 0
                    end
                end
            end

            // 3. Re-heat & re-execute evicted f2 (proves recompile + icache invalidation on reused bytes!)
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_18_reheat
                movi @a2, tc_18_reheat_e - tc_18_reheat
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // 4. W^X Co-Tenancy Safety: simulate seal() failure -> ALL live protos flushed (used == 0),
            //    and calling f1(5) afterwards still succeeds safely via interpreter!
            if s_ok ~= 0 then
                addr @t0, t18_fail_seal
                t1 = 1
                mem64[t0] = t1
                addr @a0, test_vm
                addr @a1, tc_18_seal_fail
                movi @a2, tc_18_seal_fail_e - tc_18_seal_fail
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                addr @t0, t18_fail_seal
                t1 = 0
                mem64[t0] = t1
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr_stack @a1, frame.st_used
                addr_stack @a2, frame.st_cap
                addr_stack @a3, frame.st_ev
                invoke kahlua.kahlua_jit_cache_stats
                t0 = mem64[stack + frame.st_used]
                if t0 ~= 0 then
                    s_ok = 0
                end
            end

            // 5. GC Sweep Unlink: compile dynamic load() closure into slab, drop reference, GC -> used == 0!
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_18_gc_unlink
                movi @a2, tc_18_gc_unlink_e - tc_18_gc_unlink
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_gc_collect
                addr @a0, test_vm
                addr_stack @a1, frame.st_used
                addr_stack @a2, frame.st_cap
                addr_stack @a3, frame.st_ev
                invoke kahlua.kahlua_jit_cache_stats
                t0 = mem64[stack + frame.st_used]
                if t0 ~= 0 then
                    s_ok = 0
                end
            end

            // 6. Live Win64 x64 JIT Machine-Code Execution (sysv_x64 host; no-op on ARM64)
            if s_ok ~= 0 then
                invoke run_test_18_win64
                if r0 == 0 then
                    s_ok = 0
                end
            end

            // Destroy VM & free caller-owned slab
            addr @a0, test_vm
            invoke kahlua.kahlua_destroy
            if s_slab ~= 0 then
                a0 := s_slab
                movi @a1, 4096
                invoke osvm.jit_free
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_18
                movi @a1, tn_18_e - tn_18
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_18
                movi @a1, tn_18_e - tn_18
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 19: Uncapped Category 1 limits & kahlua_set_limit / kahlua_get_limit power-user controls
//   - Verifies sensible defaults + UINT64_MAX sentinel on invalid kind
//   - Verifies immediate clamping when lowering LIMIT_FRAMES & LIMIT_STACK (no pre-alloc cap bypass!)
//   - Verifies uncapping (0) allows growable table.unpack (>512) & deep recursion
//   - Verifies KAHLUA_LIMIT_JIT_CODE gating + uncapped >600-instruction JIT compilation
//   - Verifies KBC1 dump/load round-trip with 270 captured upvalues (> old 255 cap!)
align 16
run_test_19:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_slab @ abi.s1, s_len @ abi.s2, s_h256 @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_ok = 1
            s_slab = 0
            s_h256 = 0
            addr @t0, t18_fail_seal
            t1 = 0
            mem64[t0] = t1

            // Initialize VM (128 KiB heap)
            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0:32 ~= 0 then
                s_ok = 0
            end

            // 1. Check defaults & invalid-kind sentinel (UINT64_MAX)
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_STACK
                invoke kahlua.kahlua_get_limit
                movi @t0, 65536
                if r0 ~= t0 then
                    s_ok = 0
                end

                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_FRAMES
                invoke kahlua.kahlua_get_limit
                movi @t0, 4096
                if r0 ~= t0 then
                    s_ok = 0
                end

                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_CORO_DEPTH
                invoke kahlua.kahlua_get_limit
                if r0 ~= 200 then
                    s_ok = 0
                end

                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_MSGH_DEPTH
                invoke kahlua.kahlua_get_limit
                if r0 ~= 64 then
                    s_ok = 0
                end

                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_JIT_CODE
                invoke kahlua.kahlua_get_limit
                if r0 ~= 0 then
                    s_ok = 0
                end

                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_JIT_BYTES
                invoke kahlua.kahlua_get_limit
                if r0 ~= 0 then
                    s_ok = 0
                end

                addr @a0, test_vm
                a1 = 99
                invoke kahlua.kahlua_get_limit
                t0 = -1
                if r0 ~= t0 then
                    s_ok = 0
                end
            end

            // 2. Lower LIMIT_FRAMES = 12 (below initial frame_cap=64!) -> rec(20) MUST fail with stack overflow!
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_FRAMES
                a2 = 12
                invoke kahlua.kahlua_set_limit
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_19_low_frames
                movi @a2, tc_19_low_frames_e - tc_19_low_frames
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Uncap LIMIT_FRAMES = 0 -> rec(80) MUST succeed!
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_FRAMES
                a2 = 0
                invoke kahlua.kahlua_set_limit
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_19_hi_frames
                movi @a2, tc_19_hi_frames_e - tc_19_hi_frames
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // 3. Lower LIMIT_STACK = 48 (below initial stack_cap=512!) -> unpack(100) MUST fail!
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_STACK
                a2 = 48
                invoke kahlua.kahlua_set_limit
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_19_low_stack
                movi @a2, tc_19_low_stack_e - tc_19_low_stack
                movi @a3, 200000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // Uncap LIMIT_STACK = 0 -> unpack(600) MUST grow stack past 512 and succeed!
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_STACK
                a2 = 0
                invoke kahlua.kahlua_set_limit
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_19_hi_stack
                movi @a2, tc_19_hi_stack_e - tc_19_hi_stack
                movi @a3, 300000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end

            // 4. Uncapped JIT (>550 instructions > old 512 cap!) + KAHLUA_LIMIT_JIT_CODE power-user gate!
            if s_ok ~= 0 then
                movi @a0, 262144
                invoke osvm.alloc_rw
                s_h256 := r0
                if s_h256 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_destroy
                addr @a0, test_vm
                a1 := s_h256
                movi @a2, 262144
                invoke kahlua.kahlua_init
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                movi @a0, 65536
                invoke osvm.jit_alloc
                s_slab := r0
                if s_slab == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 := s_slab
                movi @a2, 65536
                addr @a3, t18_jit_write_begin
                addr @a4, t18_jit_seal
                invoke kahlua.kahlua_set_jit_slab
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            // Gate JIT to <= 100 instructions -> big_fn (~650 insns) MUST stay uncompiled (jit_code == 0)!
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_JIT_CODE
                a2 = 100
                invoke kahlua.kahlua_set_limit
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_19_big_jit
                movi @a2, tc_19_big_jit_e - tc_19_big_jit
                movi @a3, 400000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t19_k_big
                a2 = 6
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                else
                    addr @t0, t12_val0
                    t0 = mem64[t0 + 8]     // KClosure*
                    t0 = mem64[t0 + 16]    // KProto*
                    t1 = mem64[t0 + 64]    // jit_code (must be 0!)
                    if t1 ~= 0 then
                        s_ok = 0
                    end
                end
            end
            // Uncap LIMIT_JIT_CODE = 0 -> big_fn (~650 insns > old 512!) MUST now JIT-compile (jit_code != 0)!
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = kahlua.KAHLUA_LIMIT_JIT_CODE
                a2 = 0
                invoke kahlua.kahlua_set_limit
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_19_big_run
                movi @a2, tc_19_big_run_e - tc_19_big_run
                movi @a3, 400000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t19_k_big
                a2 = 6
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                addr @t0, t12_val0
                t0 = mem64[t0 + 8]     // KClosure*
                t0 = mem64[t0 + 16]    // KProto*
                t1 = mem64[t0 + 64]    // jit_code (must be NON-ZERO!)
                if t1 == 0 then
                    s_ok = 0
                end
            end

            // 5. KBC1 round-trip with 270 captured upvalues (> old 255 cap!)
            if s_ok ~= 0 then
                addr @a0, test_vm
                invoke kahlua.kahlua_destroy
                addr @a0, test_vm
                a1 := s_h256
                movi @a2, 262144
                invoke kahlua.kahlua_init
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_19_up270
                movi @a2, tc_19_up270_e - tc_19_up270
                movi @a3, 400000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t19_k_upchunk
                a2 = 7
                addr @a3, t12_val0
                invoke kahlua.kahlua_get_global
                r0 &= 0xff
                if r0 == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                addr @a2, t19_kbc_buf
                movi @a3, 16384
                invoke kahlua.kahlua_dump_kbc1
                s_len := r0
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                if s_len == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t19_kbc_buf
                a2 := s_len
                addr @a3, t12_val1
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val1
                a2 = 0
                a3 = 0
                movi @a4, 200000
                invoke kahlua.kahlua_call_val
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                a1 = 0
                addr @a2, t12_val0
                invoke kahlua.kahlua_get_result
                addr @a0, t12_val0
                invoke kahlua.kahlua_val_as_int
                movi @t0, 36585
                if r0 ~= t0 then
                    s_ok = 0
                end
            end

            // Cleanup
            addr @a0, test_vm
            invoke kahlua.kahlua_destroy
            if s_slab ~= 0 then
                a0 := s_slab
                movi @a1, 65536
                invoke osvm.jit_free
            end
            if s_h256 ~= 0 then
                a0 := s_h256
                movi @a1, 262144
                invoke osvm.free
            end

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_19
                movi @a1, tn_19_e - tn_19
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_19
                movi @a1, tn_19_e - tn_19
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Test 20: Stripped KBC1 dump, direct KBC1 eval, bytecode disassembler & P0 KBC1 verifier hardening
align 16
run_test_20:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ok @ abi.s0, s_full @ abi.s1, s_strip @ abi.s2, s_dlen @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_ok = 1
            s_full = 0
            s_strip = 0
            s_dlen = 0

            // Init fresh VM (128 KiB heap)
            addr @a0, test_vm
            addr @a1, test_heap
            movi @a2, HEAP_BYTES
            invoke kahlua.kahlua_init
            if r0:32 ~= 0 then
                s_ok = 0
            end

            // 1. Stripped vs Unstripped kahlua_dump_kbc1_ex
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, tc_20_src
                movi @a2, tc_20_src_e - tc_20_src
                addr @a3, t20_name
                movi @a4, t20_name_e - t20_name
                addr @a5, t12_val0
                invoke kahlua.kahlua_load_buffer
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 = 0
                addr @a3, t19_kbc_buf
                movi @a4, 16384
                invoke kahlua.kahlua_dump_kbc1_ex
                s_full := r0
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                if s_full == 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 = 1
                addr @a3, t17_bad_buf
                movi @a4, 4096
                invoke kahlua.kahlua_dump_kbc1_ex
                s_strip := r0
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                if s_strip == 0 then
                    s_ok = 0
                end
                if s_strip >=u s_full then
                    s_ok = 0
                end
            end

            // 2. Direct kahlua_eval on raw stripped KBC1 bytecode ("kbc-ok\n", 7 bytes)
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t17_bad_buf
                a2 := s_strip
                movi @a3, 100000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                if r0 ~= 7 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                t0 = 0
                addr @a0, test_out
                addr @a3, t20_exp
                while t0 <u 7 do
                    a1 = mem8[a0 + t0]
                    a2 = mem8[a3 + t0]
                    if a1 ~= a2 then
                        s_ok = 0
                        break
                    end
                    t0 += 1
                end
            end

            // 3. kahlua_disasm_proto on unstripped & stripped KBC1 + short-buffer sentinel
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t19_kbc_buf
                a2 := s_full
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 = 1
                a3 = 0
                a4 = 0
                invoke kahlua.kahlua_disasm_proto
                s_dlen := r0
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                if s_dlen <=u 40 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 = 1
                addr @a3, t20_dis_buf
                movi @a4, 4096
                invoke kahlua.kahlua_disasm_proto
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                if r0 ~= s_dlen then
                    s_ok = 0
                end
            end
            // Short-buffer non-overflow sentinel (cap = 16)
            if s_ok ~= 0 then
                addr @t0, t20_dis_buf
                t1 = 0x5A
                mem8[t0 + 16] = t1
                addr @a0, test_vm
                addr @a1, t12_val0
                a2 = 0
                addr @a3, t20_dis_buf
                a4 = 16
                invoke kahlua.kahlua_disasm_proto
                if r1:32 == 0 then
                    s_ok = 0
                end
                if r0 <=u 16 then
                    s_ok = 0
                end
                addr @t0, t20_dis_buf
                t1 = mem8[t0 + 16]
                if t1 ~= 0x5A then
                    s_ok = 0
                end
            end
            // Disassemble stripped KBC1 with verbose = 1 (null-safe =? & [-])
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t17_bad_buf
                a2 := s_strip
                addr @a3, t12_val1
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= 0 then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t12_val1
                a2 = 1
                addr @a3, t20_dis_buf
                movi @a4, 4096
                invoke kahlua.kahlua_disasm_proto
                if r1:32 ~= 0 then
                    s_ok = 0
                end
                if r0 <=u 30 then
                    s_ok = 0
                end
            end

            // 4. Adversarial KBC1 Verifier Regression Checks (all 6 P0 fixes)
            // 4a. Truncated 5-byte "KBC1\x01" via kahlua_load_buffer AND kahlua_eval -> KAHLUA_ERR_COMP
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t20_trunc5
                a2 = 5
                addr @a3, t20_name
                movi @a4, t20_name_e - t20_name
                addr @a5, t12_val0
                invoke kahlua.kahlua_load_buffer
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @a0, test_vm
                addr @a1, t20_trunc5
                a2 = 5
                movi @a3, 100000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end

            // 4b. Trailing garbage bytes (strip_len + 4) -> KAHLUA_ERR_COMP
            if s_ok ~= 0 then
                addr @t0, t17_bad_buf
                t0 += s_strip
                t1 = 0xDE
                mem8[t0 + 0] = t1
                t1 = 0xAD
                mem8[t0 + 1] = t1
                t1 = 0xBE
                mem8[t0 + 2] = t1
                t1 = 0xEF
                mem8[t0 + 3] = t1
                addr @a0, test_vm
                addr @a1, t17_bad_buf
                a2 := s_strip
                a2 += 4
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end

            // Build 68-byte minimal KBC1 skeleton in t20_dis_buf (code_len=2, max_stack=8, 0 consts/upvals/protos/lines)
            if s_ok ~= 0 then
                addr @a0, t20_dis_buf
                t0 = 0
                t1 = 0
                while t0 <u 72 do
                    mem32[a0 + t0] = t1:32
                    t0 += 4
                end
                addr @t0, t20_dis_buf
                movi @t1, 0x3143424B
                mem32[t0 + 0] = t1:32       // magic "KBC1"
                t1 = 1
                mem32[t0 + 4] = t1:32       // version=1, flags=0
                mem32[t0 + 8] = t1:32       // num_protos=1
                t1 = 68
                mem32[t0 + 12] = t1:32      // total_sz=68
                t1 = 2
                mem32[t0 + 16] = t1:32      // code_len=2
                t1 = 8
                mem32[t0 + 40] = t1:32      // max_stack=8
                movi @t1, 0x00010032
                mem32[t0 + 56] = t1:32      // code[1] = OP_RETURN A=0 B=1 C=0

                // 4c. Off-the-end OP_LOAD_BOOL (cc=1) at pc = clen - 2 -> KAHLUA_ERR_COMP
                movi @t1, 0x01010003
                mem32[t0 + 52] = t1:32      // code[0] = OP_LOAD_BOOL A=0 B=1 C=1
                addr @a0, test_vm
                addr @a1, t20_dis_buf
                a2 = 68
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end

            // 4d. Off-the-end OP_TEST_LTI at pc = clen - 2 -> KAHLUA_ERR_COMP
            if s_ok ~= 0 then
                addr @t0, t20_dis_buf
                movi @t1, 0x0101002E
                mem32[t0 + 52] = t1:32      // code[0] = OP_TEST_LTI A=0 B=1 C=1
                addr @a0, test_vm
                addr @a1, t20_dis_buf
                a2 = 68
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end

            // 4e. OP_TFOR_CALL at pc = clen - 2 (and with b = 0) -> KAHLUA_ERR_COMP
            if s_ok ~= 0 then
                addr @t0, t20_dis_buf
                movi @t1, 0x00010036
                mem32[t0 + 52] = t1:32      // code[0] = OP_TFOR_CALL A=0 B=1 C=0 (pc = clen - 2)
                addr @a0, test_vm
                addr @a1, t20_dis_buf
                a2 = 68
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end
            if s_ok ~= 0 then
                addr @t0, t20_dis_buf
                t1 = 72
                mem32[t0 + 12] = t1:32      // total_sz=72
                t1 = 3
                mem32[t0 + 16] = t1:32      // code_len=3
                t1 = 0x36
                mem32[t0 + 52] = t1:32      // code[0] = OP_TFOR_CALL A=0 B=0 C=0
                t1 = 0
                mem32[t0 + 56] = t1:32      // code[1] = OP_NOP
                movi @t1, 0x00010032
                mem32[t0 + 60] = t1:32      // code[2] = OP_RETURN A=0 B=1 C=0
                t1 = 0
                mem32[t0 + 64] = t1:32      // slen=0
                mem32[t0 + 68] = t1:32      // nlen=0
                addr @a0, test_vm
                addr @a1, t20_dis_buf
                a2 = 72
                addr @a3, t12_val0
                invoke kahlua.kahlua_load_kbc1
                if r0:32 ~= kahlua.KAHLUA_ERR_COMP then
                    s_ok = 0
                end
            end

            // 4f. Valid KBC1 executing OP_SET_LIST_W on integer R(0) -> passes verifier, catches KAHLUA_ERR_RT
            if s_ok ~= 0 then
                addr @t0, t20_dis_buf
                movi @t1, 0x002A0004
                mem32[t0 + 52] = t1:32      // code[0] = OP_LOAD_I A=0 sBx=42
                movi @t1, 0x00010037
                mem32[t0 + 56] = t1:32      // code[1] = OP_SET_LIST_W A=0 Bx=1
                movi @t1, 0x00010032
                mem32[t0 + 60] = t1:32      // code[2] = OP_RETURN A=0 B=1 C=0
                addr @a0, test_vm
                addr @a1, t20_dis_buf
                a2 = 72
                movi @a3, 100000
                addr @a4, test_out
                movi @a5, OUT_CAP
                invoke kahlua.kahlua_eval
                if r1:32 ~= kahlua.KAHLUA_ERR_RT then
                    s_ok = 0
                end
            end

            // Cleanup
            addr @a0, test_vm
            invoke kahlua.kahlua_destroy

            if s_ok ~= 0 then
                addr @a0, s_pass
                a1 = 7
                invoke print_str
                addr @a0, tn_20
                movi @a1, tn_20_e - tn_20
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_pass
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            else
                addr @a0, s_fail
                a1 = 7
                invoke print_str
                addr @a0, tn_20
                movi @a1, tn_20_e - tn_20
                invoke print_str
                addr @a0, s_nl
                a1 = 1
                invoke print_str
                addr @t0, n_fail
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1
            end
        end
        ret
    end

// Host native callback for Test 11:
//   ABI: arg0 = vm, arg1 = native_id, arg2 = nargs -> ret0 = nret (or -1 on error)
align 16
host_fn_dispatch:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_vm @ abi.s0, s_off @ abi.s1, s_acc @ abi.s2, s_cnt @ abi.s3, s_stk @ abi.s4, s_ret @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_vm := a0
            s_ret = -1
            s_stk = mem64[s_vm + 56]        // vm.stack
            s_off = 0
            s_off:32 = mem32[s_vm + 136]    // vm.stack_top
            s_off:32 -= a2:32               // base = stack_top - nargs
            s_off <<= 4                     // byte offset of vm.stack[base]

            if a1:32 == 101 then
                // host_val() -> 1337
                t0 = s_stk
                t0 += s_off
                t1 = 2
                mem32[t0 + 0] = t1:32
                t1 = 0
                mem32[t0 + 4] = t1:32
                t1 = 1337
                mem64[t0 + 8] = t1
                s_ret = 1
            elseif a1:32 == 102 then
                // host_add2(a, b) -> a * 100 + b
                if a2:32 >=u 2 then
                    t0 = s_stk
                    t0 += s_off
                    t1 = 0
                    t1:32 = mem32[t0 + 0]
                    if t1 == 2 then
                        t1 = 0
                        t1:32 = mem32[t0 + 16]
                        if t1 == 2 then
                            s_acc = mem64[t0 + 8]
                            t1 = 100
                            s_acc *= t1
                            t1 = mem64[t0 + 24]
                            s_acc += t1
                            t1 = 2
                            mem32[t0 + 0] = t1:32
                            t1 = 0
                            mem32[t0 + 4] = t1:32
                            mem64[t0 + 8] = s_acc
                            s_ret = 1
                        end
                    end
                end
            elseif a1:32 == 103 then
                // host_sum6(a0..a5) -> a0 + 2*a1 + 4*a2 + 8*a3 + 16*a4 + 32*a5
                if a2:32 >=u 6 then
                    s_acc = 0
                    s_cnt = 1               // weight = 1, 2, 4, 8, 16, 32
                    a3 = 0                  // i = 0..5
                    s_ret = 1
                    while a3 <u 6 do
                        t0 = a3
                        t0 <<= 4
                        t0 += s_off
                        t0 += s_stk
                        t1 = 0
                        t1:32 = mem32[t0 + 0]
                        if t1 ~= 2 then
                            s_ret = -1
                            break
                        end
                        t1 = mem64[t0 + 8]
                        t1 *= s_cnt
                        s_acc += t1
                        s_cnt <<= 1
                        a3 += 1
                    end
                    if s_ret == 1 then
                        t0 = s_stk
                        t0 += s_off
                        t1 = 2
                        mem32[t0 + 0] = t1:32
                        t1 = 0
                        mem32[t0 + 4] = t1:32
                        mem64[t0 + 8] = s_acc
                    end
                end
            elseif a1:32 == 104 then
                // host_gc(x) -> allocates 2500 ext strings to trigger GC during host call, returns x + 1
                if a2:32 >=u 1 then
                    t0 = s_stk
                    t0 += s_off
                    t1 = 0
                    t1:32 = mem32[t0 + 0]
                    if t1 == 2 then
                        s_acc = mem64[t0 + 8]
                        s_cnt = 2500
                        while s_cnt >u 0 do
                            a0 := s_vm
                            addr @a1, ext_ro_val
                            movi @a2, ext_ro_val_e - ext_ro_val
                            invoke kahlua.kahlua_new_ext_str
                            s_cnt -= 1
                        end
                        s_stk = mem64[s_vm + 56]
                        s_acc += 1
                        t0 = s_stk
                        t0 += s_off
                        t1 = 2
                        mem32[t0 + 0] = t1:32
                        t1 = 0
                        mem32[t0 + 4] = t1:32
                        mem64[t0 + 8] = s_acc
                        s_ret = 1
                    end
                end
            elseif a1:32 == 105 then
                // get_ctx() -> *kahlua_get_host_ctx(vm)
                a0 := s_vm
                invoke kahlua.kahlua_get_host_ctx
                if r0 ~= 0 then
                    s_acc = mem64[r0]
                    a0 = s_stk
                    a0 += s_off
                    a1 := s_acc
                    invoke kahlua.kahlua_val_set_int
                    s_ret = 1
                end
            elseif a1:32 == 106 then
                // reg_cb(val) -> kahlua_ref(vm, &val)
                if a2:32 >=u 1 then
                    a0 := s_vm
                    a1 = s_stk
                    a1 += s_off
                    invoke kahlua.kahlua_ref
                    s_acc := r0
                    s_stk = mem64[s_vm + 56]
                    a0 = s_stk
                    a0 += s_off
                    a1 := s_acc
                    invoke kahlua.kahlua_val_set_int
                    s_ret = 1
                end
            elseif a1:32 == 107 then
                // handle_get_id(self) -> data (verifying kind_tag == 7 in aux[0..7])
                if a2:32 >=u 1 then
                    a0 = s_stk
                    a0 += s_off
                    invoke kahlua.kahlua_val_as_handle
                    t0 := r0
                    t0 &= 0xFF
                    if t0 == 7 then
                        s_acc := r1
                        a0 = s_stk
                        a0 += s_off
                        a1 := s_acc
                        invoke kahlua.kahlua_val_set_int
                        s_ret = 1
                    end
                end
            elseif a1:32 == 108 then
                // async_wait(ticks) -> yields payload (ticks * 10) cleanly via kahlua_yield(vm, 1)
                if a2:32 >=u 1 then
                    a0 = s_stk
                    a0 += s_off
                    invoke kahlua.kahlua_val_as_int
                    s_acc := r0
                    t0 = 10
                    s_acc *= t0
                    a0 = s_stk
                    a0 += s_off
                    a1 := s_acc
                    invoke kahlua.kahlua_val_set_int
                    a0 := s_vm
                    a1 = 1
                    invoke kahlua.kahlua_yield
                    s_ret := r0
                end
            end
            r0 := s_ret
        end
        ret
    end

// ---- Main Test Driver ----

align 16
host_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            addr @a0, s_banner
            movi @a1, s_banner_end - s_banner
            invoke print_str

            // 1. Arithmetic
            addr @a0, tn_1
            movi @a1, tn_1_e - tn_1
            addr @a2, tc_1
            movi @a3, tc_1_e - tc_1
            addr @a4, te_1
            movi @a5, te_1_e - te_1
            invoke run_test_ok

            // 2. Tables & stdlib
            addr @a0, tn_2
            movi @a1, tn_2_e - tn_2
            addr @a2, tc_2
            movi @a3, tc_2_e - tc_2
            addr @a4, te_2
            movi @a5, te_2_e - te_2
            invoke run_test_ok

            // 3. Closures & per-iteration for-loop upvalue capture
            addr @a0, tn_3
            movi @a1, tn_3_e - tn_3
            addr @a2, tc_3
            movi @a3, tc_3_e - tc_3
            addr @a4, te_3
            movi @a5, te_3_e - te_3
            invoke run_test_ok

            // 4a. Lua 5.5 global declarations
            addr @a0, tn_4a
            movi @a1, tn_4a_e - tn_4a
            addr @a2, tc_4a
            movi @a3, tc_4a_e - tc_4a
            addr @a4, te_4a
            movi @a5, te_4a_e - te_4a
            invoke run_test_ok

            // 4b. Lua 5.5 global <const> X write -> compile error
            addr @a0, tn_4b
            movi @a1, tn_4b_e - tn_4b
            addr @a2, tc_4b
            movi @a3, tc_4b_e - tc_4b
            a4 = kahlua.KAHLUA_ERR_COMP
            movi @a5, 100000
            invoke run_test_err

            // 4c. Lua 5.5 global <const> * undeclared write -> compile error
            addr @a0, tn_4c
            movi @a1, tn_4c_e - tn_4c
            addr @a2, tc_4c
            movi @a3, tc_4c_e - tc_4c
            a4 = kahlua.KAHLUA_ERR_COMP
            movi @a5, 100000
            invoke run_test_err

            // 5a. Lua 5.5 numeric for-loop var direct assign -> compile error
            addr @a0, tn_5a
            movi @a1, tn_5a_e - tn_5a
            addr @a2, tc_5a
            movi @a3, tc_5a_e - tc_5a
            a4 = kahlua.KAHLUA_ERR_COMP
            movi @a5, 100000
            invoke run_test_err

            // 5b. Lua 5.5 numeric for-loop var closure assign -> compile error
            addr @a0, tn_5b
            movi @a1, tn_5b_e - tn_5b
            addr @a2, tc_5b
            movi @a3, tc_5b_e - tc_5b
            a4 = kahlua.KAHLUA_ERR_COMP
            movi @a5, 100000
            invoke run_test_err

            // 5c. Lua 5.5 generic for-loop 1st var assign -> compile error
            addr @a0, tn_5c
            movi @a1, tn_5c_e - tn_5c
            addr @a2, tc_5c
            movi @a3, tc_5c_e - tc_5c
            a4 = kahlua.KAHLUA_ERR_COMP
            movi @a5, 100000
            invoke run_test_err

            // 5d. Lua 5.5 generic for-loop 2nd var mutable -> OK
            addr @a0, tn_5d
            movi @a1, tn_5d_e - tn_5d
            addr @a2, tc_5d
            movi @a3, tc_5d_e - tc_5d
            addr @a4, te_5d
            movi @a5, te_5d_e - te_5d
            invoke run_test_ok

            // 6a. Lua 5.5 named varargs
            addr @a0, tn_6a
            movi @a1, tn_6a_e - tn_6a
            addr @a2, tc_6a
            movi @a3, tc_6a_e - tc_6a
            addr @a4, te_6a
            movi @a5, te_6a_e - te_6a
            invoke run_test_ok

            // 6b. Lua 5.5 named vararg binding is <const> -> compile error
            addr @a0, tn_6b
            movi @a1, tn_6b_e - tn_6b
            addr @a2, tc_6b
            movi @a3, tc_6b_e - tc_6b
            a4 = kahlua.KAHLUA_ERR_COMP
            movi @a5, 100000
            invoke run_test_err

            // 7. External zero-copy string
            invoke run_test_7

            // 8a. pcall / error unwinding
            addr @a0, tn_8a
            movi @a1, tn_8a_e - tn_8a
            addr @a2, tc_8a
            movi @a3, tc_8a_e - tc_8a
            addr @a4, te_8a
            movi @a5, te_8a_e - te_8a
            invoke run_test_ok

            // 8b. Instruction fuel cutoff on infinite loop
            addr @a0, tn_8b
            movi @a1, tn_8b_e - tn_8b
            addr @a2, tc_8b
            movi @a3, tc_8b_e - tc_8b
            a4 = kahlua.KAHLUA_ERR_FUEL
            movi @a5, 5000
            invoke run_test_err

            // 8c. Instruction fuel cutoff across pcall
            addr @a0, tn_8c
            movi @a1, tn_8c_e - tn_8c
            addr @a2, tc_8c
            movi @a3, tc_8c_e - tc_8c
            a4 = kahlua.KAHLUA_ERR_FUEL
            movi @a5, 5000
            invoke run_test_err

            // 9. Mark-sweep GC stress loop inside 128 KiB heap
            addr @a0, tn_9
            movi @a1, tn_9_e - tn_9
            addr @a2, tc_9
            movi @a3, tc_9_e - tc_9
            addr @a4, te_9
            movi @a5, te_9_e - te_9
            invoke run_test_ok

            // 10. Core language features
            addr @a0, tn_10
            movi @a1, tn_10_e - tn_10
            addr @a2, tc_10
            movi @a3, tc_10_e - tc_10
            addr @a4, te_10
            movi @a5, te_10_e - te_10
            invoke run_test_ok

            // 11. Host native registration & dispatch
            invoke run_test_11

            // 12. Public Host FFI
            invoke run_test_12

            // 13. Issue #13: host_ctx, kahlua_ref/call_ref/call_val, KVAL_HANDLE, load_buffer
            invoke run_test_13

            // 14. Issue #21: per-VM seeded SipHash-1-3 string/table hashing
            invoke run_test_14

            // 15. Issue #22: budget-paced tri-color incremental GC (kahlua_gc_step) in 128 KiB heap
            invoke run_test_15

            // 16. Issue #19: host-driven async coroutine yield (KAHLUA_ERR_YIELD=5 & VM_EXT_YIELD_QUEUE)
            invoke run_test_16

            // 17. Issue #20: shared PROT_READ KBC1 zero-copy across 2 VMs + strict verifier
            invoke run_test_17

            // 18. Issue #18: bounded 4 KiB LRU W^X code-cache slab + live Win64 x64 JIT execution
            invoke run_test_18

            // 19. Uncapped Category 1 limits, kahlua_set_limit controls, >512-insn JIT & 270-upval KBC1
            invoke run_test_19

            // 20. Stripped KBC1 dump, direct KBC1 eval, bytecode disassembler & P0 KBC1 verifier hardening
            invoke run_test_20

            // Summary & return exit code
            addr @t0, n_fail
            t1 = mem64[t0]
            if t1 ~= 0 then
                addr @a0, s_some_fail
                movi @a1, s_some_fail_e - s_some_fail
                invoke print_str
                r0 = 1
            else
                addr @a0, s_all_ok
                movi @a1, s_all_ok_e - s_all_ok
                invoke print_str
                r0 = 0
            end
        end
        ret
    end

// ---- Emitted Code & Rodata ----
emit osio.text
emit osvm.text
emit osvm.text_jit
emit kahlua.text
emit kahlua.rodata

// ---- Test Strings ----
s_banner:    byte "=== Kahlua Lua 5.5 VM Native Host Verification ===\n"
s_banner_end:
s_pass:      byte "[PASS] "
s_fail:      byte "[FAIL] "
s_got_err:   byte " | err:    "
s_got_out:   byte " | got="
s_exp_out:   byte " | exp="
s_nl:        byte "\n"
s_all_ok:    byte "=== ALL KAHLUA TESTS PASSED ===\n"
s_all_ok_e:
s_some_fail: byte "=== SOME KAHLUA TESTS FAILED ===\n"
s_some_fail_e:

ext_name:     byte "EXT"
ext_ro_val:   byte "hello_ext_zero_copy"
ext_ro_val_e:

// Test 1: Arithmetic
tn_1: byte "1. Arithmetic (i64, f64, floor // & %, div-by-zero)"
tn_1_e:
tc_1: byte "print(-7 // 3, -7 % 3, 7 // -3, 7 % -3, 1.5 + 2.25, 10 / 4)\nlocal ok1 = pcall(function() return 1 // 0 end)\nlocal ok2 = pcall(function() return 1 % 0 end)\nprint(ok1, ok2, math.floor(-2.3), math.ceil(-2.3), math.abs(-9), math.min(5, 2, 8), math.max(5, 2, 8))"
tc_1_e:
te_1: byte "-3\t2\t-3\t-2\t3.75\t2.5\nfalse\tfalse\t-3\t-2\t9\t2\t8\n"
te_1_e:

// Test 2: Tables & stdlib
tn_2: byte "2. Tables, table.create, pairs, ipairs, insert/remove/concat, string, methods"
tn_2_e:
tc_2: byte "local t = {a = 1, 10, 20}\nlocal e = table.create(32, 8)\ntable.insert(t, 30)\ntable.insert(t, 2, 15)\nlocal rem = table.remove(t, 2)\nlocal sum = 0\nfor i, v in ipairs(t) do sum = sum + i * v end\nlocal kcnt = 0\nfor k, v in pairs(t) do kcnt = kcnt + 1 end\nlocal obj = { x = 10 }\nfunction obj:add(d) self.x = self.x + d; return self.x end\nlocal s = string.upper(string.sub('hello world', 1, 5))\nlocal f1, f2 = string.find('abcdef', 'cd')\nprint(#t, #e, t.a, rem, sum, kcnt, table.concat(t, '-'), obj:add(5), s, string.lower('XY'), f1, f2, type(e))"
tc_2_e:
te_2: byte "3\t0\t1\t15\t140\t4\t10-20-30\t15\tHELLO\txy\t3\t4\ttable\n"
te_2_e:

// Test 3: Closures & per-iteration for-loop upvalue capture
tn_3: byte "3. Closures & per-iteration for-loop upvalue capture"
tn_3_e:
tc_3: byte "local function make_ctr(n) return function() n = n + 1; return n end end\nlocal c = make_ctr(10)\nlocal fns = {}\nfor i = 1, 5 do fns[i] = function() return i end end\nprint(c(), c(), fns[1](), fns[3](), fns[5]())"
tc_3_e:
te_3: byte "11\t12\t1\t3\t5\n"
te_3_e:

// Test 4a: Lua 5.5 global declarations
tn_4a: byte "4a. Lua 5.5 global declarations (init, reinit err, contextual, block scope, none)"
tn_4a_e:
tc_4a: byte "global x = 1\nglobal flag = false\nlocal ok1 = pcall(function() global x = 2 end)\nlocal ok2 = pcall(function() global flag = true end)\nglobal none = 5\nglobal function gfn(a) return a * 2 end\nlocal v = 10\ndo global v; v = 99 end\nlocal global = 7\nlocal t = { global = 9 }\nprint(x, ok1, ok2, none, gfn(21), v, _ENV.v, global, t.global)"
tc_4a_e:
te_4a: byte "1\tfalse\tfalse\t5\t42\t10\t99\t7\t9\n"
te_4a_e:

// Test 4b: global <const> X write -> compile error
tn_4b: byte "4b. Lua 5.5 global <const> X write -> compile error"
tn_4b_e:
tc_4b: byte "global <const> X = 42\nX = 99"
tc_4b_e:

// Test 4c: global <const> * undeclared write -> compile error
tn_4c: byte "4c. Lua 5.5 global <const> * undeclared write -> compile error"
tn_4c_e:
tc_4c: byte "global <const> *\nundecl = 1"
tc_4c_e:

// Test 5a: numeric for var direct assign -> compile error
tn_5a: byte "5a. Lua 5.5 numeric for control var direct assign -> compile error"
tn_5a_e:
tc_5a: byte "for i = 1, 3 do i = 9 end"
tc_5a_e:

// Test 5b: numeric for var closure assign -> compile error
tn_5b: byte "5b. Lua 5.5 numeric for control var closure assign -> compile error"
tn_5b_e:
tc_5b: byte "for i = 1, 3 do local f = function() i = 9 end end"
tc_5b_e:

// Test 5c: generic for 1st var assign -> compile error
tn_5c: byte "5c. Lua 5.5 generic for 1st control var assign -> compile error"
tn_5c_e:
tc_5c: byte "for k, v in pairs({a=1}) do k = 'x' end"
tc_5c_e:

// Test 5d: generic for 2nd var mutable -> OK
tn_5d: byte "5d. Lua 5.5 generic for 2nd var mutable -> OK"
tn_5d_e:
tc_5d: byte "for k, v in pairs({a=1}) do v = 0; print(k, v) end"
tc_5d_e:
te_5d: byte "a\t0\n"
te_5d_e:

// Test 6a: Lua 5.5 named varargs
tn_6a: byte "6a. Lua 5.5 named varargs (args.n, args[1], mutation reflected in ...)"
tn_6a_e:
tc_6a: byte "local function f(a, ...args)\n  local n0, v1 = args.n, args[1]\n  args[1] = 99\n  args.n = 2\n  local x, y = ...\n  return a, n0, v1, select('#', ...), x, y\nend\nprint(f(10, 20, 30, 40))"
tc_6a_e:
te_6a: byte "10\t3\t20\t2\t99\t30\n"
te_6a_e:

// Test 6b: Lua 5.5 named vararg binding is <const> -> compile error
tn_6b: byte "6b. Lua 5.5 named vararg binding is <const> -> compile error"
tn_6b_e:
tc_6b: byte "local function f(...args) args = {} end"
tc_6b_e:

// Test 7: External zero-copy string
tn_7: byte "7. External zero-copy string (equality + table key lookup)"
tn_7_e:
tc_7: byte "local t = {}\nt['hello_ext_zero_copy'] = 777\nlocal t2 = {}\nt2[EXT] = 888\nprint(EXT == 'hello_ext_zero_copy', #EXT, t[EXT], t2['hello_ext_zero_copy'])"
tc_7_e:
te_7: byte "true\t19\t777\t888\n"
te_7_e:

// Test 8a: pcall / error unwinding
tn_8a: byte "8a. pcall / error unwinding"
tn_8a_e:
tc_8a: byte "local ok, err = pcall(function() error('boom') end)\nlocal ok2, v = pcall(function(a, b) return a + b end, 19, 23)\nprint(ok, err, ok2, v)"
tc_8a_e:
te_8a: byte "false\tboom\ttrue\t42\n"
te_8a_e:

// Test 8b: Fuel cutoff
tn_8b: byte "8b. Instruction fuel cutoff on infinite loop"
tn_8b_e:
tc_8b: byte "while true do end"
tc_8b_e:

// Test 8c: Fuel cutoff across pcall
tn_8c: byte "8c. Instruction fuel cutoff across pcall"
tn_8c_e:
tc_8c: byte "pcall(function() while true do end end)"
tc_8c_e:

// Test 9: Mark-sweep GC stress loop inside 128 KiB heap
tn_9: byte "9. Mark-sweep GC stress loop (3000 tables + strings in 128 KiB heap)"
tn_9_e:
tc_9: byte "local acc = 0\nfor i = 1, 3000 do\n  local t = { i, 's_' .. i, a = i * 2 }\n  acc = acc + t[1]\nend\nprint(acc)"
tc_9_e:
te_9: byte "4501500\n"
te_9_e:

// Test 10: Core language features
tn_10: byte "10. Core Lua (repeat..until, break, multi-assign/return, comments, tonumber/assert)"
tn_10_e:
tc_10: byte "-- line comment\n--[[ block\ncomment ]]\nlocal a, b = 1, 2\na, b = b, a\nlocal function pair() return 10, 20 end\nlocal x, y = pair()\nlocal n = 0\nrepeat\n  local step = 2\n  n = n + step\nuntil n >= 6\nlocal brk = 0\nfor i = 1, 10 do\n  if i == 4 then break end\n  brk = brk + i\nend\nlocal sc = (false and 1) or (nil or 'ok')\nprint(a, b, x, y, n, brk, sc, tonumber('ff', 16), tostring(true), assert(123))"
tc_10_e:
te_10: byte "2\t1\t10\t20\t6\t6\tok\t255\ttrue\t123\n"
te_10_e:

// Test 11: Host native registration & dispatch (incl. multi-arg inside functions with loops & GC during host call)
host_fn_name:   byte "host_val"
host_add2_name: byte "host_add2"
host_sum6_name: byte "host_sum6"
host_gc_name:   byte "host_gc"
tn_11: byte "11. Host native registration & dispatch (multi-arg, loops, pcall, GC roots)"
tn_11_e:
tc_11: byte "local function f()\n  local a, b, c, d = 11, 22, 33, 44\n  local r = host_add2(7, 42)\n  for i = 1, 2 do r = r + i end\n  return r + a + b + c + d\nend\nlocal function g()\n  local pad = 1\n  local s = host_sum6(-1, -1, -1, 1, -1, -1)\n  for i = 1, 3 do pad = pad + i end\n  return s + pad\nend\nlocal function h()\n  local t1 = { v = 100 }\n  local t2 = { v = 200 }\n  local t3 = { v = 300 }\n  local res = host_gc(99)\n  for i = 1, 2 do res = res + i end\n  return res + t1.v + t2.v + t3.v\nend\nlocal ok, pv = pcall(host_add2, 3, 9)\nprint(host_val(), f(), g(), h(), ok, pv)"
tc_11_e:
te_11: byte "1337\t855\t-40\t703\ttrue\t309\n"
te_11_e:

// Test 12: Public Host FFI (kahlua_call_global, zero-alloc kahlua_table_get_cstr, traceback, kahlua_destroy)
tn_12: byte "12. Public Host FFI (call_global, table_get_cstr, traceback, destroy)"
tn_12_e:
tc_12: byte "function on_event(x, msg) return x * 2, msg .. '!' end\nfunction boom() error('kaboom') end\ncfg = { title = 'hi', count = 7 }"
tc_12_e:
t12_fn_on_event: byte "on_event"
t12_fn_boom:     byte "boom"
t12_arg_ok:      byte "ok"
t12_k_cfg:       byte "cfg"
t12_k_count:     byte "count"
t12_k_title:     byte "title"
t12_k_missing:   byte "missing"

// Test 13: Issue #13 (host_ctx, kahlua_ref/unref/call_ref/call_val, KVAL_HANDLE + mt, kahlua_load_buffer)
tn_13: byte "13. Host ctx, GC-rooted ref/call_ref/call_val, KVAL_HANDLE+mt, load_buffer"
tn_13_e:
tc_13a: byte "assert(get_ctx() == 7777)\nlocal function make_cb(b) return function(x) return b + x end end\nsaved_ref_id = reg_cb(make_cb(100))\ncollectgarbage('collect')\nfor i = 1, 200 do local t = { i, 'junk_' .. i } end\ncollectgarbage('collect')\nh_mt = {\n  __index = { get_id = handle_get_id },\n  __tostring = function(self) return 'H:' .. self:get_id() end,\n  __eq = function(a, b) return (a:get_id() & 0xFF) == (b:get_id() & 0xFF) end,\n}"
tc_13a_e:
tc_13b: byte "assert(type(h) == 'userdata')\nassert(h:get_id() == 0x1234)\nassert(tostring(h) == 'H:4660')\nassert(getmetatable(h) == h_mt)\nassert(h == h2)\nassert(h ~= h3)\nassert(h_gen:get_id() == 0x5678)\nassert(tostring(h_gen) == 'H:22136')\nassert(getmetatable(h_gen) == h_mt)\nassert(h_gen2:get_id() == 0x1234)\nassert(tostring(h_gen2) == 'H:4660')\nassert(getmetatable(h_gen2) == h_mt)\nassert(not rawequal(h, h_gen2))"
tc_13b_e:
t13_fn_get_ctx:    byte "get_ctx"
t13_fn_reg_cb:     byte "reg_cb"
t13_fn_h_get_id:   byte "handle_get_id"
t13_k_ref_id:      byte "saved_ref_id"
t13_k_h_mt:        byte "h_mt"
t13_k_h:           byte "h"
t13_k_h2:          byte "h2"
t13_k_h3:          byte "h3"
t13_k_hgen:        byte "h_gen"
t13_k_hgen2:       byte "h_gen2"
t13_buf_ok:        byte "return 99"
t13_buf_ok_e:
t13_buf_name:      byte "@buf.lua"
t13_buf_name_e:
t13_buf_bad:       byte "return +"
t13_buf_bad_e:
t13_buf_bad_name:  byte "@bad.lua"
t13_buf_bad_name_e:

// Test 14: Issue #21 (Per-VM seeded SipHash-1-3)
tn_14: byte "14. Per-VM SipHash-1-3 vectors, determinism & live re-seeding"
tn_14_e:
t14_s_hello: byte "hello"
t14_s_vec15: byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14
t14_k_tbl:   byte "t14"
t14_k_alpha: byte "alpha"
tc_14a: byte "t14 = { alpha = 111, beta = 222, gamma = 333, [42] = 'numkey', [3.5] = 'fltkey' }\nfor i = 1, 40 do t14['k_' .. i] = i * 7 end"
tc_14a_e:
tc_14b: byte "assert(t14.alpha == 111 and t14.beta == 222 and t14.gamma == 333)\nassert(t14[42] == 'numkey' and t14[3.5] == 'fltkey')\nfor i = 1, 40 do assert(t14['k_' .. i] == i * 7) end"
tc_14b_e:

// Test 15: Issue #22 (Budget-paced tri-color incremental GC in tight 128 KiB heap)
tn_15: byte "15. Incremental tri-color GC (kahlua_gc_step pause-bound & 128 KiB stress)"
tn_15_e:
tc_15_setup: byte "live = {}\nfor i = 1, 60 do live[i] = { k = 'item_' .. i, v = i * 5 } end\nco = coroutine.create(function() local acc = 0 for i = 1, 200 do local s = coroutine.yield(acc) acc = acc + #s end return acc end)\nlocal ok, v = coroutine.resume(co)\nassert(ok and v == 0)\nfunction tick(n)\n  local idx = (n % 60) + 1\n  live[idx].k = 'mut_' .. n\n  live[idx].v = n\n  for j = 1, 8 do local junk = { 'g_' .. n .. '_' .. j, j } end\n  local ok2, v2 = coroutine.resume(co, 'tick_' .. n)\n  assert(ok2 and type(v2) == 'number')\n  return live[idx].v\nend"
tc_15_setup_e:
tc_15_verify: byte "for i = 1, 60 do assert(type(live[i].k) == 'string' and type(live[i].v) == 'number') end\nassert(live[(80 % 60) + 1].k == 'mut_80' and live[(80 % 60) + 1].v == 80)"
tc_15_verify_e:
t15_fn_tick: byte "tick"

// Test 16: Issue #19 (Host-driven async coroutine yield & resume + error propagation)
tn_16: byte "16. Async host coroutine yield (KAHLUA_ERR_YIELD=5, fuel, multi-coro, err)"
tn_16_e:
t16_fn_wait:     byte "async_wait"
t16_fn_quest:    byte "quest"
t16_fn_qpcall:   byte "quest_pcall"
t16_fn_quncaught: byte "quest_uncaught"
t16_k_coA:       byte "coA"
t16_k_coB:       byte "coB"
t16_err_msg:     byte "rpc_timeout"
tc_16_setup: byte "function quest(x)\n  local captured = x + 5\n  local function get_cap() return captured end\n  local a, b = async_wait(x)\n  captured = captured + a + b\n  local c = async_wait(2)\n  return get_cap() + c\nend\nfunction quest_pcall()\n  local ok, err = pcall(async_wait, 9)\n  return ok, err\nend\nfunction quest_uncaught()\n  return async_wait(9)\nend\ncoA = coroutine.create(function(v) local r = async_wait(v); return v * 100 + r end)\ncoB = coroutine.create(function(v) local r = async_wait(v); return v * 100 + r end)"
tc_16_setup_e:

// Test 17: Issue #20 (Shared PROT_READ KBC1 zero-copy across 2 VMs + strict verifier)
tn_17: byte "17. Shared PROT_READ KBC1 bytecode across 2 VMs (diff SipHash) + verifier"
tn_17_e:
t17_name: byte "@shared_kbc1.lua"
t17_name_e:
tc_17_src: byte "local base = ...\nlocal tbl = { alpha = 10, beta = 20 }\nlocal function make_acc(k)\n  local s = tbl[k]\n  return function(n)\n    for i = 1, n do s = s + i end\n    return s\n  end\nend\nlocal f = make_acc('alpha')\nreturn f(base) + tbl.beta"
tc_17_src_e:
tc_17_load_ok: byte "local f, e = load(KBC_BIN, 'bin', 'b'); assert(f and not e); assert(f(5) == 45); local f2, e2 = load(KBC_BIN, 'txt', 't'); assert(not f2 and e2)"
tc_17_load_ok_e:
t17_k_bin: byte "KBC_BIN"

// Test 18: Issue #18 (Bounded LRU W^X code-cache slab + live Win64 x64 JIT execution)
tn_18: byte "18. Bounded 4 KiB LRU W^X JIT slab (true LRU, GC unlink, seal-fail) + Win64 x64 JIT"
tn_18_e:
t18_k_f1: byte "f1"
t18_k_f2: byte "f2"
t18_k_wh: byte "wh"
t18_k_wm: byte "wm"
t18_k_wr: byte "wr"
tc_18_lru: byte "function f1(n) local s=0; local a=n+1; local b=a*2; local c=b-3; for i=1,n do s=s+i*1+a-a+b-b+c-c end; return s end\nfunction f2(n) local s=0; local a=n+2; local b=a*2; local c=b-3; for i=1,n do s=s+i*2+a-a+b-b+c-c end; return s end\nfunction f3(n) local s=0; local a=n+3; local b=a*2; local c=b-3; for i=1,n do s=s+i*3+a-a+b-b+c-c end; return s end\nfunction f4(n) local s=0; local a=n+4; local b=a*2; local c=b-3; for i=1,n do s=s+i*4+a-a+b-b+c-c end; return s end\nfunction f5(n) local s=0; local a=n+5; local b=a*2; local c=b-3; for i=1,n do s=s+i*5+a-a+b-b+c-c end; return s end\nfunction f6(n) local s=0; local a=n+6; local b=a*2; local c=b-3; for i=1,n do s=s+i*6+a-a+b-b+c-c end; return s end\nfunction f7(n) local s=0; local a=n+7; local b=a*2; local c=b-3; for i=1,n do s=s+i*7+a-a+b-b+c-c end; return s end\nfunction f8(n) local s=0; local a=n+8; local b=a*2; local c=b-3; for i=1,n do s=s+i*8+a-a+b-b+c-c end; return s end\nfor k=1,6 do assert(f1(5)==15) end\nfor k=1,6 do assert(f2(5)==30) end\nfor k=1,6 do assert(f3(5)==45) end\nassert(f1(5)==15)\nfor k=1,6 do assert(f4(5)==60) end\nassert(f1(5)==15)\nfor k=1,6 do assert(f5(5)==75) end\nassert(f1(5)==15)\nfor k=1,6 do assert(f6(5)==90) end\nassert(f1(5)==15)\nfor k=1,6 do assert(f7(5)==105) end\nassert(f1(5)==15)\nfor k=1,6 do assert(f8(5)==120) end\nassert(f1(5)==15)"
tc_18_lru_e:
tc_18_reheat: byte "for k=1,8 do assert(f2(5)==30) end; assert(f1(5)==15)"
tc_18_reheat_e:
tc_18_seal_fail: byte "function f9(n) local s=0; for i=1,n do s=s+i*9 end; return s end\nfor k=1,6 do assert(f9(5)==135) end\nassert(f1(5)==15)"
tc_18_seal_fail_e:
tc_18_gc_unlink: byte "f1=nil; f2=nil; f3=nil; f4=nil; f5=nil; f6=nil; f7=nil; f8=nil; f9=nil\nlocal g = load('local n=...; local s=0; for i=1,n do s=s+i end; return s')\nfor k=1,6 do assert(g(10)==55) end\ng = nil"
tc_18_gc_unlink_e:
tc_18_win64_setup: byte "local function wh_loc(x) return x * 3 + 1 end\nwh = wh_loc\nfunction wm(n) local s = 0; for i = 1, n do s = s + wh_loc(i) end; return s end\nlocal function wr_loc(n) if n == 0 then return 0 elseif n == 103 then return #tostring(n) elseif 100 <= n then return 1 + wr_loc(n + 1) end return n + wr_loc(n - 1) end\nwr = wr_loc"
tc_18_win64_setup_e:

// Test 19: Uncapped Category 1 limits & kahlua_set_limit / kahlua_get_limit controls
tn_19: byte "19. Configurable limits (clamp/uncap), >600-insn JIT & 270-upval KBC1"
tn_19_e:
t19_k_big:     byte "big_fn"
t19_k_upchunk: byte "upchunk"
tc_19_low_frames: byte "function r19(n) if n<=0 then return 0 end return 1+r19(n-1) end\nlocal ok, e = pcall(r19, 20)\nassert(not ok)"
tc_19_low_frames_e:
tc_19_hi_frames: byte "assert(r19(80) == 80)"
tc_19_hi_frames_e:
tc_19_low_stack: byte "local t = {} for i=1,100 do t[i]=i end\nlocal ok = pcall(function() return select('#', table.unpack(t)) end)\nassert(not ok)"
tc_19_low_stack_e:
tc_19_hi_stack: byte "local t = {} for i=1,600 do t[i]=i end\nassert(select('#', table.unpack(t)) == 600)"
tc_19_hi_stack_e:
tc_19_big_jit: byte "local p = {'return function(x) local s=x\\n'} for i=1,550 do p[#p+1]='s=s+1\\n' end p[#p+1]='return s end'\nbig_fn = assert(load(table.concat(p)))()\nfor k=1,8 do assert(big_fn(10) == 560) end"
tc_19_big_jit_e:
tc_19_big_run: byte "for k=1,8 do assert(big_fn(20) == 570) end"
tc_19_big_run_e:
tc_19_up270: byte "local p = {} for i=1,270 do p[#p+1]='local u'..i..'='..i..'\\n' end p[#p+1]='local f=function() return 0' for i=1,270 do p[#p+1]='+u'..i end p[#p+1]=' end return f()'\nupchunk = assert(load(table.concat(p)))"
tc_19_up270_e:

// Test 20: Stripped KBC1 dump, direct KBC1 eval, disassembler & KBC1 verifier P0 regressions
tn_20: byte "20. Stripped KBC1 dump, direct KBC1 eval, disasm & P0 KBC1 verifier hardening"
tn_20_e:
t20_name: byte "@t20_src.lua"
t20_name_e:
tc_20_src: byte "local t = { v = 10 }\nt.v = t.v + 5\nlocal function add(k)\n  local s = t.v\n  for i = 1, k do s = s + i end\n  return s\nend\nif add(5) == 30 then print('kbc-ok') end"
tc_20_src_e:
t20_exp: byte "kbc-ok\n"
t20_trunc5: byte 0x4B, 0x42, 0x43, 0x31, 0x01

text_end:
if_abi darwin_a64
    align 0x4000
else
    align 0x1000
end
file_end:

region bss, address=file_end
bss_start:
    test_vm:    reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
    test_heap:  reserve u8[HEAP_BYTES], align=16
    test_vm2:   reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
    test_heap2: reserve u8[HEAP_BYTES], align=16
    test_out:   reserve u8[OUT_CAP], align=16
    n_pass:     reserve u64, align=8
    n_fail:     reserve u64, align=8
    t12_args:   reserve u8[32], align=16
    t12_val0:   reserve u8[kahlua.KAHLUA_VAL_SIZE], align=16
    t12_val1:   reserve u8[kahlua.KAHLUA_VAL_SIZE], align=16
    t13_ctx_val: reserve u64, align=8
    t17_bad_buf: reserve u8[4096], align=16
    t18_fail_seal: reserve u64, align=8
    t19_kbc_buf: reserve u8[16384], align=16
    t20_dis_buf: reserve u8[4096], align=16
bss_end:
end
