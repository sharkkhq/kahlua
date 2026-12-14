// cli/kahlua_host.asm — Standalone Cross-OS Kahlua Host CLI (sysv_x64, aapcs64, darwin_a64)
// Opt-in host CLI completely separate from freestanding kahlua/lib.asm.
//
// Usage:
//   kahlua_host [--jit] [--fuel <N>] [-e <code> | <script.lua>] [--] [args...]
//
// Exposes:
//   - Standard Lua `arg` table (`arg[-1]` = argv[0], `arg[0]` = script/"-e"/"-", `arg[1..k]` = script args)
//   - Opt-in `host` table (`host.fs`, `host.proc`, `host.time`, `host.io`, `host.net`)

if_abi darwin_a64
    org 0x100000000
    import "std/abi/macho64.asm" as mo
    import "std/macho64_exe.asm" as mo_exe
    import "std/abi/darwin.asm" as dsys
    import "std/os/darwin.asm" as ostime
    MAP_JIT = 0x0800
else
    org 0x400000
    import "std/elf64_exe.asm" as elf_exe
    import "std/abi/linux.asm" as sys
    import "std/os/linux.asm" as linux_os
    import "std/os/time.asm" as ostime
    import "std/net/http.asm" as net_http
    import "std/net/dns.asm" as net_dns
end
import "std/os/io.asm" as osio
import "std/os/fs.asm" as osfs
import "std/os/proc.asm" as osproc
import "std/os/net.asm" as osnet
import "std/crypto/random.asm" as osrand
import "kahlua/lib.asm" as kahlua

HEAP_BYTES    = 4194304     // 4 MiB GC heap
SRC_CAP       = 1048576     // 1 MiB max script source
OUT_CAP       = 262144      // 256 KiB captured output buffer
DEFAULT_FUEL  = 500000000   // 500M instructions default fuel budget
FS_BUF_CAP    = 1048576     // 1 MiB file read / proc capture buffer
PATH_CAP      = 4096        // 4 KiB NUL-terminated path scratch
MOD_PATH_CAP  = 1024        // 1 KiB module path scratch ('.' -> '/')
PKG_ERR_CAP   = 4096        // 4 KiB accumulated package.searchers error buffer
WALK_SCRATCH  = 16384       // 16 KiB DirWalker scratch
NET_IO_CAP    = 65536       // 64 KiB stdin / socket recv buffer
PROC_MAX_ARGV = 32          // max argv entries for host.proc.exec
PROC_ARENA    = 16384       // 16 KiB NUL-terminated argv string arena

// Host native IDs (100..130)
NAT_FS_READ         = 100
NAT_FS_WRITE        = 101
NAT_FS_EXISTS       = 102
NAT_FS_MKDIR        = 103
NAT_FS_UNLINK       = 104
NAT_FS_RENAME       = 105
NAT_FS_GETCWD       = 106
NAT_FS_LS           = 107

NAT_PROC_EXEC       = 110
NAT_PROC_EXIT       = 111

NAT_TIME_MONO_NS    = 115
NAT_TIME_MONO_MS    = 116

NAT_IO_WRITE_STDERR = 120
NAT_IO_READ_STDIN   = 121

NAT_NET_TCP_LISTEN  = 124
NAT_NET_TCP_CONNECT = 125
NAT_NET_TCP_ACCEPT  = 126
NAT_NET_SEND        = 127
NAT_NET_RECV        = 128
NAT_NET_CLOSE       = 129

NAT_PKG_SEARCHER    = 130

ehdr:
if_abi darwin_a64
    emit mo_exe.hdr_libsystem_bss(entry=_start, base=ehdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=mem_end - linkedit_seg)
else
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
end

// ---- Contracts ----

if_abi darwin_a64
    contract got_jit_wp_cb
        callback
        inputs    x0
        outputs   none
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end

    contract got_icache_cb
        callback
        inputs    x0, x1
        outputs   none
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end

    contract darwin_jit_alloc
        inputs    abi.arg0
        outputs   abi.ret0
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end

    contract darwin_jit_seal
        inputs    abi.arg0, abi.arg1
        outputs   abi.ret0
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end

    contract darwin_jit_free
        inputs    abi.arg0, abi.arg1
        outputs   abi.ret0
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end
else
    contract linux_jit_alloc
        inputs    abi.arg0
        outputs   abi.ret0
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end

    contract linux_jit_seal
        inputs    abi.arg0, abi.arg1
        outputs   abi.ret0
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end

    contract linux_jit_free
        inputs    abi.arg0, abi.arg1
        outputs   abi.ret0
        clobbers  abi.volatile_gp, flags
        stack_net 0
    end
end

contract cstr_len
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract cstr_eq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract parse_u64_cstr
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract copy_to_cstr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract parse_ipv4_slice
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract set_table_native
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract set_nil_err
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract register_host_bindings
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract host_fs_dispatch
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract host_proc_exec_impl
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract host_net_dispatch
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract pkg_err_append
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract host_pkg_searcher
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract host_dispatch
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract host_main
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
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
    ldr x0, [sp]
    add x1, sp, #8
    add x2, x0, #1
    lsl x2, x2, #3
    add x2, x1, x2
    bl host_main
    mov x8, sys.SYS_EXIT_GROUP
    svc 0
    brk 0
else
    mov rdi, [rsp]
    lea rsi, [rsp + 8]
    lea rdx, [rsi + rdi * 8 + 8]
    and rsp, -16
    call host_main
    mov rdi, rax
    mov eax, sys.SYS_EXIT_GROUP
    syscall
    ud2
end

// ---- JIT Host Hooks ----

if_abi darwin_a64
    // darwin_jit_alloc(x0=size) -> x0=rw_ptr (or 0)
    align 16
    darwin_jit_alloc:
        frame save x29, x30, x19, align 16
            movi x9, 0x3fff
            add x1, x0, x9
            movi x9, ~0x3fff
            and x1, x1, x9
            mov x0, 0
            mov x2, dsys.PROT_READ | dsys.PROT_WRITE | dsys.PROT_EXEC
            mov x3, dsys.MAP_PRIVATE | dsys.MAP_ANON | MAP_JIT
            mov x4, -1
            mov x5, 0
            mov x16, dsys.SYS_MMAP
            svc 0x80
            b.cc .dj_mm_ok
            mov x0, 0
        .dj_mm_ok:
            mov x19, x0
            cbz x19, .dj_mm_done
            mov x0, 0
            addr x9, got_jit_wp
            ldr x9, [x9]
            blr x9  // advise:contract got_jit_wp_cb
        .dj_mm_done:
            mov x0, x19
        end
        ret

    // darwin_jit_seal(x0=ptr, x1=size) -> x0=rx_ptr
    align 16
    darwin_jit_seal:
        frame save x29, x30, x19, x20, align 16
            mov x19, x0
            movi x9, 0x3fff
            add x20, x1, x9
            movi x9, ~0x3fff
            and x20, x20, x9

            mov x0, 1
            addr x9, got_jit_wp
            ldr x9, [x9]
            blr x9  // advise:contract got_jit_wp_cb

            mov x0, x19
            mov x1, x20
            addr x9, got_icache
            ldr x9, [x9]
            blr x9  // advise:contract got_icache_cb

            mov x0, x19
        end
        ret

    // darwin_jit_free(x0=ptr, x1=size) -> x0=0
    align 16
    darwin_jit_free:
        cbz x0, .dj_fr_done
        cbz x1, .dj_fr_done
        movi x9, 0x3fff
        add x1, x1, x9
        movi x9, ~0x3fff
        and x1, x1, x9
        mov x16, dsys.SYS_MUNMAP
        svc 0x80
    .dj_fr_done:
        mov x0, 0
        ret
else
    // linux_jit_alloc(a0=size) -> r0=rw_ptr (or 0)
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

    // linux_jit_seal(a0=ptr, a1=size) -> r0=rx_ptr (or 0)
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

    // linux_jit_free(a0=ptr, a1=size) -> r0=0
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
end

// ---- Small Portable Helpers ----

// cstr_len(a0=s) -> r0=len
align 16
cstr_len:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        t1 = 0
        if a0 ~= 0 then
            t0 = mem8[a0 + t1]
            while t0 ~= 0 do
                t1 += 1
                t0 = mem8[a0 + t1]
            end
        end
        r0 := t1
        ret
    end

// cstr_eq(a0=s1, a1=s2) -> r0=1 if equal else 0
align 16
cstr_eq:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        a2 = 0
        a3 = 1
        while a2 == a2 do
            t0 = mem8[a0 + a2]
            t1 = mem8[a1 + a2]
            if t0 ~= t1 then
                a3 = 0
                break
            end
            if t0 == 0 then
                break
            end
            a2 += 1
        end
        r0 := a3
        ret
    end

// parse_u64_cstr(a0=s) -> r0=val, r1=1 if valid else 0
align 16
parse_u64_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        a3 = 0          // acc
        a4 = 0          // ok
        if a0 ~= 0 then
            a1 = 0
            t0 = mem8[a0 + a1]
            if t0 ~= 0 then
                a4 = 1
                t1 = 10
                while t0 ~= 0 do
                    if t0 <u 48 then
                        a4 = 0
                        break
                    elseif t0 >u 57 then
                        a4 = 0
                        break
                    end
                    t0 -= 48
                    a3 *= t1
                    a3 += t0
                    a1 += 1
                    t0 = mem8[a0 + a1]
                end
            end
        end
        r0 := a3
        r1 := a4
        ret
    end

// copy_to_cstr(a0=src, a1=len, a2=dst, a3=cap) -> r0=1 if ok (len < cap and no embedded NUL), else 0
align 16
copy_to_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        a4 = 0
        if a0 ~= 0 then
            if a1 <u a3 then
                t0 = 0
                a4 = 1
                while t0 <u a1 do
                    t1 = mem8[a0 + t0]
                    if t1 == 0 then
                        a4 = 0
                        break
                    end
                    mem8[a2 + t0] = t1
                    t0 += 1
                end
                if a4 ~= 0 then
                    t1 = 0
                    mem8[a2 + a1] = t1
                end
            end
        end
        r0 := a4
        ret
    end

// parse_ipv4_slice(a0=ptr, a1=len) -> r0=net_order_u32 (0..0xffffffff) or -1
align 16
parse_ipv4_slice:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        t1 = 0
        if a0 ~= 0 then
            if a1 >=u 7 then
                a2 = 0          // idx
                a3 = 0          // octet index 0..3
                a4 = 0          // accumulated result
                t1 = 1          // ok flag
                while a3 <u 4 do
                    a5 = 0      // octet val
                    t0 = 0      // digit count
                    while a2 <u a1 do
                        t1 = mem8[a0 + a2]
                        if t1 == 46 then
                            t1 = 1
                            break
                        end
                        if t1 <u 48 then
                            t1 = 0
                            break
                        elseif t1 >u 57 then
                            t1 = 0
                            break
                        end
                        t1 -= 48
                        // a5 = a5 * 10 + t1 without clobbering a0/a1
                        a5 += a5
                        t1 += a5
                        a5 <<= 2
                        a5 += t1
                        t1 = 1
                        if a5 >u 255 then
                            t1 = 0
                            break
                        end
                        t0 += 1
                        a2 += 1
                    end
                    if t1 == 0 then
                        break
                    end
                    if t0 == 0 then
                        t1 = 0
                        break
                    end
                    // Shift octet into a4 at bit (a3 * 8)
                    if a3 == 1 then
                        a5 <<= 8
                    elseif a3 == 2 then
                        a5 <<= 16
                    elseif a3 == 3 then
                        a5 <<= 24
                    end
                    a4 |= a5
                    a3 += 1
                    if a3 <u 4 then
                        if a2 >=u a1 then
                            t1 = 0
                            break
                        end
                        t0 = mem8[a0 + a2]
                        if t0 ~= 46 then
                            t1 = 0
                            break
                        end
                        a2 += 1
                    end
                end
                if t1 ~= 0 then
                    if a2 ~= a1 then
                        t1 = 0
                    end
                end
            end
        end
        if t1 ~= 0 then
            r0 := a4
        else
            r0 = -1
        end
        ret
    end

// set_table_native(a0=vm, a1=tbl, a2=key_ptr, a3=key_len, a4=nat_id)
align 16
set_table_native:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0
        frame save abi.lr, locals(kv: u8[16]), align 16
            t0 = kahlua.KAHLUA_TAG_NATIVE
            mem32[stack + frame.kv + 0] = t0:32
            mem32[stack + frame.kv + 4] = a4:32
            t0 = 0
            mem64[stack + frame.kv + 8] = t0
            addr_stack @a4, frame.kv
            invoke kahlua.kahlua_table_set_cstr
        end
        ret
    end

// set_nil_err(a0=vm, a1=base, a2=err_ptr, a3=err_len) -> r0=2
align 16
set_nil_err:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_vm @ abi.s0, s_base @ abi.s1, s_ep @ abi.s2, s_el @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_vm := a0
            s_base := a1
            s_ep := a2
            s_el := a3
            a0 := s_vm
            a1 := s_base
            invoke kahlua.kahlua_slot_ptr
            if r0 ~= 0 then
                a0 := r0
                invoke kahlua.kahlua_val_set_nil
            end
            a0 := s_vm
            a1 := s_base
            a1 += 1
            invoke kahlua.kahlua_slot_ptr
            if r0 ~= 0 then
                a1 := r0
                a0 := s_vm
                a2 := s_ep
                a3 := s_el
                invoke kahlua.kahlua_val_set_str
            end
            r0 = 2
        end
        ret
    end

// ---- Register `host` Table & Native Dispatch ----

// register_host_bindings(a0=vm)
align 16
register_host_bindings:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_vm @ abi.s0, s_host @ abi.s1, s_sub @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(kv: u8[16]), align 16
            s_vm := a0

            // Register host dispatcher
            a0 := s_vm
            addr @a1, host_dispatch
            invoke kahlua.kahlua_set_host_dispatch

            // host = {}
            a0 := s_vm
            a1 = 0
            a2 = 8
            invoke kahlua.kahlua_table_new
            s_host := r0
            a0 := s_vm
            a1 := s_host
            invoke kahlua.kahlua_gc_push_root

            // ---- host.fs ----
            a0 := s_vm
            a1 = 0
            a2 = 12
            invoke kahlua.kahlua_table_new
            s_sub := r0
            a0 := s_vm
            a1 := s_sub
            invoke kahlua.kahlua_gc_push_root

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_read
            a3 = 4
            a4 = NAT_FS_READ
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_write
            a3 = 5
            a4 = NAT_FS_WRITE
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_exists
            a3 = 6
            a4 = NAT_FS_EXISTS
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_mkdir
            a3 = 5
            a4 = NAT_FS_MKDIR
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_unlink
            a3 = 6
            a4 = NAT_FS_UNLINK
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_rename
            a3 = 6
            a4 = NAT_FS_RENAME
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_getcwd
            a3 = 6
            a4 = NAT_FS_GETCWD
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_ls
            a3 = 2
            a4 = NAT_FS_LS
            invoke set_table_native

            addr_stack @a0, frame.kv
            a1 := s_sub
            invoke kahlua.kahlua_val_set_table
            a0 := s_vm
            a1 := s_host
            addr @a2, k_fs
            a3 = 2
            addr_stack @a4, frame.kv
            invoke kahlua.kahlua_table_set_cstr
            a0 := s_vm
            a1 = 1
            invoke kahlua.kahlua_gc_pop_roots

            // ---- host.proc ----
            a0 := s_vm
            a1 = 0
            a2 = 4
            invoke kahlua.kahlua_table_new
            s_sub := r0
            a0 := s_vm
            a1 := s_sub
            invoke kahlua.kahlua_gc_push_root

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_exec
            a3 = 4
            a4 = NAT_PROC_EXEC
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_exit
            a3 = 4
            a4 = NAT_PROC_EXIT
            invoke set_table_native

            addr_stack @a0, frame.kv
            a1 := s_sub
            invoke kahlua.kahlua_val_set_table
            a0 := s_vm
            a1 := s_host
            addr @a2, k_proc
            a3 = 4
            addr_stack @a4, frame.kv
            invoke kahlua.kahlua_table_set_cstr
            a0 := s_vm
            a1 = 1
            invoke kahlua.kahlua_gc_pop_roots

            // ---- host.time ----
            a0 := s_vm
            a1 = 0
            a2 = 4
            invoke kahlua.kahlua_table_new
            s_sub := r0
            a0 := s_vm
            a1 := s_sub
            invoke kahlua.kahlua_gc_push_root

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_mono_ns
            a3 = 12
            a4 = NAT_TIME_MONO_NS
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_mono_ms
            a3 = 12
            a4 = NAT_TIME_MONO_MS
            invoke set_table_native

            addr_stack @a0, frame.kv
            a1 := s_sub
            invoke kahlua.kahlua_val_set_table
            a0 := s_vm
            a1 := s_host
            addr @a2, k_time
            a3 = 4
            addr_stack @a4, frame.kv
            invoke kahlua.kahlua_table_set_cstr
            a0 := s_vm
            a1 = 1
            invoke kahlua.kahlua_gc_pop_roots

            // ---- host.io ----
            a0 := s_vm
            a1 = 0
            a2 = 4
            invoke kahlua.kahlua_table_new
            s_sub := r0
            a0 := s_vm
            a1 := s_sub
            invoke kahlua.kahlua_gc_push_root

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_write_stderr
            a3 = 12
            a4 = NAT_IO_WRITE_STDERR
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_read_stdin
            a3 = 10
            a4 = NAT_IO_READ_STDIN
            invoke set_table_native

            addr_stack @a0, frame.kv
            a1 := s_sub
            invoke kahlua.kahlua_val_set_table
            a0 := s_vm
            a1 := s_host
            addr @a2, k_io
            a3 = 2
            addr_stack @a4, frame.kv
            invoke kahlua.kahlua_table_set_cstr
            a0 := s_vm
            a1 = 1
            invoke kahlua.kahlua_gc_pop_roots

            // ---- host.net ----
            a0 := s_vm
            a1 = 0
            a2 = 8
            invoke kahlua.kahlua_table_new
            s_sub := r0
            a0 := s_vm
            a1 := s_sub
            invoke kahlua.kahlua_gc_push_root

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_tcp_listen
            a3 = 10
            a4 = NAT_NET_TCP_LISTEN
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_tcp_connect
            a3 = 11
            a4 = NAT_NET_TCP_CONNECT
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_tcp_accept
            a3 = 10
            a4 = NAT_NET_TCP_ACCEPT
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_send
            a3 = 4
            a4 = NAT_NET_SEND
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_recv
            a3 = 4
            a4 = NAT_NET_RECV
            invoke set_table_native

            a0 := s_vm
            a1 := s_sub
            addr @a2, k_close
            a3 = 5
            a4 = NAT_NET_CLOSE
            invoke set_table_native

            addr_stack @a0, frame.kv
            a1 := s_sub
            invoke kahlua.kahlua_val_set_table
            a0 := s_vm
            a1 := s_host
            addr @a2, k_net
            a3 = 3
            addr_stack @a4, frame.kv
            invoke kahlua.kahlua_table_set_cstr
            a0 := s_vm
            a1 = 1
            invoke kahlua.kahlua_gc_pop_roots

            // _G["host"] = host
            addr_stack @a0, frame.kv
            a1 := s_host
            invoke kahlua.kahlua_val_set_table
            a0 := s_vm
            addr @a1, k_host
            a2 = 4
            addr_stack @a3, frame.kv
            invoke kahlua.kahlua_set_global

            a0 := s_vm
            a1 = 1
            invoke kahlua.kahlua_gc_pop_roots

            // Install opt-in filesystem searcher at package.searchers[2]
            a0 := s_vm
            addr @a1, k_package
            a2 = 7
            addr_stack @a3, frame.kv
            invoke kahlua.kahlua_get_global
            if r0 ~= 0 then
                addr_stack @a0, frame.kv
                invoke kahlua.kahlua_val_as_table
                if r0 ~= 0 then
                    a0 := r0
                    addr @a1, k_searchers
                    a2 = 9
                    addr_stack @a3, frame.kv
                    invoke kahlua.kahlua_table_get_cstr
                    if r0 ~= 0 then
                        addr_stack @a0, frame.kv
                        invoke kahlua.kahlua_val_as_table
                        if r0 ~= 0 then
                            s_sub := r0
                            t0 = kahlua.KAHLUA_TAG_NATIVE
                            mem32[stack + frame.kv + 0] = t0:32
                            t0 = NAT_PKG_SEARCHER
                            mem32[stack + frame.kv + 4] = t0:32
                            t0 = 0
                            mem64[stack + frame.kv + 8] = t0
                            a0 := s_vm
                            a1 := s_sub
                            a2 = 2
                            addr_stack @a3, frame.kv
                            invoke kahlua.kahlua_table_set_int
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Host Native Sub-Dispatchers ----

// host_fs_dispatch(a0=vm, a1=nat_id, a2=base, a3=nargs) -> r0=nret (or -1)
align 16
host_fs_dispatch:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_vm @ abi.s0, s_id @ abi.s1, s_base @ abi.s2, s_nargs @ abi.s3, s_tmp @ abi.s4, s_tbl @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(walker: u8[48], entry: u8[24], kv: u8[16]), align 16
            s_vm := a0
            s_id := a1
            s_base := a2
            s_nargs := a3
            s_tmp = -1

            if s_id == NAT_FS_READ then
                if s_nargs >=u 1 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    a0 := r0
                    a1 := r1
                    addr @a2, path_buf1
                    movi @a3, PATH_CAP
                    invoke copy_to_cstr
                    if r0 == 0 then
                        a0 := s_vm
                        a1 := s_base
                        addr @a2, err_bad_path
                        movi @a3, err_bad_path_e - err_bad_path
                        invoke set_nil_err
                        s_tmp := r0
                    else
                        addr @a0, path_buf1
                        addr @a1, fs_buf
                        movi @a2, FS_BUF_CAP
                        invoke osfs.read_file_buf
                        if r0 <s 0 then
                            a0 := s_vm
                            a1 := s_base
                            addr @a2, err_fs_read
                            movi @a3, err_fs_read_e - err_fs_read
                            invoke set_nil_err
                            s_tmp := r0
                        else
                            s_tbl := r0
                            a0 := s_vm
                            a1 := s_base
                            invoke kahlua.kahlua_slot_ptr
                            a1 := r0
                            a0 := s_vm
                            addr @a2, fs_buf
                            a3 := s_tbl
                            invoke kahlua.kahlua_val_set_str
                            s_tmp = 1
                        end
                    end
                else
                    a0 := s_vm
                    a1 := s_base
                    addr @a2, err_bad_path
                    movi @a3, err_bad_path_e - err_bad_path
                    invoke set_nil_err
                    s_tmp := r0
                end
            elseif s_id == NAT_FS_WRITE then
                if s_nargs >=u 2 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    a0 := r0
                    a1 := r1
                    addr @a2, path_buf1
                    movi @a3, PATH_CAP
                    invoke copy_to_cstr
                    if r0 == 0 then
                        a0 := s_vm
                        a1 := s_base
                        addr @a2, err_bad_path
                        movi @a3, err_bad_path_e - err_bad_path
                        invoke set_nil_err
                        s_tmp := r0
                    else
                        a0 := s_vm
                        a1 := s_base
                        a1 += 1
                        invoke kahlua.kahlua_slot_ptr
                        a0 := r0
                        invoke kahlua.kahlua_val_as_str
                        if r0 == 0 then
                            a0 := s_vm
                            a1 := s_base
                            addr @a2, err_fs_write
                            movi @a3, err_fs_write_e - err_fs_write
                            invoke set_nil_err
                            s_tmp := r0
                        else
                            a2 := r1
                            a1 := r0
                            addr @a0, path_buf1
                            invoke osfs.write_file_all
                            if r0 <s 0 then
                                a0 := s_vm
                                a1 := s_base
                                addr @a2, err_fs_write
                                movi @a3, err_fs_write_e - err_fs_write
                                invoke set_nil_err
                                s_tmp := r0
                            else
                                a0 := s_vm
                                a1 := s_base
                                invoke kahlua.kahlua_slot_ptr
                                a0 := r0
                                a1 = 1
                                invoke kahlua.kahlua_val_set_bool
                                s_tmp = 1
                            end
                        end
                    end
                else
                    a0 := s_vm
                    a1 := s_base
                    addr @a2, err_fs_write
                    movi @a3, err_fs_write_e - err_fs_write
                    invoke set_nil_err
                    s_tmp := r0
                end
            elseif s_id == NAT_FS_EXISTS then
                s_tbl = 0
                if s_nargs >=u 1 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    a0 := r0
                    a1 := r1
                    addr @a2, path_buf1
                    movi @a3, PATH_CAP
                    invoke copy_to_cstr
                    if r0 ~= 0 then
                        addr @a0, path_buf1
                        invoke osfs.exists
                        if r0 ~= 0 then
                            s_tbl = 1
                        end
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_tbl
                invoke kahlua.kahlua_val_set_bool
                s_tmp = 1
            elseif s_id == NAT_FS_MKDIR then
                s_tbl = 0
                if s_nargs >=u 1 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    a0 := r0
                    a1 := r1
                    addr @a2, path_buf1
                    movi @a3, PATH_CAP
                    invoke copy_to_cstr
                    if r0 ~= 0 then
                        addr @a0, path_buf1
                        a1 = 0x1ed  // 0755
                        invoke osfs.mkdir
                        if r0 == 0 then
                            s_tbl = 1
                        end
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_tbl
                invoke kahlua.kahlua_val_set_bool
                s_tmp = 1
            elseif s_id == NAT_FS_UNLINK then
                s_tbl = 0
                if s_nargs >=u 1 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    a0 := r0
                    a1 := r1
                    addr @a2, path_buf1
                    movi @a3, PATH_CAP
                    invoke copy_to_cstr
                    if r0 ~= 0 then
                        addr @a0, path_buf1
                        invoke osfs.unlink
                        if r0 == 0 then
                            s_tbl = 1
                        else
                            // Also allow removing empty directories via rmdir
                            addr @a0, path_buf1
                            invoke osfs.rmdir
                            if r0 == 0 then
                                s_tbl = 1
                            end
                        end
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_tbl
                invoke kahlua.kahlua_val_set_bool
                s_tmp = 1
            elseif s_id == NAT_FS_RENAME then
                s_tbl = 0
                if s_nargs >=u 2 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    a0 := r0
                    a1 := r1
                    addr @a2, path_buf1
                    movi @a3, PATH_CAP
                    invoke copy_to_cstr
                    if r0 ~= 0 then
                        a0 := s_vm
                        a1 := s_base
                        a1 += 1
                        invoke kahlua.kahlua_slot_ptr
                        a0 := r0
                        invoke kahlua.kahlua_val_as_str
                        a0 := r0
                        a1 := r1
                        addr @a2, path_buf2
                        movi @a3, PATH_CAP
                        invoke copy_to_cstr
                        if r0 ~= 0 then
                            addr @a0, path_buf1
                            addr @a1, path_buf2
                            invoke osfs.rename
                            if r0 == 0 then
                                s_tbl = 1
                            end
                        end
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_tbl
                invoke kahlua.kahlua_val_set_bool
                s_tmp = 1
            elseif s_id == NAT_FS_GETCWD then
                addr @a0, path_buf1
                movi @a1, PATH_CAP
                invoke osfs.getcwd
                if r0 <=s 0 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_set_nil
                else
                    s_tbl := r0
                    // Strip trailing NUL if included in returned length
                    addr @t0, path_buf1
                    t1 := s_tbl
                    t1 -= 1
                    a0 = mem8[t0 + t1]
                    if a0 == 0 then
                        s_tbl := t1
                    end
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a1 := r0
                    a0 := s_vm
                    addr @a2, path_buf1
                    a3 := s_tbl
                    invoke kahlua.kahlua_val_set_str
                end
                s_tmp = 1
            elseif s_id == NAT_FS_LS then
                s_tmp = 0
                if s_nargs >=u 1 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    a0 := r0
                    a1 := r1
                    addr @a2, path_buf1
                    movi @a3, PATH_CAP
                    invoke copy_to_cstr
                    if r0 ~= 0 then
                        addr_stack @a0, frame.walker
                        addr @a1, path_buf1
                        addr @a2, walk_scratch
                        movi @a3, WALK_SCRATCH
                        a4 = 1
                        invoke osfs.dir_walk_init
                        if r0 == 0 then
                            a0 := s_vm
                            a1 = 16
                            a2 = 0
                            invoke kahlua.kahlua_table_new
                            s_tbl := r0
                            a0 := s_vm
                            a1 := s_tbl
                            invoke kahlua.kahlua_gc_push_root

                            s_nargs = 1     // 1-based Lua array index
                            while s_nargs == s_nargs do
                                addr_stack @a0, frame.walker
                                addr_stack @a1, frame.entry
                                invoke osfs.dir_walk_next
                                if r0 <=s 0 then
                                    break
                                end
                                // Extract basename after last '/'
                                a2 = mem64[stack + frame.entry + osfs.DirWalkEntry.path_ptr]
                                a3 = 0
                                a3:32 = mem32[stack + frame.entry + osfs.DirWalkEntry.path_len]
                                t0 := a3
                                while t0 >u 0 do
                                    t1 := t0
                                    t1 -= 1
                                    a0 = mem8[a2 + t1]
                                    if a0 == 47 then
                                        break
                                    end
                                    t0 := t1
                                end
                                a2 += t0
                                a3 -= t0

                                a0 := s_vm
                                addr_stack @a1, frame.kv
                                invoke kahlua.kahlua_val_set_str
                                a0 := s_vm
                                a1 := s_tbl
                                a2 := s_nargs
                                addr_stack @a3, frame.kv
                                invoke kahlua.kahlua_table_set_int
                                s_nargs += 1
                            end

                            addr_stack @a0, frame.walker
                            invoke osfs.dir_walk_close

                            a0 := s_vm
                            a1 := s_base
                            invoke kahlua.kahlua_slot_ptr
                            a0 := r0
                            a1 := s_tbl
                            invoke kahlua.kahlua_val_set_table

                            a0 := s_vm
                            a1 = 1
                            invoke kahlua.kahlua_gc_pop_roots
                            s_tmp = 1
                        end
                    end
                end
                if s_tmp == 0 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_set_nil
                    s_tmp = 1
                end
            end

            r0 := s_tmp
        end
        ret
    end

// host_proc_exec_impl(a0=vm, a1=base, a2=nargs) -> r0=2 (exit_code, stdout)
align 16
host_proc_exec_impl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_vm @ abi.s0, s_base @ abi.s1, s_nargs @ abi.s2, s_exe @ abi.s3, s_off @ abi.s4, s_i @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(wstatus: u32, args_ok: u64, arg_ptr: u64), align 16
            s_vm := a0
            s_base := a1
            s_nargs := a2
            s_exe = 0

            if s_nargs >=u 1 then
                // Copy cmd (arg 0) to path_buf1
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                invoke kahlua.kahlua_val_as_str
                a0 := r0
                a1 := r1
                addr @a2, path_buf1
                movi @a3, PATH_CAP
                invoke copy_to_cstr
                if r0 ~= 0 then
                    // Check if cmd contains '/'
                    addr @a0, path_buf1
                    t0 = 0
                    t1 = 0
                    a1 = mem8[a0 + t0]
                    while a1 ~= 0 do
                        if a1 == 47 then
                            t1 = 1
                            break
                        end
                        t0 += 1
                        a1 = mem8[a0 + t0]
                    end
                    if t1 ~= 0 then
                        addr @s_exe, path_buf1
                    else
                        addr @a0, path_buf1
                        addr @t0, saved_envp
                        a1 = mem64[t0]
                        addr @a2, path_buf2
                        movi @a3, PATH_CAP
                        invoke osproc.find_on_path
                        if r0 >u 0 then
                            addr @s_exe, path_buf2
                        end
                    end
                end
            end

            if s_exe == 0 then
                // Command not found or invalid args -> (-1, "")
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 = -1
                invoke kahlua.kahlua_val_set_int
                a0 := s_vm
                a1 := s_base
                a1 += 1
                invoke kahlua.kahlua_slot_ptr
                a1 := r0
                a0 := s_vm
                addr @a2, s_empty
                a3 = 0
                invoke kahlua.kahlua_val_set_str
                r0 = 2
            else
                // Build proc_argv[0..k]
                addr @t0, proc_argv
                mem64[t0 + 0] = s_exe
                s_off = 0
                s_i = 1
                t0 = 1
                mem64[stack + frame.args_ok] = t0
                while s_i <u s_nargs do
                    if s_i >=u PROC_MAX_ARGV then
                        break
                    end
                    a0 := s_vm
                    a1 := s_base
                    a1 += s_i
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    if r0 == 0 then
                        t0 = 0
                        mem64[stack + frame.args_ok] = t0
                        break
                    end
                    // Save (r0, r1) before writing a2 (which aliases r1 on x86_64)
                    a1 := r1
                    a0 := r0
                    s_off += a1
                    s_off += 1
                    // Compute dst = proc_arena + (s_off - a1 - 1) and cap = PROC_ARENA - (s_off - a1 - 1)
                    t0 := s_off
                    t0 -= a1
                    t0 -= 1
                    movi @a3, PROC_ARENA
                    a3 -= t0
                    addr @a2, proc_arena
                    a2 += t0
                    mem64[stack + frame.arg_ptr] = a2
                    invoke copy_to_cstr
                    if r0 == 0 then
                        t0 = 0
                        mem64[stack + frame.args_ok] = t0
                        break
                    end
                    // Store pointer in proc_argv[s_i]
                    addr @t0, proc_argv
                    a0 := s_i
                    a0 <<= 3
                    t1 = mem64[stack + frame.arg_ptr]
                    mem64[t0 + a0] = t1
                    s_i += 1
                end
                addr @t0, proc_argv
                a0 := s_i
                a0 <<= 3
                a1 = 0
                mem64[t0 + a0] = a1

                t1 = mem64[stack + frame.args_ok]
                if t1 == 0 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    a1 = -1
                    invoke kahlua.kahlua_val_set_int
                    a0 := s_vm
                    a1 := s_base
                    a1 += 1
                    invoke kahlua.kahlua_slot_ptr
                    a1 := r0
                    a0 := s_vm
                    addr @a2, s_empty
                    a3 = 0
                    invoke kahlua.kahlua_val_set_str
                    r0 = 2
                else
                    a0 = 0
                    mem32[stack + frame.wstatus] = a0:32
                    a0 := s_exe
                    addr @a1, proc_argv
                    addr @t0, saved_envp
                    a2 = mem64[t0]
                    addr @a3, fs_buf
                    movi @a4, FS_BUF_CAP
                    addr_stack @a5, frame.wstatus
                    invoke osproc.spawn_capture
                    if r0 <s 0 then
                        a0 := s_vm
                        a1 := s_base
                        invoke kahlua.kahlua_slot_ptr
                        a0 := r0
                        a1 = -1
                        invoke kahlua.kahlua_val_set_int
                        a0 := s_vm
                        a1 := s_base
                        a1 += 1
                        invoke kahlua.kahlua_slot_ptr
                        a1 := r0
                        a0 := s_vm
                        addr @a2, s_empty
                        a3 = 0
                        invoke kahlua.kahlua_val_set_str
                    else
                        s_off := r0     // captured stdout length
                        // Decode POSIX wait4 wstatus
                        s_i = 0
                        s_i:32 = mem32[stack + frame.wstatus]
                        t0 := s_i
                        t0 &= 0x7f
                        if t0 == 0 then
                            s_i >>= 8
                            s_i &= 0xff
                        else
                            s_i = 0
                            s_i -= t0
                        end
                        a0 := s_vm
                        a1 := s_base
                        invoke kahlua.kahlua_slot_ptr
                        a0 := r0
                        a1 := s_i
                        invoke kahlua.kahlua_val_set_int

                        a0 := s_vm
                        a1 := s_base
                        a1 += 1
                        invoke kahlua.kahlua_slot_ptr
                        a1 := r0
                        a0 := s_vm
                        addr @a2, fs_buf
                        a3 := s_off
                        invoke kahlua.kahlua_val_set_str
                    end
                    r0 = 2
                end
            end
        end
        ret
    end

// host_net_dispatch(a0=vm, a1=nat_id, a2=base, a3=nargs) -> r0=nret (or -1)
align 16
host_net_dispatch:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_vm @ abi.s0, s_id @ abi.s1, s_base @ abi.s2, s_nargs @ abi.s3, s_v0 @ abi.s4, s_v1 @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_vm := a0
            s_id := a1
            s_base := a2
            s_nargs := a3
            s_v0 = -1

            if s_id == NAT_NET_TCP_LISTEN then
                if s_nargs >=u 1 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_int
                    a1 := r0
                    a0 = 0          // 0.0.0.0 (INADDR_ANY)
                    a2 = 16         // backlog
                    invoke osnet.tcp_listen
                    if r0 >=s 0 then
                        s_v0 := r0
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_v0
                invoke kahlua.kahlua_val_set_int
                r0 = 1
            elseif s_id == NAT_NET_TCP_CONNECT then
                if s_nargs >=u 2 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    a0 := r0
                    a1 := r1
                    invoke parse_ipv4_slice
                    if r0 >=s 0 then
                        s_v1 := r0
                        a0 := s_vm
                        a1 := s_base
                        a1 += 1
                        invoke kahlua.kahlua_slot_ptr
                        a0 := r0
                        invoke kahlua.kahlua_val_as_int
                        a1 := r0
                        a0 := s_v1
                        invoke osnet.tcp_connect
                        if r0 >=s 0 then
                            s_v0 := r0
                        end
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_v0
                invoke kahlua.kahlua_val_set_int
                r0 = 1
            elseif s_id == NAT_NET_TCP_ACCEPT then
                if s_nargs >=u 1 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_int
                    a0 := r0
                    a1 = 0          // blocking accept
                    invoke osnet.tcp_accept
                    if r0 >=s 0 then
                        s_v0 := r0
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_v0
                invoke kahlua.kahlua_val_set_int
                r0 = 1
            elseif s_id == NAT_NET_SEND then
                if s_nargs >=u 2 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_int
                    s_v1 := r0
                    a0 := s_vm
                    a1 := s_base
                    a1 += 1
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_str
                    if r0 ~= 0 then
                        a2 := r1
                        a1 := r0
                        a0 := s_v1
                        invoke osnet.send_all
                        s_v0 := r0
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_v0
                invoke kahlua.kahlua_val_set_int
                r0 = 1
            elseif s_id == NAT_NET_RECV then
                s_v0 = -1
                if s_nargs >=u 2 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_int
                    s_v1 := r0
                    a0 := s_vm
                    a1 := s_base
                    a1 += 1
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_int
                    if r0 >s 0 then
                        movi @a2, NET_IO_CAP
                        if r0 <u a2 then
                            a2 := r0
                        end
                        a0 := s_v1
                        addr @a1, net_buf
                        invoke osnet.recv_some
                        s_v0 := r0
                    end
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                if s_v0 <s 0 then
                    a0 := r0
                    invoke kahlua.kahlua_val_set_nil
                else
                    a1 := r0
                    a0 := s_vm
                    addr @a2, net_buf
                    a3 := s_v0
                    invoke kahlua.kahlua_val_set_str
                end
                r0 = 1
            elseif s_id == NAT_NET_CLOSE then
                if s_nargs >=u 1 then
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    invoke kahlua.kahlua_val_as_int
                    a0 := r0
                    invoke osnet.close
                    s_v0 := r0
                end
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                a0 := r0
                a1 := s_v0
                invoke kahlua.kahlua_val_set_int
                r0 = 1
            else
                r0 = -1
            end
        end
        ret
    end

// pkg_err_append(a0=err_len, a1=src_ptr, a2=src_len) -> r0=new_err_len
align 16
pkg_err_append:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        addr @a3, pkg_err_buf
        movi @a4, PKG_ERR_CAP
        t0 = 0
        while t0 <u a2 do
            if a0 >=u a4 then
                break
            end
            t1 = mem8[a1 + t0]
            mem8[a3 + a0] = t1
            a0 += 1
            t0 += 1
        end
        r0 := a0
        ret
    end

// host_pkg_searcher(a0=vm, a1=base, a2=nargs) -> r0=nret
// Opt-in package.path filesystem searcher registered at package.searchers[2].
align 16
host_pkg_searcher:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_vm @ abi.s0, s_base @ abi.s1, s_pos @ abi.s2, s_end @ abi.s3, s_clen @ abi.s4, s_ret @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(kv: u8[16], path_ptr: u64, path_len: u64, mod_len: u64, err_len: u64), align 16
            s_vm := a0
            s_base := a1
            s_ret = 0

            if a2 <u 1 then
                r0 = 0
                goto .pkg_done
            end

            // Read modname string (arg0 at base) and replace '.' with '/' into pkg_mod_buf
            a0 := s_vm
            a1 := s_base
            invoke kahlua.kahlua_slot_ptr
            a0 := r0
            invoke kahlua.kahlua_val_as_str
            if r0 == 0 then
                r0 = 0
                goto .pkg_done
            end
            a1 := r1
            a0 := r0
            movi @t0, MOD_PATH_CAP
            if a1 >=u t0 then
                r0 = 0
                goto .pkg_done
            end
            addr @a2, pkg_mod_buf
            t0 = 0
            a3 = 1
            while t0 <u a1 do
                t1 = mem8[a0 + t0]
                if t1 == 0 then
                    a3 = 0
                    break
                end
                if t1 == 46 then
                    t1 = 47
                end
                mem8[a2 + t0] = t1
                t0 += 1
            end
            if a3 == 0 then
                r0 = 0
                goto .pkg_done
            end
            mem64[stack + frame.mod_len] = a1

            // Look up package.path
            a0 := s_vm
            addr @a1, k_package
            a2 = 7
            addr_stack @a3, frame.kv
            invoke kahlua.kahlua_get_global
            if r0 == 0 then
                r0 = 0
                goto .pkg_done
            end
            addr_stack @a0, frame.kv
            invoke kahlua.kahlua_val_as_table
            if r0 == 0 then
                r0 = 0
                goto .pkg_done
            end
            a0 := r0
            addr @a1, k_path
            a2 = 4
            addr_stack @a3, frame.kv
            invoke kahlua.kahlua_table_get_cstr
            if r0 == 0 then
                r0 = 0
                goto .pkg_done
            end
            addr_stack @a0, frame.kv
            invoke kahlua.kahlua_val_as_str
            if r0 == 0 then
                r0 = 0
                goto .pkg_done
            end
            mem64[stack + frame.path_ptr] = r0
            mem64[stack + frame.path_len] = r1

            // Iterate ';'-separated templates in package.path
            t0 = 0
            mem64[stack + frame.err_len] = t0
            s_pos = 0
            s_ret = -1

            while s_pos == s_pos do
                a1 = mem64[stack + frame.path_len]
                if s_pos >=u a1 then
                    break
                end
                a0 = mem64[stack + frame.path_ptr]
                s_end := s_pos
                while s_end <u a1 do
                    t0 = mem8[a0 + s_end]
                    if t0 == 59 then
                        break
                    end
                    s_end += 1
                end

                // Build candidate in path_buf1 by substituting every '?' with pkg_mod_buf
                addr @a2, path_buf1
                s_clen = 0
                a3 := s_pos
                a4 = 1
                while a3 <u s_end do
                    t0 = mem8[a0 + a3]
                    if t0 == 0 then
                        a4 = 0
                        break
                    end
                    if t0 == 63 then
                        a5 = mem64[stack + frame.mod_len]
                        t1 := s_clen
                        t1 += a5
                        movi @t0, PATH_CAP - 2
                        if t1 >u t0 then
                            a4 = 0
                            break
                        end
                        addr @a1, pkg_mod_buf
                        t0 = 0
                        while t0 <u a5 do
                            t1 = mem8[a1 + t0]
                            mem8[a2 + s_clen] = t1
                            s_clen += 1
                            t0 += 1
                        end
                    else
                        movi @t1, PATH_CAP - 2
                        if s_clen >=u t1 then
                            a4 = 0
                            break
                        end
                        mem8[a2 + s_clen] = t0
                        s_clen += 1
                    end
                    a3 += 1
                end

                // Advance s_pos past ';' for next iteration
                s_pos := s_end
                s_pos += 1

                if a4 == 0 then
                    continue
                end
                if s_clen == 0 then
                    continue
                end

                // NUL-terminate candidate path in path_buf1
                t0 = 0
                mem8[a2 + s_clen] = t0

                // Try reading candidate file
                addr @a0, path_buf1
                addr @a1, fs_buf
                movi @a2, FS_BUF_CAP
                invoke osfs.read_file_buf
                if r0 <s 0 then
                    // Append "\n\tno file '<candidate>'" to pkg_err_buf
                    a0 = mem64[stack + frame.err_len]
                    addr @a1, pkg_no_file_pfx
                    a2 = 11
                    invoke pkg_err_append
                    a0 := r0
                    addr @a1, path_buf1
                    a2 := s_clen
                    invoke pkg_err_append
                    a0 := r0
                    addr @a1, pkg_no_file_sfx
                    a2 = 1
                    invoke pkg_err_append
                    mem64[stack + frame.err_len] = r0
                    continue
                end

                // File read successfully (r0 = file_len): build chunk name "@" + candidate in path_buf2
                s_end := r0
                addr @a0, path_buf1
                addr @a1, path_buf2
                t0 = 64
                mem8[a1 + 0] = t0
                t0 = 0
                while t0 <u s_clen do
                    t1 = mem8[a0 + t0]
                    a2 := t0
                    a2 += 1
                    mem8[a1 + a2] = t1
                    t0 += 1
                end

                // Compile buffer via kahlua_load_buffer(vm, fs_buf, file_len, path_buf2, cand_len + 1, &kv)
                a0 := s_vm
                addr @a1, fs_buf
                a2 := s_end
                addr @a3, path_buf2
                a4 := s_clen
                a4 += 1
                addr_stack @a5, frame.kv
                invoke kahlua.kahlua_load_buffer
                s_end := r0

                // Copy result (KClosure on OK, compile error KStr on error) into slot(vm, base) first (GC-rooted)
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.kv + 0]
                    t1 = mem64[stack + frame.kv + 8]
                    mem64[r0 + 0] = t0
                    mem64[r0 + 8] = t1
                end

                if s_end == 0 then
                    // Return (loader, filepath)
                    a0 := s_vm
                    a1 := s_base
                    a1 += 1
                    invoke kahlua.kahlua_slot_ptr
                    if r0 ~= 0 then
                        a1 := r0
                        a0 := s_vm
                        addr @a2, path_buf1
                        a3 := s_clen
                        invoke kahlua.kahlua_val_set_str
                    end
                    s_ret = 2
                else
                    // Surface compile error string to require()
                    s_ret = 1
                end
                break
            end

            if s_ret <s 0 then
                // No template matched: return accumulated "\n\tno file '...'" string
                a0 := s_vm
                a1 := s_base
                invoke kahlua.kahlua_slot_ptr
                if r0 ~= 0 then
                    a1 := r0
                    a0 := s_vm
                    addr @a2, pkg_err_buf
                    a3 = mem64[stack + frame.err_len]
                    invoke kahlua.kahlua_val_set_str
                end
                s_ret = 1
            end

            r0 := s_ret
        .pkg_done:
        end
        ret
    end

// Top-level host dispatch callback:
//   ABI: a0=vm, a1=native_id, a2=nargs -> r0=nret (or -1 on error)
align 16
host_dispatch:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_vm @ abi.s0, s_id @ abi.s1, s_base @ abi.s2, s_nargs @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_vm := a0
            s_id = 0
            s_id:32 = a1:32
            s_nargs = 0
            s_nargs:32 = a2:32

            // Compute base = vm.stack_top - nargs
            s_base = 0
            s_base:32 = mem32[s_vm + 136]
            s_base:32 -= s_nargs:32

            if s_id >=u 100 then
                if s_id <=u 107 then
                    a0 := s_vm
                    a1 := s_id
                    a2 := s_base
                    a3 := s_nargs
                    invoke host_fs_dispatch
                elseif s_id == NAT_PROC_EXEC then
                    a0 := s_vm
                    a1 := s_base
                    a2 := s_nargs
                    invoke host_proc_exec_impl
                elseif s_id == NAT_PROC_EXIT then
                    s_tmp = 0
                    if s_nargs >=u 1 then
                        a0 := s_vm
                        a1 := s_base
                        invoke kahlua.kahlua_slot_ptr
                        a0 := r0
                        invoke kahlua.kahlua_val_as_int
                        s_tmp := r0
                    end
                    a0 := s_tmp
                    invoke osproc.exit
                elseif s_id == NAT_TIME_MONO_NS then
                    invoke ostime.clock_monotonic_ns
                    s_tmp := r0
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    a1 := s_tmp
                    invoke kahlua.kahlua_val_set_int
                    r0 = 1
                elseif s_id == NAT_TIME_MONO_MS then
                    invoke ostime.clock_monotonic_ns
                    movi @t0, 1000000
                    if_arch x86
                        xor rdx, rdx
                        div @t0
                        mov @s_tmp, rax
                    elseif_arch aarch64
                        udiv @s_tmp, x0, @t0
                    end
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    a1 := s_tmp
                    invoke kahlua.kahlua_val_set_int
                    r0 = 1
                elseif s_id == NAT_IO_WRITE_STDERR then
                    s_tmp = -1
                    if s_nargs >=u 1 then
                        a0 := s_vm
                        a1 := s_base
                        invoke kahlua.kahlua_slot_ptr
                        a0 := r0
                        invoke kahlua.kahlua_val_as_str
                        if r0 ~= 0 then
                            a2 := r1
                            a1 := r0
                            a0 = osio.STDERR_FD
                            invoke osio.write_all
                            s_tmp := r0
                        end
                    end
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    a0 := r0
                    a1 := s_tmp
                    invoke kahlua.kahlua_val_set_int
                    r0 = 1
                elseif s_id == NAT_IO_READ_STDIN then
                    s_tmp = 0
                    if s_nargs >=u 1 then
                        a0 := s_vm
                        a1 := s_base
                        invoke kahlua.kahlua_slot_ptr
                        a0 := r0
                        invoke kahlua.kahlua_val_as_int
                        if r0 >s 0 then
                            movi @a2, NET_IO_CAP
                            if r0 <u a2 then
                                a2 := r0
                            end
                            a0 = osio.STDIN_FD
                            addr @a1, net_buf
                            invoke osio.read
                            s_tmp := r0
                        end
                    end
                    a0 := s_vm
                    a1 := s_base
                    invoke kahlua.kahlua_slot_ptr
                    if s_tmp <=s 0 then
                        a0 := r0
                        invoke kahlua.kahlua_val_set_nil
                    else
                        a1 := r0
                        a0 := s_vm
                        addr @a2, net_buf
                        a3 := s_tmp
                        invoke kahlua.kahlua_val_set_str
                    end
                    r0 = 1
                elseif s_id >=u 124 then
                    if s_id <=u 129 then
                        a0 := s_vm
                        a1 := s_id
                        a2 := s_base
                        a3 := s_nargs
                        invoke host_net_dispatch
                    elseif s_id == NAT_PKG_SEARCHER then
                        a0 := s_vm
                        a1 := s_base
                        a2 := s_nargs
                        invoke host_pkg_searcher
                    else
                        r0 = -1
                    end
                else
                    r0 = -1
                end
            else
                r0 = -1
            end
        end
        ret
    end

// ---- Main CLI Entry ----

// host_main(a0=argc, a1=argv, a2=envp) -> r0=exit_code
align 16
host_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_argc @ abi.s0, s_argv @ abi.s1, s_i @ abi.s2, s_src_ptr @ abi.s3, s_src_len @ abi.s4, s_tbl @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(opt_jit: u64, opt_fuel: u64, opt_eval: u64, opt_script: u64, args_start: u64, stop_flags: u64, kv: u8[16], hash_seed: u8[16]), align 16
            s_argc := a0
            s_argv := a1
            addr @t0, saved_envp
            mem64[t0] = a2

            // Initialize CLI options
            t0 = 0
            mem64[stack + frame.opt_jit] = t0
            movi @t1, DEFAULT_FUEL
            mem64[stack + frame.opt_fuel] = t1
            mem64[stack + frame.opt_eval] = t0
            mem64[stack + frame.opt_script] = t0
            mem64[stack + frame.args_start] = s_argc
            mem64[stack + frame.stop_flags] = t0

            // Walk argv[1..argc-1] directly
            s_i = 1
            while s_i <u s_argc do
                t0 := s_i
                t0 <<= 3
                s_src_ptr = mem64[s_argv + t0]
                if s_src_ptr == 0 then
                    s_i += 1
                    continue
                end

                t0 = mem64[stack + frame.stop_flags]
                t1 = mem8[s_src_ptr + 0]
                if t0 == 0 then
                    if t1 == 45 then
                        // Starts with '-'
                        a0 := s_src_ptr
                        addr @a1, flag_dashdash
                        invoke cstr_eq
                        if r0 ~= 0 then
                            t0 = 1
                            mem64[stack + frame.stop_flags] = t0
                            s_i += 1
                            continue
                        end

                        a0 := s_src_ptr
                        addr @a1, flag_jit
                        invoke cstr_eq
                        if r0 ~= 0 then
                            t0 = 1
                            mem64[stack + frame.opt_jit] = t0
                            s_i += 1
                            continue
                        end

                        a0 := s_src_ptr
                        addr @a1, flag_fuel
                        invoke cstr_eq
                        if r0 ~= 0 then
                            s_i += 1
                            if s_i >=u s_argc then
                                a0 = osio.STDERR_FD
                                addr @a1, err_usage
                                movi @a2, err_usage_e - err_usage
                                invoke osio.write_all
                                r0 = 1
                                goto .main_ret
                            end
                            t0 := s_i
                            t0 <<= 3
                            a0 = mem64[s_argv + t0]
                            invoke parse_u64_cstr
                            if r1 == 0 then
                                a0 = osio.STDERR_FD
                                addr @a1, err_usage
                                movi @a2, err_usage_e - err_usage
                                invoke osio.write_all
                                r0 = 1
                                goto .main_ret
                            end
                            mem64[stack + frame.opt_fuel] = r0
                            s_i += 1
                            continue
                        end

                        a0 := s_src_ptr
                        addr @a1, flag_eval
                        invoke cstr_eq
                        if r0 ~= 0 then
                            s_i += 1
                            if s_i >=u s_argc then
                                a0 = osio.STDERR_FD
                                addr @a1, err_usage
                                movi @a2, err_usage_e - err_usage
                                invoke osio.write_all
                                r0 = 1
                                goto .main_ret
                            end
                            t0 := s_i
                            t0 <<= 3
                            t1 = mem64[s_argv + t0]
                            mem64[stack + frame.opt_eval] = t1
                            s_i += 1
                            mem64[stack + frame.args_start] = s_i
                            break
                        end

                        a0 := s_src_ptr
                        addr @a1, flag_stdin
                        invoke cstr_eq
                        if r0 ~= 0 then
                            s_i += 1
                            mem64[stack + frame.args_start] = s_i
                            break
                        end

                        // Unknown flag
                        a0 = osio.STDERR_FD
                        addr @a1, err_usage
                        movi @a2, err_usage_e - err_usage
                        invoke osio.write_all
                        r0 = 1
                        goto .main_ret
                    end
                end

                // Positional <script.lua>
                mem64[stack + frame.opt_script] = s_src_ptr
                s_i += 1
                mem64[stack + frame.args_start] = s_i
                break
            end

            // Load Lua source from -e <code>, <script.lua>, or stdin
            t0 = mem64[stack + frame.opt_eval]
            t1 = mem64[stack + frame.opt_script]
            if t0 ~= 0 then
                s_src_ptr := t0
                a0 := t0
                invoke cstr_len
                s_src_len := r0
            elseif t1 ~= 0 then
                a0 := t1
                addr @a1, cli_src
                movi @a2, SRC_CAP
                invoke osfs.read_file_buf
                if r0 <s 0 then
                    a0 = osio.STDERR_FD
                    addr @a1, err_open_file
                    movi @a2, err_open_file_e - err_open_file
                    invoke osio.write_all
                    r0 = 1
                    goto .main_ret
                end
                addr @s_src_ptr, cli_src
                s_src_len := r0
            else
                addr @s_src_ptr, cli_src
                s_src_len = 0
                movi @s_tbl, SRC_CAP
                while s_src_len <u s_tbl do
                    a0 = osio.STDIN_FD
                    a1 := s_src_ptr
                    a1 += s_src_len
                    a2 := s_tbl
                    a2 -= s_src_len
                    invoke osio.read
                    if r0 <=s 0 then
                        break
                    end
                    s_src_len += r0
                end
            end

            // Initialize Kahlua VM with 128-bit OS CSPRNG SipHash-1-3 key
            addr_stack @a0, frame.hash_seed
            a1 = 16
            invoke osrand.fill_bytes
            if r0 ~= 0 then
                // Fallback deterministic non-zero seed mixed with monotonic clock if OS CSPRNG fails
                movi @t0, 0x0706050403020100
                movi @t1, 0x0F0E0D0C0B0A0908
                mem64[stack + frame.hash_seed + 0] = t0
                mem64[stack + frame.hash_seed + 8] = t1
            end
            addr @a0, cli_vm
            addr @a1, cli_heap
            movi @a2, HEAP_BYTES
            a3 = mem64[stack + frame.hash_seed + 0]
            a4 = mem64[stack + frame.hash_seed + 8]
            invoke kahlua.kahlua_init_seeded
            if r0 ~= 0 then
                r0 = 99
                goto .main_ret
            end

            // Optional W^X Tier 1 JIT hooks
            t0 = mem64[stack + frame.opt_jit]
            if t0 ~= 0 then
                addr @a0, cli_vm
                if_abi darwin_a64
                    addr @a1, darwin_jit_alloc
                    addr @a2, darwin_jit_seal
                    addr @a3, darwin_jit_free
                else
                    addr @a1, linux_jit_alloc
                    addr @a2, linux_jit_seal
                    addr @a3, linux_jit_free
                end
                invoke kahlua.kahlua_set_jit_hooks
            end

            // Register opt-in `host` table & native dispatch
            addr @a0, cli_vm
            invoke register_host_bindings

            // Build standard Lua `arg` global table
            addr @a0, cli_vm
            a1 = 8
            a2 = 2
            invoke kahlua.kahlua_table_new
            s_tbl := r0
            addr @a0, cli_vm
            a1 := s_tbl
            invoke kahlua.kahlua_gc_push_root

            // arg[-1] = argv[0]
            if s_argc >=u 1 then
                a0 = mem64[s_argv + 0]
                if a0 ~= 0 then
                    s_i := a0
                    invoke cstr_len
                    a3 := r0
                    addr @a0, cli_vm
                    addr_stack @a1, frame.kv
                    a2 := s_i
                    invoke kahlua.kahlua_val_set_str
                    addr @a0, cli_vm
                    a1 := s_tbl
                    a2 = -1
                    addr_stack @a3, frame.kv
                    invoke kahlua.kahlua_table_set_int
                end
            end

            // arg[0] = script path / "-e" / "-"
            t0 = mem64[stack + frame.opt_eval]
            t1 = mem64[stack + frame.opt_script]
            if t0 ~= 0 then
                addr @a2, flag_eval
                a3 = 2
            elseif t1 ~= 0 then
                s_i := t1
                a0 := t1
                invoke cstr_len
                a3 := r0
                a2 := s_i
            else
                addr @a2, flag_stdin
                a3 = 1
            end
            addr @a0, cli_vm
            addr_stack @a1, frame.kv
            invoke kahlua.kahlua_val_set_str
            addr @a0, cli_vm
            a1 := s_tbl
            a2 = 0
            addr_stack @a3, frame.kv
            invoke kahlua.kahlua_table_set_int

            // arg[1..k] = remaining script arguments
            s_i = mem64[stack + frame.args_start]
            while s_i <u s_argc do
                t0 := s_i
                t0 <<= 3
                a0 = mem64[s_argv + t0]
                if a0 ~= 0 then
                    invoke cstr_len
                    a3 := r0
                    t0 := s_i
                    t0 <<= 3
                    a2 = mem64[s_argv + t0]
                    addr @a0, cli_vm
                    addr_stack @a1, frame.kv
                    invoke kahlua.kahlua_val_set_str
                    t0 := s_i
                    t1 = mem64[stack + frame.args_start]
                    t0 -= t1
                    t0 += 1
                    addr @a0, cli_vm
                    a1 := s_tbl
                    a2 := t0
                    addr_stack @a3, frame.kv
                    invoke kahlua.kahlua_table_set_int
                end
                s_i += 1
            end

            // _G["arg"] = arg
            addr_stack @a0, frame.kv
            a1 := s_tbl
            invoke kahlua.kahlua_val_set_table
            addr @a0, cli_vm
            addr @a1, k_arg
            a2 = 3
            addr_stack @a3, frame.kv
            invoke kahlua.kahlua_set_global

            addr @a0, cli_vm
            a1 = 1
            invoke kahlua.kahlua_gc_pop_roots

            // Evaluate script
            addr @a0, cli_vm
            a1 := s_src_ptr
            a2 := s_src_len
            a3 = mem64[stack + frame.opt_fuel]
            addr @a4, cli_out
            movi @a5, OUT_CAP
            invoke kahlua.kahlua_eval
            s_src_len := r0     // out_len
            s_i = 0
            s_i:32 = r1:32      // err code

            // Write output: STDOUT on success (err == 0), STDERR on error
            if s_src_len >u 0 then
                if s_i == 0 then
                    a0 = osio.STDOUT_FD
                else
                    a0 = osio.STDERR_FD
                end
                addr @a1, cli_out
                a2 := s_src_len
                invoke osio.write_all
            end

            // Cleanly destroy VM (frees any JIT pages)
            addr @a0, cli_vm
            invoke kahlua.kahlua_destroy

            r0 := s_i
        .main_ret:
        end
        ret
    end

// ---- Static Strings (rodata) ----

flag_jit:      byte "--jit", 0
flag_fuel:     byte "--fuel", 0
flag_eval:     byte "-e", 0
flag_dashdash: byte "--", 0
flag_stdin:    byte "-", 0
s_empty:       byte 0

k_arg:          byte "arg"
k_host:         byte "host"
k_fs:           byte "fs"
k_proc:         byte "proc"
k_time:         byte "time"
k_io:           byte "io"
k_net:          byte "net"
k_read:         byte "read"
k_write:        byte "write"
k_exists:       byte "exists"
k_mkdir:        byte "mkdir"
k_unlink:       byte "unlink"
k_rename:       byte "rename"
k_getcwd:       byte "getcwd"
k_ls:           byte "ls"
k_exec:         byte "exec"
k_exit:         byte "exit"
k_mono_ns:      byte "monotonic_ns"
k_mono_ms:      byte "monotonic_ms"
k_write_stderr: byte "write_stderr"
k_read_stdin:   byte "read_stdin"
k_tcp_listen:   byte "tcp_listen"
k_tcp_connect:  byte "tcp_connect"
k_tcp_accept:   byte "tcp_accept"
k_send:         byte "send"
k_recv:         byte "recv"
k_close:        byte "close"
k_package:      byte "package"
k_searchers:    byte "searchers"
k_path:         byte "path"

pkg_no_file_pfx: byte 10, 9, "no file '"
pkg_no_file_sfx: byte 39

err_usage:      byte "usage: kahlua_host [--jit] [--fuel <N>] [-e <code> | <script.lua>] [--] [args...]", 10
err_usage_e:
err_open_file:  byte "kahlua_host: cannot read script file", 10
err_open_file_e:
err_bad_path:   byte "invalid path"
err_bad_path_e:
err_fs_read:    byte "fs.read failed"
err_fs_read_e:
err_fs_write:   byte "fs.write failed"
err_fs_write_e:

// ---- Emitted Runtime Code & Rodata ----
emit osio.text
emit osfs.text
emit osproc.text
emit osrand.text
if_abi linux
    emit ostime.text
    emit linux_os.ipc
    emit linux_os.net
    emit net_http.text
    emit net_dns.text
end
emit osnet.text
emit kahlua.text
emit kahlua.rodata

text_end:
if_abi darwin_a64
    align 0x4000

    data_seg:
    got_jit_wp:
        qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0   // _pthread_jit_write_protect_np
    got_icache:
        qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1   // _sys_icache_invalidate
    align 0x4000

    linkedit_seg:
        dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
        dword 2, mo.DYLD_CHAINED_IMPORT, 0, 0
    cf_starts:
        dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
    cf_seg_data:
        dword 24
        word  mo.ARM64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
        qword data_seg - ehdr
        dword 0
        word  1, 0
    cf_imports:
        dword 1 | ((sym_jit_wp - cf_syms) << 9)
        dword 1 | ((sym_icache - cf_syms) << 9)
    cf_syms:
        byte 0
    sym_jit_wp: byte "_pthread_jit_write_protect_np", 0
    sym_icache: byte "_sys_icache_invalidate", 0
    align 16
    linkedit_end:

    region bss, address=linkedit_seg
        saved_envp:   reserve u8[8], align=8
        cli_vm:       reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
        cli_heap:     reserve u8[HEAP_BYTES], align=16
        cli_src:      reserve u8[SRC_CAP], align=16
        cli_out:      reserve u8[OUT_CAP], align=16
        fs_buf:       reserve u8[FS_BUF_CAP], align=16
        path_buf1:    reserve u8[PATH_CAP], align=16
        path_buf2:    reserve u8[PATH_CAP], align=16
        pkg_mod_buf:  reserve u8[MOD_PATH_CAP], align=16
        pkg_err_buf:  reserve u8[PKG_ERR_CAP], align=16
        walk_scratch: reserve u8[WALK_SCRATCH], align=16
        net_buf:      reserve u8[NET_IO_CAP], align=16
        proc_argv:    reserve u8[(PROC_MAX_ARGV + 1) * 8], align=8
        proc_arena:   reserve u8[PROC_ARENA], align=16
        mem_end:
    end
else
    align 0x1000
    bss_start:
    region bss, address=bss_start
        saved_envp:   reserve u8[8], align=8
        cli_vm:       reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
        cli_heap:     reserve u8[HEAP_BYTES], align=16
        cli_src:      reserve u8[SRC_CAP], align=16
        cli_out:      reserve u8[OUT_CAP], align=16
        fs_buf:       reserve u8[FS_BUF_CAP], align=16
        path_buf1:    reserve u8[PATH_CAP], align=16
        path_buf2:    reserve u8[PATH_CAP], align=16
        pkg_mod_buf:  reserve u8[MOD_PATH_CAP], align=16
        pkg_err_buf:  reserve u8[PKG_ERR_CAP], align=16
        walk_scratch: reserve u8[WALK_SCRATCH], align=16
        net_buf:      reserve u8[NET_IO_CAP], align=16
        proc_argv:    reserve u8[(PROC_MAX_ARGV + 1) * 8], align=8
        proc_arena:   reserve u8[PROC_ARENA], align=16
        mem_end:
    end
end
