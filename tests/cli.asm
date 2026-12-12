// tests/cli.asm — Portable Dual-Arch (sysv_x64 + aapcs64) Kahlua Linux ELF64 CLI Runner
// Reads Lua source from stdin, runs kahlua_eval (1 MiB heap, 2M fuel), writes output to stdout,
// and exits with KAHLUA_ERR_* (0=OK, 1=COMP, 2=RT, 3=FUEL, 4=OOM).

org 0x400000

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "kahlua/lib.asm" as kahlua

HEAP_BYTES = 1048576   // 1 MiB (matches Ruby Milotic / lua.exe)
SRC_CAP    = 262144    // 256 KiB max script on stdin
OUT_CAP    = 65536     // 64 KiB stdout buffer
EVAL_FUEL  = 2000000   // 2M instructions

ehdr:
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// Dual-arch strict-W^X JIT host hooks (Linux sysv_x64 + aapcs64):
//   linux_jit_alloc(a0=size) -> r0=rw_ptr (or 0)
align 16
linux_jit_alloc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0
        a1 := a0
        a0 = 0
        a2 = sys.PROT_READ | sys.PROT_WRITE
        a3 = sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
        a4 = -1
        a5 = 0
        sys_trap sys.SYS_MMAP
        t0 = -4095
        if r0 >=u t0 then
            r0 = 0
        end
        ret
    end

//   linux_jit_seal(a0=ptr, a1=size) -> r0=rx_ptr (or 0)
align 16
linux_jit_seal:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        t0 := a0
        t1 := a1
        a2 = sys.PROT_READ | sys.PROT_EXEC
        sys_trap sys.SYS_MPROTECT
        if r0 ~= 0 then
            r0 = 0
            ret
        end
        if_arch x86
        elseif_arch aarch64
            // Clean D-cache to PoU and invalidate I-cache for [ptr, ptr + size)
            add x11, @t0, @t1
            mov x12, @t0
        .dc_loop:
            cmp x12, x11
            b.hs .dc_done
            dc cvau, x12
            add x12, x12, #64
            b .dc_loop
        .dc_done:
            dsb ish
            mov x12, @t0
        .ic_loop:
            cmp x12, x11
            b.hs .ic_done
            ic ivau, x12
            add x12, x12, #64
            b .ic_loop
        .ic_done:
            dsb ish
            isb
        end
        r0 := t0
        ret
    end

//   linux_jit_free(a0=ptr, a1=size) -> r0=0
align 16
linux_jit_free:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        if a0 ~= 0 then
            if a1 ~= 0 then
                sys_trap sys.SYS_MUNMAP
            end
        end
        r0 = 0
        ret
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_len @ abi.s0, s_err @ abi.s1, s_out @ abi.s2, s_buf @ abi.s3, s_cap @ abi.s4

        // Check argv[1] for "--jit" flag (Linux initial SP: [sp]=argc, [sp+8]=argv[0], [sp+16]=argv[1])
        s_err = 0
        if_arch x86
            mov @a0, [rsp]
        elseif_arch aarch64
            ldr @a0, [sp]
        end
        if a0 >=u 2 then
            if_arch x86
                mov @a1, [rsp + 16]
            elseif_arch aarch64
                ldr @a1, [sp, #16]
            end
            if a1 ~= 0 then
                a2 = mem8[a1 + 0]
                a3 = mem8[a1 + 1]
                a4 = mem8[a1 + 2]
                if a2 == 45 then            // '-'
                    if a3 == 45 then        // '-'
                        if a4 == 106 then   // 'j' ("--jit")
                            s_err = 1
                        end
                    end
                end
            end
        end

        // Read all of stdin into cli_src
        s_len = 0
        movi @s_cap, SRC_CAP
        addr @s_buf, cli_src
        while s_len <u s_cap do
            a0 = sys.STDIN
            a1 = s_buf
            a1 += s_len
            a2 = s_cap
            a2 -= s_len
            invoke linux.read
            if r0 <=s 0 then
                break
            end
            s_len += r0
        end

        // Initialize Kahlua VM
        addr @a0, cli_vm
        addr @a1, cli_heap
        movi @a2, HEAP_BYTES
        invoke kahlua.kahlua_init
        if r0 ~= 0 then
            a0 = 99
            invoke linux.exit
        end

        // Optional strict-W^X Tier 1 JIT mode when invoked with --jit
        if s_err ~= 0 then
            addr @a0, cli_vm
            addr @a1, linux_jit_alloc
            addr @a2, linux_jit_seal
            addr @a3, linux_jit_free
            invoke kahlua.kahlua_set_jit_hooks
        end

        // Evaluate script
        addr @a0, cli_vm
        addr @a1, cli_src
        a2 := s_len
        movi @a3, EVAL_FUEL
        addr @a4, cli_out
        movi @a5, OUT_CAP
        invoke kahlua.kahlua_eval
        s_out := r0
        s_err := r1

        // Write captured output to stdout
        if s_out >u 0 then
            a0 = sys.STDOUT
            addr @a1, cli_out
            a2 := s_out
            invoke linux.write_all
        end

        // Exit with KAHLUA_ERR_* code
        a0 := s_err
        invoke linux.exit
    end

emit linux.text
emit kahlua.text
emit kahlua.rodata

align 0x1000
text_end:

region bss, address=text_end
    cli_vm:   reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
    cli_heap: reserve u8[HEAP_BYTES], align=16
    cli_src:  reserve u8[SRC_CAP], align=16
    cli_out:  reserve u8[OUT_CAP], align=16
    mem_end:
end
