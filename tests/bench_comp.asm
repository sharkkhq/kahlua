// tests/bench_comp.asm — Compile-only RDTSC Benchmark (Untyped vs Tier-1 Typed vs Alias-Heavy)
// Measures isolated kahlua_compile() cycles/run & cycles/byte on sysv_x64.

bits 64
org 0x400000

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "kahlua/lib.asm" as kahlua
import "kahlua/comp.asm" as comp

HEAP_BYTES = 1048576
ITERS      = 500

ehdr:
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// Helper: print decimal u64 in rdi
align 16
print_u64:
    sub rsp, 32
    lea rsi, [rsp + 31]
    mov rax, rdi
    mov rcx, 10
    xor r8, r8
    test rax, rax
    jnz .loop
    mov byte [rsi], 48
    mov r8, 1
    jmp .emit
.loop:
    test rax, rax
    jz .emit
    xor rdx, rdx
    div rcx
    add dl, 48
    dec rsi
    mov [rsi], dl
    inc r8
    jmp .loop
.emit:
    mov rdi, sys.STDOUT
    mov rdx, r8
    call linux.write_all
    add rsp, 32
    ret

// bench_one(rdi=label, rsi=label_len, rdx=src, rcx=src_len)
align 16
bench_one:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdx        // src
    mov r13, rcx        // src_len

    // Print label
    push rsi
    push rdi
    mov rdi, sys.STDOUT
    pop rsi
    pop rdx
    call linux.write_all

    // Init VM once for warmup + timed loop (re-init each iter to keep heap fresh & identical)
    xor r14, r14        // total cycles
    mov r15, ITERS
.iter:
    lea rdi, [rel b_vm]
    lea rsi, [rel b_heap]
    mov rdx, HEAP_BYTES
    call kahlua.kahlua_init

    rdtsc
    shl rdx, 32
    or rax, rdx
    mov rbx, rax

    lea rdi, [rel b_vm]
    mov rsi, r12
    mov rdx, r13
    call comp.kahlua_compile
    test rax, rax
    jz .fail

    rdtsc
    shl rdx, 32
    or rax, rdx
    sub rax, rbx
    add r14, rax

    dec r15
    jnz .iter

    // avg cycles = r14 / ITERS
    mov rax, r14
    xor rdx, rdx
    mov rcx, ITERS
    div rcx
    mov rbx, rax        // avg cycles

    mov rdi, rbx
    call print_u64

    mov rdi, sys.STDOUT
    lea rsi, [rel s_mid]
    mov rdx, s_mid_e - s_mid
    call linux.write_all

    // cycles/byte = avg_cycles / src_len
    mov rax, rbx
    xor rdx, rdx
    div r13
    mov rdi, rax
    call print_u64

    mov rdi, sys.STDOUT
    lea rsi, [rel s_end]
    mov rdx, s_end_e - s_end
    call linux.write_all

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.fail:
    mov rdi, 1
    call linux.exit

align 16
_start:
    lea rdi, [rel lbl_untyped]
    mov rsi, lbl_untyped_e - lbl_untyped
    lea rdx, [rel src_untyped]
    mov rcx, src_untyped_e - src_untyped
    call bench_one

    lea rdi, [rel lbl_typed]
    mov rsi, lbl_typed_e - lbl_typed
    lea rdx, [rel src_typed]
    mov rcx, src_typed_e - src_typed
    call bench_one

    lea rdi, [rel lbl_alias]
    mov rsi, lbl_alias_e - lbl_alias
    lea rdx, [rel src_alias]
    mov rcx, src_alias_e - src_alias
    call bench_one

    xor rdi, rdi
    call linux.exit

emit linux.text
emit kahlua.text
emit kahlua.rodata

lbl_untyped: byte "untyped:    "
lbl_untyped_e:
lbl_typed:   byte "tier1-type: "
lbl_typed_e:
lbl_alias:   byte "alias-type: "
lbl_alias_e:
s_mid:       byte " cycles/compile  ("
s_mid_e:
s_end:       byte " cycles/byte)", 10
s_end_e:

src_untyped:
    byte "local function fib(n) if n < 2 then return n end local a = 0 local b = 1 for i = 2, n do local t = a + b a = b b = t end return b end ", 10
    byte "local function clamp(x, lo, hi) if x < lo then return lo elseif x > hi then return hi else return x end end ", 10
    byte "local function fmt(name, val) return name .. '=' .. tostring(val) end ", 10
    byte "local total = 0 for k = 1, 20 do total = total + clamp(fib(k), 0, 1000) end local s = fmt('sum', total) return s", 10
src_untyped_e:

src_typed:
    byte "local function fib(n: integer): integer if n < 2 then return n end local a: integer = 0 local b: integer = 1 for i: integer = 2, n do local t: integer = a + b a = b b = t end return b end ", 10
    byte "local function clamp(x: integer, lo: integer, hi: integer): integer if x < lo then return lo elseif x > hi then return hi else return x end end ", 10
    byte "local function fmt(name: string, val: integer): string return name .. '=' .. tostring(val) end ", 10
    byte "local total: integer = 0 for k: integer = 1, 20 do total = total + clamp(fib(k), 0, 1000) end local s: string = fmt('sum', total) return s", 10
src_typed_e:

src_alias:
    byte "type Int = integer type Str = string type MaybeStr = Str? type Num = Int | float ", 10
    byte "local function fib(n: Int): Int if n < 2 then return n end local a: Int = 0 local b: Int = 1 for i: Int = 2, n do local t: Int = a + b a = b b = t end return b end ", 10
    byte "local function clamp(x: Int, lo: Int, hi: Int): Int if x < lo then return lo elseif x > hi then return hi else return x end end ", 10
    byte "local function fmt(name: Str, val: Int): Str return name .. '=' .. tostring(val) end ", 10
    byte "local total: Int = 0 for k: Int = 1, 20 do total = total + clamp(fib(k), 0, 1000) end local s: MaybeStr = fmt('sum', total) return s", 10
src_alias_e:

align 0x1000
text_end:

region bss, address=text_end
    b_vm:   reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
    b_heap: reserve u8[HEAP_BYTES], align=16
    mem_end:
end
