// kahlua/jit_rt.asm — 6-ABI W^X JIT Host Call & Invoke Bridge (Sapphire Contract-Proven)
// Targets: sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64.

// hydro: function jit_abi_is_win64(): u32
// hydro: function jit_host_alloc(fn_ptr: u64, size: u64): *u8
// hydro: function jit_host_write_begin(fn_ptr: u64, ptr: *u8, size: u64): i64
// hydro: function jit_host_seal(fn_ptr: u64, ptr: *u8, size: u64): *u8
// hydro: function jit_invoke(fn_ptr: u64, vm: *u8, fr: *u8, entry_pc: u32): (i64, u64)

if_arch x86
    bits 64
end

contract jit_abi_is_win64
    inputs    none
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract jit_alloc_cb
    callback
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract jit_seal_cb
    callback
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

if_abi win64_x64
    contract jit_entry_cb
        callback
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
        outputs   abi.ret0, abi.ret1
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end
else
    contract jit_entry_cb
        callback
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
        outputs   abi.ret0, abi.ret1
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end
end

contract jit_host_alloc
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract jit_host_write_begin
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract jit_host_seal
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract jit_invoke
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

region text

align 16
jit_abi_is_win64:
    if_abi win64_x64
        mov eax, 1
        ret
    else
        do
            let r0 @ abi.ret0
            r0 = 0
            ret
        end
    end

align 16
jit_host_alloc:
    do
        let fn @ abi.t0, a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        if a0 == 0 then
            r0 = 0
            ret
        end
        frame save abi.lr, align 16
            fn := a0
            a0 := a1
            invoke_ind @fn // advise:contract jit_alloc_cb
        end
        ret
    end

align 16
jit_host_write_begin:
    do
        let fn @ abi.t0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        if a0 == 0 then
            r0 = -1
            ret
        end
        frame save abi.lr, align 16
            fn := a0
            a0 := a1
            a1 := a2
            invoke_ind @fn // advise:contract jit_seal_cb
        end
        ret
    end

align 16
jit_host_seal:
    do
        let fn @ abi.t0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        if a0 == 0 then
            r0 = 0
            ret
        end
        frame save abi.lr, align 16
            fn := a0
            a0 := a1
            a1 := a2
            invoke_ind @fn // advise:contract jit_seal_cb
        end
        ret
    end

// jit_invoke(fn_ptr, vm, fr, entry_pc) -> (r0=status, r1=rem_fuel)
// Loads fuel = vm.fuel ([vm + 120]) and base_ptr = vm.stack ([vm + 56]) + fr.base ([fr + 20]) * 16,
// then invokes JIT entry with (vm, base_ptr, fuel, fr, entry_pc).
align 16
jit_invoke:
    if_abi win64_x64
        // Incoming: rcx=fn_ptr, rdx=vm, r8=fr, r9d=entry_pc
        // Outgoing: rcx=vm, rdx=base_ptr, r8=fuel, r9=fr, [rsp+32]=entry_pc (u64)
        sub rsp, 40
        mov r10, rcx
        mov eax, r9d
        mov [rsp + 32], rax
        mov r9, r8
        mov rcx, rdx
        mov eax, [r9 + 20]
        shl rax, 4
        add rax, [rcx + 56]
        mov rdx, rax
        mov r8, [rcx + 120]
        call r10 // advise:contract jit_entry_cb
        add rsp, 40
        ret
    elseif_arch x86
        // Incoming: rdi=fn_ptr, rsi=vm, rdx=fr, ecx=entry_pc
        // Outgoing: rdi=vm, rsi=base_ptr, rdx=fuel, rcx=fr, r8d=entry_pc
        sub rsp, 8
        mov r10, rdi
        mov r8d, ecx
        mov rcx, rdx
        mov rdi, rsi
        mov eax, [rcx + 20]
        shl rax, 4
        add rax, [rdi + 56]
        mov rsi, rax
        mov rdx, [rdi + 120]
        call r10 // advise:contract jit_entry_cb
        add rsp, 8
        ret
    elseif_arch aarch64
        // Incoming: x0=fn_ptr, x1=vm, x2=fr, w3=entry_pc
        // Outgoing: x0=vm, x1=base_ptr, x2=fuel, x3=fr, w4=entry_pc
        frame save x29, x30, align 16
            mov x9, x0
            mov w4, w3
            mov x3, x2
            mov x0, x1
            ldr w10, [x3, #20]
            ldr x11, [x0, #56]
            add x1, x11, x10, lsl #4
            ldr x2, [x0, #120]
            blr x9 // advise:contract jit_entry_cb
        end
        ret
    end

end
