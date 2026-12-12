// bench/measure.asm — Zero-overhead freestanding Linux x86_64 process timer & peak RSS measurer.
// Usage: bench_measure <stdin_file_or_-> <stdout_file> <exe> [args...]
// Prints to stderr: "<elapsed_ns> <peak_rss_kib> <exit_code>\n"
// Because this binary is ~4 KiB freestanding with 0 shared libraries, Linux wait4() ru_maxrss
// reflects the child process's true peak RSS with zero parent-RSS inflation.

bits 64
org 0x400000

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

SYS_CLOSE         = 3
SYS_DUP2          = 33
SYS_FORK          = 57
SYS_EXECVE        = 59
SYS_WAIT4         = 61
SYS_CLOCK_GETTIME = 228
SYS_OPENAT        = 257
AT_FDCWD          = -100
CLOCK_MONOTONIC   = 1
O_RDONLY          = 0
O_WRONLY_CREAT    = 0x241   // O_WRONLY | O_CREAT | O_TRUNC

ehdr:
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// print_u64_buf(rdi=val, rsi=dst) -> rax=len
align 16
fmt_u64:
    mov rax, rdi
    mov rcx, 10
    lea r8, [rel tmp_digits + 31]
    xor r9, r9
    test rax, rax
    jnz .loop
    mov byte [rsi], 48
    mov rax, 1
    ret
.loop:
    test rax, rax
    jz .rev
    xor rdx, rdx
    div rcx
    add dl, 48
    mov [r8], dl
    dec r8
    inc r9
    jmp .loop
.rev:
    inc r8
    xor rcx, rcx
.copy:
    cmp rcx, r9
    je .done
    mov al, [r8 + rcx]
    mov [rsi + rcx], al
    inc rcx
    jmp .copy
.done:
    mov rax, r9
    ret

align 16
_start:
    // Stack at entry: [rsp]=argc, [rsp+8]=argv[0], [rsp+16]=argv[1] (stdin_path),
    // [rsp+24]=argv[2] (stdout_path), [rsp+32]=argv[3] (exe), ...
    mov rbx, [rsp]          // argc
    cmp rbx, 4
    jl .bad_args
    lea r12, [rsp + 8]      // argv
    lea r13, [rsp + rbx*8 + 16] // envp

    // t0 = clock_gettime(CLOCK_MONOTONIC)
    mov eax, SYS_CLOCK_GETTIME
    mov rdi, CLOCK_MONOTONIC
    lea rsi, [rel ts0]
    syscall

    // pid = fork()
    mov eax, SYS_FORK
    syscall
    test rax, rax
    js .fork_err
    jz .child

    // Parent: wait4(pid, &status, 0, &rusage)
    mov r14, rax
    mov eax, SYS_WAIT4
    mov rdi, r14
    lea rsi, [rel wstatus]
    xor edx, edx
    lea r10, [rel rusage_buf]
    syscall

    // t1 = clock_gettime(CLOCK_MONOTONIC)
    mov eax, SYS_CLOCK_GETTIME
    mov rdi, CLOCK_MONOTONIC
    lea rsi, [rel ts1]
    syscall

    // elapsed_ns = (ts1.sec - ts0.sec) * 1e9 + (ts1.nsec - ts0.nsec)
    mov rax, [rel ts1]
    sub rax, [rel ts0]
    imul rax, rax, 1000000000
    add rax, [rel ts1 + 8]
    sub rax, [rel ts0 + 8]
    mov r14, rax                    // elapsed_ns
    mov r15, [rel rusage_buf + 32]  // ru_maxrss (KiB)

    // Format "<elapsed_ns> <ru_maxrss> <exit_code>\n" into out_line
    lea rbx, [rel out_line]
    mov rdi, r14
    mov rsi, rbx
    call fmt_u64
    add rbx, rax
    mov byte [rbx], 32
    inc rbx

    mov rdi, r15
    mov rsi, rbx
    call fmt_u64
    add rbx, rax
    mov byte [rbx], 32
    inc rbx

    mov eax, [rel wstatus]
    shr eax, 8
    and eax, 0xFF
    mov rdi, rax
    mov rsi, rbx
    call fmt_u64
    add rbx, rax
    mov byte [rbx], 10
    inc rbx

    // Write summary line to stderr
    lea rsi, [rel out_line]
    mov rdx, rbx
    sub rdx, rsi
    mov rdi, sys.STDERR
    call linux.write_all

    xor rdi, rdi
    call linux.exit

.child:
    // If argv[1] != "-", redirect stdin from argv[1]
    mov rsi, [r12 + 8]
    cmp byte [rsi], 45      // '-'
    jne .open_in
    cmp byte [rsi + 1], 0
    je .setup_out
.open_in:
    mov eax, SYS_OPENAT
    mov rdi, AT_FDCWD
    mov rdx, O_RDONLY
    xor r10d, r10d
    syscall
    test rax, rax
    js .child_err
    mov rdi, rax
    xor esi, esi            // STDIN = 0
    mov eax, SYS_DUP2
    syscall
    mov eax, SYS_CLOSE
    syscall

.setup_out:
    // Redirect stdout to argv[2]
    mov eax, SYS_OPENAT
    mov rdi, AT_FDCWD
    mov rsi, [r12 + 16]
    mov rdx, O_WRONLY_CREAT
    mov r10, 0x1A4          // 0644
    syscall
    test rax, rax
    js .child_err
    mov rdi, rax
    mov esi, 1              // STDOUT = 1
    mov eax, SYS_DUP2
    syscall
    mov esi, 2              // STDERR = 2 (also capture stderr or keep? keep stdout only)
    mov eax, SYS_CLOSE
    syscall

    // execve(argv[3], &argv[3], envp)
    mov eax, SYS_EXECVE
    mov rdi, [r12 + 24]
    lea rsi, [r12 + 24]
    mov rdx, r13
    syscall

.child_err:
    mov rdi, 127
    call linux.exit

.fork_err:
    mov rdi, 126
    call linux.exit

.bad_args:
    mov rdi, 2
    call linux.exit

emit linux.text

align 0x1000
text_end:

region bss, address=text_end
    ts0:        reserve u8[16], align=8
    ts1:        reserve u8[16], align=8
    wstatus:    reserve u8[8],  align=8
    rusage_buf: reserve u8[144], align=8
    tmp_digits: reserve u8[32], align=8
    out_line:   reserve u8[128], align=8
    mem_end:
end
