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

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_len @ abi.s0, s_err @ abi.s1, s_out @ abi.s2, s_buf @ abi.s3, s_cap @ abi.s4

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
