// kahlua/jit_rt.asm — Dual-Arch W^X JIT Host Call & Invoke Bridge (Sapphire Contract-Proven)

// hydro: function jit_host_alloc(fn_ptr: u64, size: u64): *u8
// hydro: function jit_host_seal(fn_ptr: u64, ptr: *u8, size: u64): *u8
// hydro: function jit_invoke(fn_ptr: u64, vm: *u8, base_ptr: u64, fuel: u64, fr: *u8, entry_pc: u32): (i64, u64)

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

contract jit_entry_cb
    callback
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract jit_host_alloc
    inputs    abi.arg0, abi.arg1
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
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

region text

align 16
jit_host_alloc:
    do
        let fn @ abi.t0, a0 @ abi.arg0, a1 @ abi.arg1
        frame save abi.lr, align 16
            fn := a0
            a0 := a1
            invoke_ind @fn // advise:contract jit_alloc_cb
        end
        ret
    end

align 16
jit_host_seal:
    do
        let fn @ abi.t0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        frame save abi.lr, align 16
            fn := a0
            a0 := a1
            a1 := a2
            invoke_ind @fn // advise:contract jit_seal_cb
        end
        ret
    end

// jit_invoke(a0=fn_ptr, a1=vm, a2=base_ptr, a3=fuel, a4=fr, a5=entry_pc) -> (r0=status, r1=rem_fuel)
align 16
jit_invoke:
    if_arch x86
        do
            let fn @ abi.t0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
            frame save abi.lr, align 16
                fn := a0
                a0 := a1
                a1 := a2
                a2 := a3
                a3 := a4
                a4 := a5
                invoke_ind @fn // advise:contract jit_entry_cb
            end
            ret
        end
    elseif_arch aarch64
        // AArch64 JIT backend not yet enabled: immediate OSR deopt at entry_pc + 1
        do
            let a3 @ abi.arg3, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1
            r1 := a3
            r0 := a5
            r0 += 1
            ret
        end
    end

end
