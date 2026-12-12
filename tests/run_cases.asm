// tests/run_cases.asm — Portable Native Non-Python Test Case Runner (sysv_x64, aapcs64, darwin_a64)
// Usage: run_cases <cases_dir> <cmd> [cmd_args...]
// Discovers *.lua in <cases_dir>, sorts lexicographically, parses header directives,
// spawns [resolved_cmd, cmd_args..., <case_path>] via osproc.spawn_capture, verifies exit/stdout/err-msg.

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
import "std/os/fs.asm" as osfs
import "std/os/proc.asm" as osproc

MAX_CASES    = 256
PATH_STRIDE  = 512
WALK_SCRATCH = 16384
SRC_CAP      = 262144
OUT_CAP      = 65536
ERRMSG_CAP   = 1024
XFAIL_CAP    = 256
MAX_ARGV     = 64

ehdr:
if_abi darwin_a64
    emit mo_exe.hdr_minimal_bss(entry=_start, base=ehdr, text_end=text_end, file_end=file_end, bss_size=bss_end - bss_start)
else
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)
end

// ---- Contracts ----

contract write_str
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract cstr_len
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract write_cstr
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract write_i64
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract cstr_cmp
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract mem_has_prefix
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract mem_contains
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract parse_i64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract parse_directives
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract run_one_case
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract runner_main
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

// ---- Entry Point ----

align 16
_start:
if_abi darwin_a64
    bl runner_main
    mov x16, dsys.SYS_EXIT
    svc 0x80
    brk 0
elseif_arch aarch64
    ldr x0, [sp]
    add x1, sp, #8
    add x2, x0, #1
    lsl x2, x2, #3
    add x2, x1, x2
    bl runner_main
    mov x8, lsys.SYS_EXIT_GROUP
    svc 0
    brk 0
else
    mov rdi, [rsp]
    lea rsi, [rsp + 8]
    lea rdx, [rsi + rdi * 8 + 8]
    and rsp, -16
    call runner_main
    mov rdi, rax
    mov eax, lsys.SYS_EXIT_GROUP
    syscall
    ud2
end

// ---- Small Portable Helpers ----

// write_str(arg0=fd, arg1=ptr, arg2=len)
align 16
write_str:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        frame save abi.lr, align 16
            if a2 >u 0 then
                invoke osio.write_all
            end
        end
        ret
    end

// cstr_len(arg0=s) -> ret0=len
align 16
cstr_len:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        t0 = 0
        t1 = mem8[a0 + t0]
        while t1 ~= 0 do
            t0 += 1
            t1 = mem8[a0 + t0]
        end
        r0 := t0
        ret
    end

// write_cstr(arg0=fd, arg1=s)
align 16
write_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_fd @ abi.s0, s_s @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_fd := a0
            s_s  := a1
            a0 := s_s
            invoke cstr_len
            if r0 >u 0 then
                a2 := r0
                a0 := s_fd
                a1 := s_s
                invoke osio.write_all
            end
        end
        ret
    end

// write_i64(arg0=fd, arg1=val)
align 16
write_i64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        let s_fd @ abi.s0, s_v @ abi.s1, s_neg @ abi.s2, s_pos @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(buf: u8[32]), align 16
            s_fd := a0
            s_v  := a1
            s_neg = 0
            if s_v <s 0 then
                s_neg = 1
                t0 = 0
                t0 -= s_v
                s_v := t0
            end
            s_pos = 31
            if s_v == 0 then
                addr_stack @t1, frame.buf
                t0 = 48
                mem8[t1 + s_pos] = t0
                s_pos -= 1
            else
                while s_v >u 0 do
                    // q = s_v / 10, rem = s_v % 10 via binary long division
                    a0 = 0              // q
                    a1 = 0              // rem
                    a3 := s_v           // MSB-first bit shifter
                    a2 = 64
                    while a2 >u 0 do
                        a1 <<= 1
                        if a3 <s 0 then
                            a1 |= 1
                        end
                        a3 <<= 1
                        a0 <<= 1
                        if a1 >=u 10 then
                            a1 -= 10
                            a0 |= 1
                        end
                        a2 -= 1
                    end
                    a1 += 48
                    addr_stack @t1, frame.buf
                    mem8[t1 + s_pos] = a1
                    s_pos -= 1
                    s_v := a0
                end
            end
            if s_neg ~= 0 then
                addr_stack @t1, frame.buf
                t0 = 45
                mem8[t1 + s_pos] = t0
                s_pos -= 1
            end
            s_pos += 1
            a0 := s_fd
            addr_stack @a1, frame.buf
            a1 += s_pos
            a2 = 32
            a2 -= s_pos
            invoke osio.write_all
        end
        ret
    end

// cstr_cmp(arg0=a, arg1=b) -> ret0 (<0, 0, >0)
align 16
cstr_cmp:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, a2 @ abi.arg2
        a2 = 0
        t0 = mem8[a0 + a2]
        t1 = mem8[a1 + a2]
        while t0 ~= 0 do
            if t0 ~= t1 then
                break
            end
            a2 += 1
            t0 = mem8[a0 + a2]
            t1 = mem8[a1 + a2]
        end
        t0 -= t1
        r0 := t0
        ret
    end

// mem_has_prefix(arg0=buf, arg1=len, arg2=pfx, arg3=pfx_len) -> ret0 (1 or 0)
align 16
mem_has_prefix:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, a4 @ abi.arg4, a5 @ abi.arg5
        a5 = 0
        if a1 >=u a3 then
            a5 = 1
            a4 = 0
            while a4 <u a3 do
                t0 = mem8[a0 + a4]
                t1 = mem8[a2 + a4]
                if t0 ~= t1 then
                    a5 = 0
                    break
                end
                a4 += 1
            end
        end
        r0 := a5
        ret
    end

// mem_contains(arg0=hay, arg1=hlen, arg2=ndl, arg3=nlen) -> ret0 (1 or 0)
align 16
mem_contains:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_i @ abi.s0, s_lim @ abi.s1, s_j @ abi.s2, s_found @ abi.s3
        frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_found = 0
            if a3 == 0 then
                s_found = 1
            elseif a1 >=u a3 then
                s_lim := a1
                s_lim -= a3
                s_i = 0
                while s_i <=u s_lim do
                    s_j = 0
                    s_found = 1
                    while s_j <u a3 do
                        t0 := s_i
                        t0 += s_j
                        t0 = mem8[a0 + t0]
                        t1 = mem8[a2 + s_j]
                        if t0 ~= t1 then
                            s_found = 0
                            break
                        end
                        s_j += 1
                    end
                    if s_found ~= 0 then
                        break
                    end
                    s_i += 1
                end
            end
            r0 := s_found
        end
        ret
    end

// parse_i64(arg0=ptr, arg1=len) -> ret0=value
align 16
parse_i64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        a2 = 0          // idx
        a3 = 0          // acc
        a4 = 0          // neg
        if a2 <u a1 then
            t0 = mem8[a0 + a2]
            if t0 == 45 then
                a4 = 1
                a2 += 1
            elseif t0 == 43 then
                a2 += 1
            end
        end
        while a2 <u a1 do
            t0 = mem8[a0 + a2]
            if t0 <u 48 then
                break
            end
            if t0 >u 57 then
                break
            end
            t0 -= 48
            t1 = 10
            a3 *= t1
            a3 += t0
            a2 += 1
        end
        if a4 ~= 0 then
            t0 = 0
            t0 -= a3
            a3 := t0
        end
        r0 := a3
        ret
    end

// ---- Directive Parser ----

// parse_directives(arg0=src_ptr, arg1=src_len)
// Populates BSS fields: d_exp_out_len, exp_out_buf, d_has_exp_stdout, d_exp_exit,
// d_err_msg_len, exp_err_msg_buf, d_has_xfail, d_xfail_len, xfail_buf
align 16
parse_directives:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_src @ abi.s0, s_len @ abi.s1, s_pos @ abi.s2, s_ls @ abi.s3, s_le @ abi.s4, s_inblk @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_src   := a0
            s_len   := a1
            s_pos    = 0
            s_inblk  = 0

            // Reset directive state in BSS
            t0 = 0
            addr @t1, d_exp_out_len
            mem64[t1] = t0
            addr @t1, d_has_exp_stdout
            mem64[t1] = t0
            addr @t1, d_exp_exit
            mem64[t1] = t0
            addr @t1, d_err_msg_len
            mem64[t1] = t0
            addr @t1, d_has_xfail
            mem64[t1] = t0
            addr @t1, d_xfail_len
            mem64[t1] = t0

            while s_pos <u s_len do
                s_ls := s_pos
                while s_pos <u s_len do
                    t0 = mem8[s_src + s_pos]
                    if t0 == 10 then
                        break
                    end
                    s_pos += 1
                end
                s_le := s_pos
                if s_pos <u s_len then
                    s_pos += 1
                end
                // Strip trailing '\r'
                if s_le >u s_ls then
                    t0 := s_le
                    t0 -= 1
                    t1 = mem8[s_src + t0]
                    if t1 == 13 then
                        s_le := t0
                    end
                end

                // Check if inside `-- expect-stdout:` block
                if s_inblk ~= 0 then
                    t0 := s_le
                    t0 -= s_ls
                    a0 = 0
                    if t0 >=u 3 then
                        t1 = mem8[s_src + s_ls]
                        if t1 == 45 then
                            a1 := s_ls
                            a1 += 1
                            t1 = mem8[s_src + a1]
                            if t1 == 45 then
                                a1 := s_ls
                                a1 += 2
                                t1 = mem8[s_src + a1]
                                if t1 == 32 then
                                    a0 = 1
                                end
                            end
                        end
                    end
                    if a0 ~= 0 then
                        // Append line[3..len) + '\n' to exp_out_buf
                        addr @a0, d_exp_out_len
                        a1 = mem64[a0]
                        addr @a2, exp_out_buf
                        a3 := s_ls
                        a3 += 3
                        movi @t1, OUT_CAP - 1
                        while a3 <u s_le do
                            if a1 <u t1 then
                                t0 = mem8[s_src + a3]
                                mem8[a2 + a1] = t0
                                a1 += 1
                            end
                            a3 += 1
                        end
                        if a1 <u t1 then
                            t0 = 10
                            mem8[a2 + a1] = t0
                            a1 += 1
                        end
                        mem64[a0] = a1
                        continue
                    end
                    s_inblk = 0
                end

                // Empty line -> continue
                if s_le == s_ls then
                    continue
                end

                // Non-empty line must start with "--", otherwise stop scanning directives
                t0 := s_le
                t0 -= s_ls
                if t0 <u 2 then
                    break
                end
                t0 = mem8[s_src + s_ls]
                if t0 ~= 45 then
                    break
                end
                t1 := s_ls
                t1 += 1
                t0 = mem8[s_src + t1]
                if t0 ~= 45 then
                    break
                end

                // Skip "--" and leading spaces/tabs -> s_ls points to body start
                s_ls += 2
                while s_ls <u s_le do
                    t0 = mem8[s_src + s_ls]
                    if t0 == 32 then
                        s_ls += 1
                    elseif t0 == 9 then
                        s_ls += 1
                    else
                        break
                    end
                end

                // 1. "expect:" (len 7)
                a0 := s_src
                a0 += s_ls
                a1 := s_le
                a1 -= s_ls
                addr @a2, kw_expect
                a3 = 7
                invoke mem_has_prefix
                if r0 ~= 0 then
                    addr @t0, d_has_exp_stdout
                    t1 = 1
                    mem64[t0] = t1
                    s_ls += 7
                    while s_ls <u s_le do
                        t0 = mem8[s_src + s_ls]
                        if t0 == 32 then
                            s_ls += 1
                        else
                            break
                        end
                    end
                    addr @a0, d_exp_out_len
                    a1 = mem64[a0]
                    addr @a2, exp_out_buf
                    a3 := s_ls
                    movi @t1, OUT_CAP - 1
                    while a3 <u s_le do
                        if a1 <u t1 then
                            t0 = mem8[s_src + a3]
                            mem8[a2 + a1] = t0
                            a1 += 1
                        end
                        a3 += 1
                    end
                    if a1 <u t1 then
                        t0 = 10
                        mem8[a2 + a1] = t0
                        a1 += 1
                    end
                    mem64[a0] = a1
                    continue
                end

                // 2. "expect-stdout:" (len 14)
                a0 := s_src
                a0 += s_ls
                a1 := s_le
                a1 -= s_ls
                addr @a2, kw_expect_stdout
                a3 = 14
                invoke mem_has_prefix
                if r0 ~= 0 then
                    addr @t0, d_has_exp_stdout
                    t1 = 1
                    mem64[t0] = t1
                    s_inblk = 1
                    continue
                end

                // 3. "expect-err:" (len 11)
                a0 := s_src
                a0 += s_ls
                a1 := s_le
                a1 -= s_ls
                addr @a2, kw_expect_err
                a3 = 11
                invoke mem_has_prefix
                if r0 ~= 0 then
                    s_ls += 11
                    while s_ls <u s_le do
                        t0 = mem8[s_src + s_ls]
                        if t0 == 32 then
                            s_ls += 1
                        elseif t0 == 9 then
                            s_ls += 1
                        else
                            break
                        end
                    end
                    while s_le >u s_ls do
                        t0 := s_le
                        t0 -= 1
                        t1 = mem8[s_src + t0]
                        if t1 == 32 then
                            s_le := t0
                        elseif t1 == 9 then
                            s_le := t0
                        else
                            break
                        end
                    end
                    a0 := s_src
                    a0 += s_ls
                    a1 := s_le
                    a1 -= s_ls
                    addr @a2, tok_comp
                    a3 = 4
                    invoke mem_has_prefix
                    if r0 ~= 0 then
                        t0 = 1
                    else
                        a0 := s_src
                        a0 += s_ls
                        a1 := s_le
                        a1 -= s_ls
                        addr @a2, tok_rt
                        a3 = 2
                        invoke mem_has_prefix
                        if r0 ~= 0 then
                            t0 = 2
                        else
                            a0 := s_src
                            a0 += s_ls
                            a1 := s_le
                            a1 -= s_ls
                            addr @a2, tok_fuel
                            a3 = 4
                            invoke mem_has_prefix
                            if r0 ~= 0 then
                                t0 = 3
                            else
                                a0 := s_src
                                a0 += s_ls
                                a1 := s_le
                                a1 -= s_ls
                                addr @a2, tok_oom
                                a3 = 3
                                invoke mem_has_prefix
                                if r0 ~= 0 then
                                    t0 = 4
                                else
                                    a0 := s_src
                                    a0 += s_ls
                                    a1 := s_le
                                    a1 -= s_ls
                                    addr @a2, tok_ok
                                    a3 = 2
                                    invoke mem_has_prefix
                                    if r0 ~= 0 then
                                        t0 = 0
                                    else
                                        a0 := s_src
                                        a0 += s_ls
                                        a1 := s_le
                                        a1 -= s_ls
                                        invoke parse_i64
                                        t0 := r0
                                    end
                                end
                            end
                        end
                    end
                    addr @t1, d_exp_exit
                    mem64[t1] = t0
                    continue
                end

                // 4. "expect-exit:" (len 12)
                a0 := s_src
                a0 += s_ls
                a1 := s_le
                a1 -= s_ls
                addr @a2, kw_expect_exit
                a3 = 12
                invoke mem_has_prefix
                if r0 ~= 0 then
                    s_ls += 12
                    while s_ls <u s_le do
                        t0 = mem8[s_src + s_ls]
                        if t0 == 32 then
                            s_ls += 1
                        elseif t0 == 9 then
                            s_ls += 1
                        else
                            break
                        end
                    end
                    a0 := s_src
                    a0 += s_ls
                    a1 := s_le
                    a1 -= s_ls
                    invoke parse_i64
                    addr @t1, d_exp_exit
                    mem64[t1] = r0
                    continue
                end

                // 5. "expect-err-msg:" (len 15)
                a0 := s_src
                a0 += s_ls
                a1 := s_le
                a1 -= s_ls
                addr @a2, kw_expect_err_msg
                a3 = 15
                invoke mem_has_prefix
                if r0 ~= 0 then
                    s_ls += 15
                    while s_ls <u s_le do
                        t0 = mem8[s_src + s_ls]
                        if t0 == 32 then
                            s_ls += 1
                        elseif t0 == 9 then
                            s_ls += 1
                        else
                            break
                        end
                    end
                    while s_le >u s_ls do
                        t0 := s_le
                        t0 -= 1
                        t1 = mem8[s_src + t0]
                        if t1 == 32 then
                            s_le := t0
                        elseif t1 == 9 then
                            s_le := t0
                        else
                            break
                        end
                    end
                    a1 = 0
                    addr @a2, exp_err_msg_buf
                    a3 := s_ls
                    movi @t1, ERRMSG_CAP - 1
                    while a3 <u s_le do
                        if a1 <u t1 then
                            t0 = mem8[s_src + a3]
                            mem8[a2 + a1] = t0
                            a1 += 1
                        end
                        a3 += 1
                    end
                    addr @a0, d_err_msg_len
                    mem64[a0] = a1
                    continue
                end

                // 6. "xfail:" (len 6)
                a0 := s_src
                a0 += s_ls
                a1 := s_le
                a1 -= s_ls
                addr @a2, kw_xfail
                a3 = 6
                invoke mem_has_prefix
                if r0 ~= 0 then
                    addr @t0, d_has_xfail
                    t1 = 1
                    mem64[t0] = t1
                    s_ls += 6
                    while s_ls <u s_le do
                        t0 = mem8[s_src + s_ls]
                        if t0 == 32 then
                            s_ls += 1
                        elseif t0 == 9 then
                            s_ls += 1
                        else
                            break
                        end
                    end
                    a1 = 0
                    addr @a2, xfail_buf
                    a3 := s_ls
                    movi @t1, XFAIL_CAP - 1
                    while a3 <u s_le do
                        if a1 <u t1 then
                            t0 = mem8[s_src + a3]
                            mem8[a2 + a1] = t0
                            a1 += 1
                        end
                        a3 += 1
                    end
                    addr @a0, d_xfail_len
                    mem64[a0] = a1
                    continue
                end
            end
        end
        ret
    end

// ---- Single Case Executor ----

// run_one_case(arg0=resolved_cmd, arg1=orig_argc, arg2=orig_argv, arg3=envp, arg4=case_path) -> ret0 (1=pass/xfail, 0=fail)
align 16
run_one_case:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_cmd @ abi.s0, s_path @ abi.s1, s_envp @ abi.s2, s_outlen @ abi.s3, s_exit @ abi.s4, s_ok @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(wstat: i32, fail_kind: u64, base_name: u64), align 16
            s_cmd  := a0
            s_envp := a3
            s_path := a4

            // Build child_argv = [resolved_cmd, orig_argv[3..orig_argc-1], case_path, NULL]
            addr @t0, child_argv
            mem64[t0 + 0] = s_cmd
            a3 = 1              // dst idx
            a4 = 3              // src idx in orig_argv
            while a4 <u a1 do
                if a3 >=u MAX_ARGV - 2 then
                    break
                end
                t1 := a4
                t1 <<= 3
                a5 = mem64[a2 + t1]
                t1 := a3
                t1 <<= 3
                mem64[t0 + t1] = a5
                a3 += 1
                a4 += 1
            end
            t1 := a3
            t1 <<= 3
            mem64[t0 + t1] = s_path
            a3 += 1
            t1 := a3
            t1 <<= 3
            a5 = 0
            mem64[t0 + t1] = a5

            // Compute basename(case_path)
            a0 := s_path
            a1 := s_path
            t0 = mem8[a0]
            while t0 ~= 0 do
                if t0 == 47 then
                    a1 := a0
                    a1 += 1
                end
                a0 += 1
                t0 = mem8[a0]
            end
            mem64[stack + frame.base_name] = a1

            // Read case file and parse header directives
            a0 := s_path
            addr @a1, src_buf
            movi @a2, SRC_CAP
            invoke osfs.read_file_buf
            s_ok = 1
            t0 = 0
            mem64[stack + frame.fail_kind] = t0
            s_outlen = 0
            s_exit   = 0

            if r0 <s 0 then
                s_ok = 0
                t0 = 4          // read error
                mem64[stack + frame.fail_kind] = t0
            else
                a1 := r0
                addr @a0, src_buf
                invoke parse_directives

                // Spawn child & capture stdout
                t0 = 0
                mem32[stack + frame.wstat] = t0:32
                a0 := s_cmd
                addr @a1, child_argv
                a2 := s_envp
                addr @a3, act_out_buf
                movi @a4, OUT_CAP
                addr_stack @a5, frame.wstat
                invoke osproc.spawn_capture
                if r0 <s 0 then
                    s_ok = 0
                    t0 = 5      // spawn error
                    mem64[stack + frame.fail_kind] = t0
                else
                    s_outlen := r0
                    // Decode wstatus: (w & 0x7f) == 0 ? ((w >> 8) & 0xff) : -(w & 0x7f)
                    t0 = 0
                    t0:32 = mem32[stack + frame.wstat]
                    t1 := t0
                    t1 &= 0x7f
                    if t1 == 0 then
                        t0 >>= 8
                        t0 &= 0xff
                        s_exit := t0
                    else
                        t0 = 0
                        t0 -= t1
                        s_exit := t0
                    end

                    // Verify exit code
                    addr @t0, d_exp_exit
                    t1 = mem64[t0]
                    if s_exit ~= t1 then
                        s_ok = 0
                        t0 = 1  // exit mismatch
                        mem64[stack + frame.fail_kind] = t0
                    else
                        // Verify stdout if exp_exit == 0 and has_exp_stdout ~= 0
                        if t1 == 0 then
                            addr @t0, d_has_exp_stdout
                            a0 = mem64[t0]
                            if a0 ~= 0 then
                                addr @t0, d_exp_out_len
                                a1 = mem64[t0]
                                if s_outlen ~= a1 then
                                    s_ok = 0
                                    t0 = 2  // stdout mismatch
                                    mem64[stack + frame.fail_kind] = t0
                                else
                                    addr @a2, act_out_buf
                                    addr @a3, exp_out_buf
                                    a4 = 0
                                    while a4 <u a1 do
                                        t0 = mem8[a2 + a4]
                                        t1 = mem8[a3 + a4]
                                        if t0 ~= t1 then
                                            s_ok = 0
                                            t0 = 2
                                            mem64[stack + frame.fail_kind] = t0
                                            break
                                        end
                                        a4 += 1
                                    end
                                end
                            end
                        end

                        // Verify expect-err-msg substring if specified
                        if s_ok ~= 0 then
                            addr @t0, d_err_msg_len
                            a3 = mem64[t0]
                            if a3 >u 0 then
                                addr @a0, act_out_buf
                                a1 := s_outlen
                                addr @a2, exp_err_msg_buf
                                invoke mem_contains
                                if r0 == 0 then
                                    s_ok = 0
                                    t0 = 3  // missing err substring
                                    mem64[stack + frame.fail_kind] = t0
                                end
                            end
                        end
                    end
                end
            end

            // Print result & compute return value (1=pass/xfail, 0=fail)
            addr @t0, d_has_xfail
            t1 = mem64[t0]
            if t1 ~= 0 then
                if s_ok ~= 0 then
                    a0 = osio.STDOUT_FD
                    addr @a1, s_xpass
                    a2 = 8
                    invoke write_str
                    a0 = osio.STDOUT_FD
                    a1 = mem64[stack + frame.base_name]
                    invoke write_cstr
                    a0 = osio.STDOUT_FD
                    addr @a1, s_nl
                    a2 = 1
                    invoke write_str
                    s_ok = 0
                else
                    a0 = osio.STDOUT_FD
                    addr @a1, s_xfail
                    a2 = 8
                    invoke write_str
                    a0 = osio.STDOUT_FD
                    a1 = mem64[stack + frame.base_name]
                    invoke write_cstr
                    a0 = osio.STDOUT_FD
                    addr @a1, s_nl
                    a2 = 1
                    invoke write_str
                    s_ok = 1
                end
            else
                if s_ok ~= 0 then
                    a0 = osio.STDOUT_FD
                    addr @a1, s_pass
                    a2 = 8
                    invoke write_str
                    a0 = osio.STDOUT_FD
                    a1 = mem64[stack + frame.base_name]
                    invoke write_cstr
                    a0 = osio.STDOUT_FD
                    addr @a1, s_nl
                    a2 = 1
                    invoke write_str
                    s_ok = 1
                else
                    a0 = osio.STDOUT_FD
                    addr @a1, s_fail
                    a2 = 8
                    invoke write_str
                    a0 = osio.STDOUT_FD
                    a1 = mem64[stack + frame.base_name]
                    invoke write_cstr
                    a0 = osio.STDOUT_FD
                    addr @a1, s_colon
                    a2 = 2
                    invoke write_str

                    t0 = mem64[stack + frame.fail_kind]
                    if t0 == 1 then
                        a0 = osio.STDOUT_FD
                        addr @a1, s_err_exit
                        a2 = 5
                        invoke write_str
                        a0 = osio.STDOUT_FD
                        a1 := s_exit
                        invoke write_i64
                        a0 = osio.STDOUT_FD
                        addr @a1, s_err_exp
                        a2 = 11
                        invoke write_str
                        a0 = osio.STDOUT_FD
                        addr @t1, d_exp_exit
                        a1 = mem64[t1]
                        invoke write_i64
                        a0 = osio.STDOUT_FD
                        addr @a1, s_rparen
                        a2 = 1
                        invoke write_str
                    elseif t0 == 2 then
                        a0 = osio.STDOUT_FD
                        addr @a1, s_err_stdout
                        a2 = 15
                        invoke write_str
                    elseif t0 == 3 then
                        a0 = osio.STDOUT_FD
                        addr @a1, s_err_substr
                        a2 = 23
                        invoke write_str
                    elseif t0 == 4 then
                        a0 = osio.STDOUT_FD
                        addr @a1, s_err_read
                        a2 = 10
                        invoke write_str
                    else
                        a0 = osio.STDOUT_FD
                        addr @a1, s_err_spawn
                        a2 = 11
                        invoke write_str
                    end

                    a0 = osio.STDOUT_FD
                    addr @a1, s_nl
                    a2 = 1
                    invoke write_str
                    s_ok = 0
                end
            end
            r0 := s_ok
        end
        ret
    end

// ---- Main Runner ----

// runner_main(arg0=argc, arg1=argv, arg2=envp) -> ret0=exit_code
align 16
runner_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_argc @ abi.s0, s_argv @ abi.s1, s_envp @ abi.s2, s_cmd @ abi.s3, s_ncases @ abi.s4, s_i @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(n_pass: u64, n_fail: u64, ret_code: u64), align 16
            s_argc := a0
            s_argv := a1
            s_envp := a2
            t0 = 0
            mem64[stack + frame.n_pass]   = t0
            mem64[stack + frame.n_fail]   = t0
            t0 = 2
            mem64[stack + frame.ret_code] = t0

            if s_argc <u 3 then
                a0 = osio.STDERR_FD
                addr @a1, s_usage
                movi @a2, s_usage_e - s_usage
                invoke write_str
            else
                // Resolve cmd (argv[2]): if no '/', search PATH via osproc.find_on_path
                s_cmd = mem64[s_argv + 16]
                a0 := s_cmd
                a1 = 0              // has_slash
                t0 = mem8[a0]
                while t0 ~= 0 do
                    if t0 == 47 then
                        a1 = 1
                        break
                    end
                    a0 += 1
                    t0 = mem8[a0]
                end
                if a1 == 0 then
                    a0 := s_cmd
                    a1 := s_envp
                    addr @a2, resolved_cmd_buf
                    movi @a3, 1024
                    invoke osproc.find_on_path
                    if r0 == 0 then
                        a0 = osio.STDERR_FD
                        addr @a1, s_not_found
                        movi @a2, s_not_found_e - s_not_found
                        invoke write_str
                        a0 = osio.STDERR_FD
                        a1 := s_cmd
                        invoke write_cstr
                        a0 = osio.STDERR_FD
                        addr @a1, s_nl
                        a2 = 1
                        invoke write_str
                        s_cmd = 0
                    else
                        addr @s_cmd, resolved_cmd_buf
                    end
                end

                if s_cmd ~= 0 then
                    // Walk <cases_dir> (argv[1]) with max_depth = 1
                    addr @a0, dir_walker
                    a1 = mem64[s_argv + 8]
                    addr @a2, walk_scratch_buf
                    movi @a3, WALK_SCRATCH
                    a4 = 1
                    invoke osfs.dir_walk_init
                    if r0 <s 0 then
                        a0 = osio.STDERR_FD
                        addr @a1, s_dir_err
                        movi @a2, s_dir_err_e - s_dir_err
                        invoke write_str
                    else
                        s_ncases = 0
                        while s_ncases <u MAX_CASES do
                            addr @a0, dir_walker
                            addr @a1, dir_entry
                            invoke osfs.dir_walk_next
                            if r0 <=s 0 then
                                break
                            end
                            addr @a0, dir_entry
                            a1 = mem64[a0 + osfs.DirWalkEntry.path_ptr]
                            a2 = 0
                            a2:32 = mem32[a0 + osfs.DirWalkEntry.path_len]
                            // Check ends with ".lua"
                            if a2 >=u 4 then
                                a3 := a2
                                a3 -= 4
                                t0 = mem8[a1 + a3]
                                if t0 == 46 then
                                    a3 += 1
                                    t0 = mem8[a1 + a3]
                                    if t0 == 108 then
                                        a3 += 1
                                        t0 = mem8[a1 + a3]
                                        if t0 == 117 then
                                            a3 += 1
                                            t0 = mem8[a1 + a3]
                                            if t0 == 97 then
                                                // Copy NUL-terminated path into case_paths[s_ncases * PATH_STRIDE]
                                                if a2 <u PATH_STRIDE - 1 then
                                                    t0 := s_ncases
                                                    t0 <<= 9        // * 512
                                                    addr @a3, case_paths
                                                    a3 += t0
                                                    a4 = 0
                                                    while a4 <u a2 do
                                                        t1 = mem8[a1 + a4]
                                                        mem8[a3 + a4] = t1
                                                        a4 += 1
                                                    end
                                                    t1 = 0
                                                    mem8[a3 + a2] = t1
                                                    addr @a4, case_ptrs
                                                    t0 := s_ncases
                                                    t0 <<= 3
                                                    mem64[a4 + t0] = a3
                                                    s_ncases += 1
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        addr @a0, dir_walker
                        invoke osfs.dir_walk_close

                        if s_ncases == 0 then
                            a0 = osio.STDERR_FD
                            addr @a1, s_no_cases
                            movi @a2, s_no_cases_e - s_no_cases
                            invoke write_str
                        else
                            // Lexicographic insertion sort on case_ptrs[0..s_ncases-1]
                            s_i = 1
                            while s_i <u s_ncases do
                                a4 := s_i
                                while a4 >u 0 do
                                    addr @a3, case_ptrs
                                    t0 := a4
                                    t0 -= 1
                                    t0 <<= 3
                                    t1 := a4
                                    t1 <<= 3
                                    a0 = mem64[a3 + t0]
                                    a1 = mem64[a3 + t1]
                                    // save a4 in stack? No, use a loop with s_i and call cstr_cmp after saving!
                                    // Wait: cstr_cmp clobbers a0..a5, so let's keep inner index in stack or inline compare!
                                    // Inline compare a0 vs a1 (zero calls, super fast!):
                                    a2 = 0
                                    t0 = mem8[a0 + a2]
                                    t1 = mem8[a1 + a2]
                                    while t0 ~= 0 do
                                        if t0 ~= t1 then
                                            break
                                        end
                                        a2 += 1
                                        t0 = mem8[a0 + a2]
                                        t1 = mem8[a1 + a2]
                                    end
                                    if t0 >u t1 then
                                        t0 := a4
                                        t0 -= 1
                                        t0 <<= 3
                                        t1 := a4
                                        t1 <<= 3
                                        mem64[a3 + t0] = a1
                                        mem64[a3 + t1] = a0
                                        a4 -= 1
                                    else
                                        break
                                    end
                                end
                                s_i += 1
                            end

                            // Execute all sorted cases
                            s_i = 0
                            while s_i <u s_ncases do
                                addr @t0, case_ptrs
                                t1 := s_i
                                t1 <<= 3
                                a4 = mem64[t0 + t1]
                                a0 := s_cmd
                                a1 := s_argc
                                a2 := s_argv
                                a3 := s_envp
                                invoke run_one_case
                                if r0 ~= 0 then
                                    t0 = mem64[stack + frame.n_pass]
                                    t0 += 1
                                    mem64[stack + frame.n_pass] = t0
                                else
                                    t0 = mem64[stack + frame.n_fail]
                                    t0 += 1
                                    mem64[stack + frame.n_fail] = t0
                                end
                                s_i += 1
                            end

                            // Summary line: === Cases (<cmd_args...>): N passed/xfail, M failed ===
                            a0 = osio.STDOUT_FD
                            addr @a1, s_sum_pre
                            movi @a2, s_sum_pre_e - s_sum_pre
                            invoke write_str

                            s_i = 2
                            while s_i <u s_argc do
                                if s_i >u 2 then
                                    a0 = osio.STDOUT_FD
                                    addr @a1, s_sp
                                    a2 = 1
                                    invoke write_str
                                end
                                a0 = osio.STDOUT_FD
                                t0 := s_i
                                t0 <<= 3
                                a1 = mem64[s_argv + t0]
                                invoke write_cstr
                                s_i += 1
                            end

                            a0 = osio.STDOUT_FD
                            addr @a1, s_sum_mid
                            movi @a2, s_sum_mid_e - s_sum_mid
                            invoke write_str

                            a0 = osio.STDOUT_FD
                            a1 = mem64[stack + frame.n_pass]
                            invoke write_i64

                            a0 = osio.STDOUT_FD
                            addr @a1, s_sum_pass
                            movi @a2, s_sum_pass_e - s_sum_pass
                            invoke write_str

                            a0 = osio.STDOUT_FD
                            a1 = mem64[stack + frame.n_fail]
                            invoke write_i64

                            a0 = osio.STDOUT_FD
                            addr @a1, s_sum_fail
                            movi @a2, s_sum_fail_e - s_sum_fail
                            invoke write_str

                            t0 = mem64[stack + frame.n_fail]
                            if t0 == 0 then
                                t1 = 0
                            else
                                t1 = 1
                            end
                            mem64[stack + frame.ret_code] = t1
                        end
                    end
                end
            end

            r0 = mem64[stack + frame.ret_code]
        end
        ret
    end

// ---- Emitted Runtime ----
emit osio.text
emit osfs.text
emit osproc.text

// ---- Read-only Strings ----
s_usage:     byte "Usage: run_cases <cases_dir> <cmd> [cmd_args...]\n"
s_usage_e:
s_not_found: byte "run_cases: command not found: "
s_not_found_e:
s_dir_err:   byte "run_cases: failed to open cases directory\n"
s_dir_err_e:
s_no_cases:  byte "run_cases: no .lua test cases found\n"
s_no_cases_e:

s_pass:      byte "[PASS ] "
s_fail:      byte "[FAIL ] "
s_xfail:     byte "[XFAIL] "
s_xpass:     byte "[XPASS] "
s_colon:     byte ": "
s_nl:        byte "\n"
s_sp:        byte " "
s_rparen:    byte ")"
s_err_exit:  byte "exit="
s_err_exp:   byte " (expected "
s_err_stdout: byte "stdout mismatch"
s_err_substr: byte "missing error substring"
s_err_read:   byte "read error"
s_err_spawn:  byte "spawn error"

s_sum_pre:   byte "=== Cases ("
s_sum_pre_e:
s_sum_mid:   byte "): "
s_sum_mid_e:
s_sum_pass:  byte " passed/xfail, "
s_sum_pass_e:
s_sum_fail:  byte " failed ===\n"
s_sum_fail_e:

kw_expect:         byte "expect:"
kw_expect_stdout:  byte "expect-stdout:"
kw_expect_err:     byte "expect-err:"
kw_expect_exit:    byte "expect-exit:"
kw_expect_err_msg: byte "expect-err-msg:"
kw_xfail:          byte "xfail:"

tok_ok:   byte "OK"
tok_comp: byte "COMP"
tok_rt:   byte "RT"
tok_fuel: byte "FUEL"
tok_oom:  byte "OOM"

text_end:
if_abi darwin_a64
    align 0x4000
else
    align 0x1000
end
file_end:

region bss, address=file_end
bss_start:
    dir_walker:       reserve u8[osfs.DirWalker.SIZE], align=16
    dir_entry:        reserve u8[osfs.DirWalkEntry.SIZE], align=16
    walk_scratch_buf: reserve u8[WALK_SCRATCH], align=16
    resolved_cmd_buf: reserve u8[1024], align=16
    case_paths:       reserve u8[MAX_CASES * PATH_STRIDE], align=16
    case_ptrs:        reserve u64[MAX_CASES], align=8
    child_argv:       reserve u64[MAX_ARGV], align=8
    src_buf:          reserve u8[SRC_CAP], align=16
    act_out_buf:      reserve u8[OUT_CAP], align=16
    exp_out_buf:      reserve u8[OUT_CAP], align=16
    exp_err_msg_buf:  reserve u8[ERRMSG_CAP], align=16
    xfail_buf:        reserve u8[XFAIL_CAP], align=16
    d_exp_out_len:    reserve u64, align=8
    d_has_exp_stdout: reserve u64, align=8
    d_exp_exit:       reserve u64, align=8
    d_err_msg_len:    reserve u64, align=8
    d_has_xfail:      reserve u64, align=8
    d_xfail_len:      reserve u64, align=8
bss_end:
end
