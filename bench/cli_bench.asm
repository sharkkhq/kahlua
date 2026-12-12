// bench/cli_bench.asm — Standalone Kahlua Benchmark CLI (2 MiB heap, 50M fuel)
// Freestanding Linux ELF64 binary (0 libc, 0 shared libraries).

org 0x400000

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "kahlua/lib.asm" as kahlua

HEAP_BYTES = 2097152    // 2 MiB heap
SRC_CAP    = 262144     // 256 KiB max script on stdin
OUT_CAP    = 65536      // 64 KiB stdout buffer
EVAL_FUEL  = 50000000   // 50M instructions

SYS_MMAP     = 9
SYS_MPROTECT = 10
SYS_MUNMAP   = 11
PROT_RW      = 3        // PROT_READ | PROT_WRITE
PROT_RX      = 5        // PROT_READ | PROT_EXEC
MAP_PRIV_AN  = 0x22     // MAP_PRIVATE | MAP_ANONYMOUS

ehdr:
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// Linux strict-W^X JIT host hooks (x86_64):
//   linux_jit_alloc(rdi=size) -> rax=rw_ptr (or 0)
align 16
linux_jit_alloc:
    mov rsi, rdi            // len = size
    xor edi, edi            // addr = NULL
    mov edx, PROT_RW        // prot = RW
    mov r10d, MAP_PRIV_AN   // flags = MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1              // fd = -1
    xor r9d, r9d            // off = 0
    mov eax, SYS_MMAP
    syscall
    cmp rax, -4096
    jb .ok
    xor eax, eax
.ok:
    ret

//   linux_jit_seal(rdi=ptr, rsi=size) -> rax=rx_ptr (or 0)
align 16
linux_jit_seal:
    push rdi
    mov edx, PROT_RX        // prot = RX (strict W^X!)
    mov eax, SYS_MPROTECT
    syscall
    pop rdi
    test rax, rax
    jz .seal_ok
    xor eax, eax
    ret
.seal_ok:
    mov rax, rdi
    ret

//   linux_jit_free(rdi=ptr, rsi=size) -> rax=0
align 16
linux_jit_free:
    test rdi, rdi
    jz .done
    test rsi, rsi
    jz .done
    mov eax, SYS_MUNMAP
    syscall
.done:
    xor eax, eax
    ret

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

        // Enable opt-in Tier 1 W^X Baseline JIT (strict RW -> RX via mprotect)
        addr @a0, cli_vm
        addr @a1, linux_jit_alloc
        addr @a2, linux_jit_seal
        addr @a3, linux_jit_free
        invoke kahlua.kahlua_set_jit_hooks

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
