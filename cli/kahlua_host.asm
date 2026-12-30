// cli/kahlua_host.asm — Standalone Cross-OS Kahlua Host CLI (sysv_x64, darwin_x64, win64_x64, aapcs64, darwin_a64, win64_a64)
// Opt-in host CLI completely separate from freestanding kahlua/lib.asm.
//
// Usage:
//   kahlua_host [--jit] [--fuel <N>] [-e <code> | <script.lua|script.kbc>] [--] [args...]
//   kahlua_host --check|-p [-e <code> | <file1> [<file2> ...]]
//   kahlua_host --compile|-c [-s|--strip] [-l|--list|-ll] [-o <out.kbc>] [-e <code> | <file>]
//   kahlua_host -l|--list|-ll [-l] [-s] [-o <out.kbc>] [-e <code> | <file>]
//
// Exposes:
//   - Standard Lua `arg` table (`arg[-1]` = argv[0], `arg[0]` = script/"-e"/"-", `arg[1..k]` = script args)
//   - Opt-in `host` table (`host.fs`, `host.proc`, `host.time`, `host.io`, `host.net`)

if_abi darwin
    org 0x100000000
    import "std/macho64_exe.asm" as mo_exe
elseif_abi win64
    org 0
    import "std/abi/pe64.asm" as pe
    import "std/pe64_exe.asm" as pe_exe
else
    org 0x400000
    import "std/elf64_exe.asm" as elf_exe
end
import "std/os/io.asm" as osio
import "std/os/fs.asm" as osfs
import "std/os/proc.asm" as osproc
import "std/os/net.asm" as osnet
import "std/os/time.asm" as ostime
import "std/os/vm.asm" as osvm
import "std/crypto/random.asm" as osrand
import "kahlua/lib.asm" as kahlua

HEAP_BYTES     = 4194304    // 4 MiB GC heap
JIT_SLAB_BYTES = 262144     // 256 KiB bounded LRU W^X code-cache slab
SRC_CAP        = 1048576    // 1 MiB max script source
OUT_CAP        = 262144     // 256 KiB captured output buffer
DEFAULT_FUEL   = 500000000  // 500M instructions default fuel budget
FS_BUF_CAP     = 1048576    // 1 MiB file read / proc capture buffer
PATH_CAP       = 4096       // 4 KiB NUL-terminated path scratch
MOD_PATH_CAP   = 1024       // 1 KiB module path scratch ('.' -> '/')
PKG_ERR_CAP    = 4096       // 4 KiB accumulated package.searchers error buffer
WALK_SCRATCH   = 16384      // 16 KiB DirWalker scratch
NET_IO_CAP     = 65536      // 64 KiB stdin / socket recv buffer
PROC_MAX_ARGV  = 32         // max argv entries for host.proc.exec
PROC_ARENA     = 16384      // 16 KiB NUL-terminated argv string arena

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
if_abi darwin
    emit mo_exe.hdr_libsystem_bss(entry=mo_exe._start, base=ehdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=mem_end - linkedit_seg)
    emit mo_exe.start_main(entry_fn=host_main)
elseif_abi win64
    emit pe_exe.headers(machine=pe.PE_HOST_MACHINE, entry=_start, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=((mem_end - data_start) + 0xFFF) & ~0xFFF, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)
    text_start:
    align 16
    _start:
        if_arch aarch64
            mov x0, 0
            mov x1, 0
            mov x2, 0
            mov x9, sp
            and x9, x9, -16
            mov sp, x9
            bl host_main
            bl osproc.exit
        else
            xor ecx, ecx
            xor edx, edx
            xor r8d, r8d
            and rsp, -16
            sub rsp, 32
            call host_main
            mov rcx, rax
            call osproc.exit
        end
else
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
    _start:
        emit elf_exe.start_main(entry_fn=host_main)
end

// ---- Contracts ----

contract host_jit_alloc
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_net 0
end

contract host_jit_write_begin
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_net 0
end

contract host_jit_seal
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_net 0
end

contract host_jit_free
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_net 0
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
    clobbers  abi.volatile, flags
    stack_net 0
end

contract set_nil_err
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract register_host_bindings
    inputs    abi.arg0
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract host_fs_dispatch
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract host_proc_exec_impl
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract host_net_dispatch
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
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
    clobbers  abi.volatile, flags
    stack_net 0
end

contract host_dispatch
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract classify_flag
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract read_input_source
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile, flags
    stack_net 0
end

contract format_chunk_name
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract print_tool_err
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.volatile, flags
    stack_net 0
end

contract init_cli_vm
    inputs    none
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract tool_load_one
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract tool_disasm_kv
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract tool_dump_kbc1_kv
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

contract host_main
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

// ---- Portable 6-ABI W^X JIT Slab Host Adapters (wrapping std/os/vm.asm) ----

align 16
host_jit_alloc:
    do
        frame save abi.lr, align 16
            invoke osvm.jit_alloc
        end
        ret
    end

if_abi darwin
    align 16
    host_jit_write_begin:
        do
            let a2 @ abi.arg2
            frame save abi.lr, align 16
                addr @a2, data_seg
                invoke osvm.jit_write_begin
            end
            ret
        end

    align 16
    host_jit_seal:
        do
            let a0 @ abi.arg0, a2 @ abi.arg2, r0 @ abi.ret0, s_ptr @ abi.s0
            frame save abi.lr, abi.s0, align 16
                s_ptr := a0
                addr @a2, data_seg
                invoke osvm.jit_seal
                if r0 == 0 then
                    r0 := s_ptr
                else
                    r0 = 0
                end
            end
            ret
        end
else
    align 16
    host_jit_write_begin:
        do
            let a2 @ abi.arg2
            frame save abi.lr, align 16
                a2 = 0
                invoke osvm.jit_write_begin
            end
            ret
        end

    align 16
    host_jit_seal:
        do
            let a0 @ abi.arg0, a2 @ abi.arg2, r0 @ abi.ret0, s_ptr @ abi.s0
            frame save abi.lr, abi.s0, align 16
                s_ptr := a0
                a2 = 0
                invoke osvm.jit_seal
                if r0 == 0 then
                    r0 := s_ptr
                else
                    r0 = 0
                end
            end
            ret
        end
end

align 16
host_jit_free:
    do
        frame save abi.lr, align 16
            invoke osvm.jit_free
        end
        ret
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
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(opts: u8[72], args_ok: u64, arg_ptr: u64), align 16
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
                    // Zero SpawnIoOpts (72 bytes) and configure stdout capture
                    t0 = 0
                    mem64[stack + frame.opts + 0] = t0
                    mem64[stack + frame.opts + 8] = t0
                    addr @t1, fs_buf
                    mem64[stack + frame.opts + 16] = t1
                    movi @t1, FS_BUF_CAP
                    mem64[stack + frame.opts + 24] = t1
                    mem64[stack + frame.opts + 32] = t0
                    mem64[stack + frame.opts + 40] = t0
                    mem64[stack + frame.opts + 48] = t0
                    mem64[stack + frame.opts + 56] = t0
                    mem64[stack + frame.opts + 64] = t0
                    a0 := s_exe
                    addr @a1, proc_argv
                    addr @t0, saved_envp
                    a2 = mem64[t0]
                    addr_stack @a3, frame.opts
                    invoke osproc.spawn_io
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
                        s_off = mem64[stack + frame.opts + 48]
                        s_i = 0
                        s_i:32 = mem32[stack + frame.opts + 64]
                        s_i = sext32(s_i)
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

// ---- CLI Tool Helpers (luac replacement: --check, --compile, -l) ----

// classify_flag(a0=arg_cstr) -> r0=flag_id
// 0=unknown, 1=--, 2=--jit, 3=--fuel, 4=-e, 5=-,
// 6=--check|-p, 7=--compile|-c, 8=-o, 9=-s|--strip, 10=-l|--list, 11=-ll
align 16
classify_flag:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_arg @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_arg := a0

            a0 := s_arg
            addr @a1, flag_dashdash
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 1
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_jit
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 2
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_fuel
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 3
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_eval
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 4
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_stdin
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 5
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_check
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 6
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_p
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 6
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_compile
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 7
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_c
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 7
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_o
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 8
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_strip
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 9
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_s
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 9
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_list
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 10
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_l
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 10
                goto .cf_ret
            end

            a0 := s_arg
            addr @a1, flag_ll
            invoke cstr_eq
            if r0 ~= 0 then
                r0 = 11
                goto .cf_ret
            end

            r0 = 0
        .cf_ret:
        end
        ret
    end

// read_input_source(a0=path_or_0, a1=eval_str_or_0, a2=out_dyn_cap_ptr) -> (r0=ptr, r1=len)
// Writes dyn_cap (0 if static/eval, >0 if allocated via osvm.alloc_rw/remap) to mem64[a2].
// On error: *out_dyn_cap = 0, returns (0, -1).
align 16
read_input_source:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_path @ abi.s0, s_eval @ abi.s1, s_out_cap @ abi.s2
        let s_buf @ abi.s3, s_len @ abi.s4, s_cap @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_path := a0
            s_eval := a1
            s_out_cap := a2
            t0 = 0
            mem64[s_out_cap] = t0

            if s_eval ~= 0 then
                a0 := s_eval
                invoke cstr_len
                r1 := r0
                r0 := s_eval
            elseif s_path ~= 0 then
                a0 := s_path
                invoke osfs.file_size
                if r0 <s 0 then
                    r0 = 0
                    r1 = -1
                else
                    s_len := r0
                    movi @t0, SRC_CAP - 1
                    if s_len <=u t0 then
                        a0 := s_path
                        addr @a1, cli_src
                        movi @a2, SRC_CAP
                        invoke osfs.read_file_buf
                        if r0 <s 0 then
                            r0 = 0
                            r1 = -1
                        else
                            r1 := r0
                            addr @r0, cli_src
                        end
                    else
                        s_cap := s_len
                        s_cap += 1
                        a0 := s_cap
                        invoke osvm.alloc_rw
                        if r0 == 0 then
                            r0 = 0
                            r1 = -1
                        else
                            s_buf := r0
                            a0 := s_path
                            a1 := s_buf
                            a2 := s_cap
                            invoke osfs.read_file_buf
                            if r0 <s 0 then
                                a0 := s_buf
                                a1 := s_cap
                                invoke osvm.free
                                r0 = 0
                                r1 = -1
                            else
                                mem64[s_out_cap] = s_cap
                                r1 := r0
                                r0 := s_buf
                            end
                        end
                    end
                end
            else
                // Read stdin into cli_src, growing dynamically via osvm if full
                addr @s_buf, cli_src
                s_len = 0
                movi @s_cap, SRC_CAP
                while s_len == s_len do
                    if s_len == s_cap then
                        t1 := s_cap
                        t1 <<= 1
                        if t1 <=u s_cap then
                            t0 = mem64[s_out_cap]
                            if t0 ~= 0 then
                                a0 := s_buf
                                a1 := s_cap
                                invoke osvm.free
                                t0 = 0
                                mem64[s_out_cap] = t0
                            end
                            r0 = 0
                            r1 = -1
                            goto .ris_ret
                        end
                        t0 = mem64[s_out_cap]
                        if t0 == 0 then
                            a0 := t1
                            invoke osvm.alloc_rw
                            if r0 == 0 then
                                r0 = 0
                                r1 = -1
                                goto .ris_ret
                            end
                            t0 = 0
                            while t0 <u s_len do
                                t1 = mem64[s_buf + t0]
                                mem64[r0 + t0] = t1
                                t0 += 8
                            end
                            s_buf := r0
                            s_cap <<= 1
                            mem64[s_out_cap] = s_cap
                        else
                            a0 := s_buf
                            a1 := s_cap
                            a2 := t1
                            invoke osvm.remap
                            if r0 == 0 then
                                a0 := s_buf
                                a1 := s_cap
                                invoke osvm.free
                                t0 = 0
                                mem64[s_out_cap] = t0
                                r0 = 0
                                r1 = -1
                                goto .ris_ret
                            end
                            s_buf := r0
                            s_cap <<= 1
                            mem64[s_out_cap] = s_cap
                        end
                    end
                    a0 = osio.STDIN_FD
                    a1 := s_buf
                    a1 += s_len
                    a2 := s_cap
                    a2 -= s_len
                    invoke osio.read
                    if r0 <=s 0 then
                        break
                    end
                    s_len += r0
                end
                r0 := s_buf
                r1 := s_len
            end
        .ris_ret:
        end
        ret
    end

// format_chunk_name(a0=path_or_0, a1=eval_str_or_0) -> (r0=cname_ptr, r1=cname_len)
// Uses path_buf2 for `@<path>` (clamped to PATH_CAP).
align 16
format_chunk_name:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        if a1 ~= 0 then
            addr @r0, cname_cmdline
            movi @r1, cname_cmdline_e - cname_cmdline
        elseif a0 == 0 then
            addr @r0, cname_stdin
            movi @r1, cname_stdin_e - cname_stdin
        else
            addr @a2, path_buf2
            t0 = 64        // '@'
            mem8[a2 + 0] = t0
            a2 += 1
            a3 = 0
            movi @t1, PATH_CAP - 1
            while a3 <u t1 do
                t0 = mem8[a0 + a3]
                if t0 == 0 then
                    break
                end
                mem8[a2 + a3] = t0
                a3 += 1
            end
            addr @r0, path_buf2
            r1 := a3
            r1 += 1
        end
        ret
    end

// print_tool_err(a0=path_or_0, a1=eval_str_or_0, a2=err_ptr, a3=err_len)
// Prints `<label>: <err_str>\n` to STDERR_FD.
align 16
print_tool_err:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let s_path @ abi.s0, s_eval @ abi.s1, s_err_ptr @ abi.s2, s_err_len @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_path := a0
            s_eval := a1
            s_err_ptr := a2
            s_err_len := a3

            if s_eval ~= 0 then
                a0 = osio.STDERR_FD
                addr @a1, lbl_cmdline
                movi @a2, lbl_cmdline_e - lbl_cmdline
                invoke osio.write_all
            elseif s_path ~= 0 then
                a0 := s_path
                invoke cstr_len
                a2 := r0
                a0 = osio.STDERR_FD
                a1 := s_path
                invoke osio.write_all
            else
                a0 = osio.STDERR_FD
                addr @a1, lbl_stdin
                movi @a2, lbl_stdin_e - lbl_stdin
                invoke osio.write_all
            end

            a0 = osio.STDERR_FD
            addr @a1, str_colon_sp
            a2 = 2
            invoke osio.write_all

            if s_err_ptr ~= 0 then
                if s_err_len >u 0 then
                    a0 = osio.STDERR_FD
                    a1 := s_err_ptr
                    a2 := s_err_len
                    invoke osio.write_all
                else
                    a0 = osio.STDERR_FD
                    addr @a1, err_unknown
                    movi @a2, err_unknown_e - err_unknown
                    invoke osio.write_all
                end
            else
                a0 = osio.STDERR_FD
                addr @a1, err_unknown
                movi @a2, err_unknown_e - err_unknown
                invoke osio.write_all
            end

            a0 = osio.STDERR_FD
            addr @a1, str_nl
            a2 = 1
            invoke osio.write_all
        end
        ret
    end

// init_cli_vm() -> r0=0 on ok, non-zero on failure
align 16
init_cli_vm:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, locals(hash_seed: u8[16]), align 16
            addr_stack @a0, frame.hash_seed
            a1 = 16
            invoke osrand.fill_bytes
            if r0 ~= 0 then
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
        end
        ret
    end

// tool_load_one(a0=path_or_0, a1=eval_str_or_0, a2=kv_ptr) -> r0=0 on ok, 1 on error
// Reads input, formats chunk name, loads via kahlua_load_buffer into *kv_ptr, frees dyn buf.
align 16
tool_load_one:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_path @ abi.s0, s_eval @ abi.s1, s_kv @ abi.s2
        let s_src_ptr @ abi.s3, s_src_len @ abi.s4, s_rc @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(dyn_cap: u64), align 16
            s_path := a0
            s_eval := a1
            s_kv := a2

            a0 := s_path
            a1 := s_eval
            addr_stack @a2, frame.dyn_cap
            invoke read_input_source
            s_src_ptr := r0
            s_src_len := r1
            if s_src_len <s 0 then
                a0 := s_path
                a1 := s_eval
                addr @a2, err_cannot_read
                movi @a3, err_cannot_read_e - err_cannot_read
                invoke print_tool_err
                r0 = 1
                goto .tlo_ret
            end

            a0 := s_path
            a1 := s_eval
            invoke format_chunk_name
            a3 := r0
            a4 := r1
            addr @a0, cli_vm
            a1 := s_src_ptr
            a2 := s_src_len
            a5 := s_kv
            invoke kahlua.kahlua_load_buffer
            s_rc = 0
            s_rc:32 = r0:32

            t0 = mem64[stack + frame.dyn_cap]
            if t0 ~= 0 then
                a0 := s_src_ptr
                a1 := t0
                invoke osvm.free
            end

            if s_rc ~= 0 then
                a0 := s_kv
                invoke kahlua.kahlua_val_as_str
                a3 := r1
                a2 := r0
                a0 := s_path
                a1 := s_eval
                invoke print_tool_err
                r0 = 1
            else
                r0 = 0
            end
        .tlo_ret:
        end
        ret
    end

// tool_disasm_kv(a0=kv_ptr, a1=opt_list) -> r0=0 on ok, 1 on error
// Disassembles closure in *kv_ptr to STDOUT_FD (verbose=1 if opt_list >= 2 else 0).
align 16
tool_disasm_kv:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_kv @ abi.s0, s_verbose @ abi.s1, s_sz @ abi.s2, s_buf @ abi.s3, s_dyn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_kv := a0
            if a1 >=u 2 then
                s_verbose = 1
            else
                s_verbose = 0
            end

            // Pass 1: query exact byte size
            addr @a0, cli_vm
            a1 := s_kv
            a2 := s_verbose
            a3 = 0
            a4 = 0
            invoke kahlua.kahlua_disasm_proto
            t0 = 0
            t0:32 = r1:32
            if t0 ~= 0 then
                r0 = 1
                goto .dis_ret
            end
            s_sz := r0
            if s_sz == 0 then
                r0 = 0
                goto .dis_ret
            end

            // Choose cli_out or dynamic buffer
            s_dyn = 0
            movi @t0, OUT_CAP
            if s_sz <=u t0 then
                addr @s_buf, cli_out
            else
                a0 := s_sz
                invoke osvm.alloc_rw
                if r0 == 0 then
                    r0 = 1
                    goto .dis_ret
                end
                s_buf := r0
                s_dyn := s_sz
            end

            // Pass 2: render disassembly and write to STDOUT
            addr @a0, cli_vm
            a1 := s_kv
            a2 := s_verbose
            a3 := s_buf
            a4 := s_sz
            invoke kahlua.kahlua_disasm_proto
            t0 = 0
            t0:32 = r1:32
            if t0 ~= 0 then
                if s_dyn ~= 0 then
                    a0 := s_buf
                    a1 := s_dyn
                    invoke osvm.free
                end
                r0 = 1
                goto .dis_ret
            end
            s_sz := r0

            a0 = osio.STDOUT_FD
            a1 := s_buf
            a2 := s_sz
            invoke osio.write_all
            s_sz := r0

            if s_dyn ~= 0 then
                a0 := s_buf
                a1 := s_dyn
                invoke osvm.free
            end

            if s_sz <s 0 then
                r0 = 1
            else
                r0 = 0
            end
        .dis_ret:
        end
        ret
    end

// tool_dump_kbc1_kv(a0=kv_ptr, a1=opt_strip, a2=opt_out_or_0) -> r0=0 on ok, 1 on error
// Serializes closure in *kv_ptr via kahlua_dump_kbc1_ex to opt_out (or "kahlua.kbc", or STDOUT if "-").
align 16
tool_dump_kbc1_kv:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_kv @ abi.s0, s_strip @ abi.s1, s_out @ abi.s2
        let s_sz @ abi.s3, s_buf @ abi.s4, s_dyn @ abi.s5
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_kv := a0
            s_strip := a1
            s_out := a2
            if s_out == 0 then
                addr @s_out, default_kbc_out
            end

            // Pass 1: query exact KBC1 byte size
            addr @a0, cli_vm
            a1 := s_kv
            a2 := s_strip
            a3 = 0
            a4 = 0
            invoke kahlua.kahlua_dump_kbc1_ex
            t0 = 0
            t0:32 = r1:32
            if t0 ~= 0 then
                a0 := s_out
                a1 = 0
                addr @a2, err_dump_fail
                movi @a3, err_dump_fail_e - err_dump_fail
                invoke print_tool_err
                r0 = 1
                goto .dmp_ret
            end
            s_sz := r0

            // Choose fs_buf or dynamic buffer
            s_dyn = 0
            movi @t0, FS_BUF_CAP
            if s_sz <=u t0 then
                addr @s_buf, fs_buf
            else
                a0 := s_sz
                invoke osvm.alloc_rw
                if r0 == 0 then
                    a0 := s_out
                    a1 = 0
                    addr @a2, err_oom
                    movi @a3, err_oom_e - err_oom
                    invoke print_tool_err
                    r0 = 1
                    goto .dmp_ret
                end
                s_buf := r0
                s_dyn := s_sz
            end

            // Pass 2: serialize KBC1 bytecode
            addr @a0, cli_vm
            a1 := s_kv
            a2 := s_strip
            a3 := s_buf
            a4 := s_sz
            invoke kahlua.kahlua_dump_kbc1_ex
            t0 = 0
            t0:32 = r1:32
            if t0 ~= 0 then
                if s_dyn ~= 0 then
                    a0 := s_buf
                    a1 := s_dyn
                    invoke osvm.free
                end
                a0 := s_out
                a1 = 0
                addr @a2, err_dump_fail
                movi @a3, err_dump_fail_e - err_dump_fail
                invoke print_tool_err
                r0 = 1
                goto .dmp_ret
            end
            s_sz := r0

            // Write to STDOUT if "-", else write_file_all
            a0 := s_out
            addr @a1, flag_stdin
            invoke cstr_eq
            if r0 ~= 0 then
                a0 = osio.STDOUT_FD
                a1 := s_buf
                a2 := s_sz
                invoke osio.write_all
            else
                a0 := s_out
                a1 := s_buf
                a2 := s_sz
                invoke osfs.write_file_all
            end
            s_sz := r0

            if s_dyn ~= 0 then
                a0 := s_buf
                a1 := s_dyn
                invoke osvm.free
            end

            if s_sz <s 0 then
                a0 := s_out
                a1 = 0
                addr @a2, err_write_file
                movi @a3, err_write_file_e - err_write_file
                invoke print_tool_err
                r0 = 1
            else
                r0 = 0
            end
        .dmp_ret:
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
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(opt_jit: u64, opt_fuel: u64, opt_eval: u64, opt_script: u64, args_start: u64, stop_flags: u64, opt_check: u64, opt_compile: u64, opt_out: u64, opt_strip: u64, opt_list: u64, tool_mode: u64, n_files: u64, src_dyn_cap: u64, kv: u8[16]), align 16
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
            mem64[stack + frame.opt_check] = t0
            mem64[stack + frame.opt_compile] = t0
            mem64[stack + frame.opt_out] = t0
            mem64[stack + frame.opt_strip] = t0
            mem64[stack + frame.opt_list] = t0
            mem64[stack + frame.tool_mode] = t0
            mem64[stack + frame.n_files] = t0
            mem64[stack + frame.src_dyn_cap] = t0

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
                        invoke classify_flag
                        if r0 == 1 then
                            // --
                            t0 = 1
                            mem64[stack + frame.stop_flags] = t0
                            s_i += 1
                            continue
                        elseif r0 == 2 then
                            // --jit
                            t0 = 1
                            mem64[stack + frame.opt_jit] = t0
                            s_i += 1
                            continue
                        elseif r0 == 3 then
                            // --fuel <N>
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
                        elseif r0 == 4 then
                            // -e <code>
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
                            t0 = mem64[stack + frame.tool_mode]
                            if t0 == 0 then
                                mem64[stack + frame.args_start] = s_i
                                break
                            end
                            continue
                        elseif r0 == 5 then
                            // - (stdin)
                            s_i += 1
                            t0 = mem64[stack + frame.tool_mode]
                            if t0 == 0 then
                                mem64[stack + frame.args_start] = s_i
                                break
                            end
                            t1 = mem64[stack + frame.n_files]
                            t1 += 1
                            mem64[stack + frame.n_files] = t1
                            continue
                        elseif r0 == 6 then
                            // --check | -p
                            t0 = 1
                            mem64[stack + frame.opt_check] = t0
                            mem64[stack + frame.tool_mode] = t0
                            s_i += 1
                            continue
                        elseif r0 == 7 then
                            // --compile | -c
                            t0 = 1
                            mem64[stack + frame.opt_compile] = t0
                            mem64[stack + frame.tool_mode] = t0
                            s_i += 1
                            continue
                        elseif r0 == 8 then
                            // -o <path>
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
                            mem64[stack + frame.opt_out] = t1
                            t0 = 1
                            mem64[stack + frame.tool_mode] = t0
                            s_i += 1
                            continue
                        elseif r0 == 9 then
                            // -s | --strip
                            t0 = 1
                            mem64[stack + frame.opt_strip] = t0
                            mem64[stack + frame.tool_mode] = t0
                            s_i += 1
                            continue
                        elseif r0 == 10 then
                            // -l | --list
                            t0 = mem64[stack + frame.opt_list]
                            t0 += 1
                            mem64[stack + frame.opt_list] = t0
                            t0 = 1
                            mem64[stack + frame.tool_mode] = t0
                            s_i += 1
                            continue
                        elseif r0 == 11 then
                            // -ll
                            t0 = mem64[stack + frame.opt_list]
                            t0 += 2
                            mem64[stack + frame.opt_list] = t0
                            t0 = 1
                            mem64[stack + frame.tool_mode] = t0
                            s_i += 1
                            continue
                        else
                            // Unknown flag
                            a0 = osio.STDERR_FD
                            addr @a1, err_usage
                            movi @a2, err_usage_e - err_usage
                            invoke osio.write_all
                            r0 = 1
                            goto .main_ret
                        end
                    end
                end

                // Positional <script> / input file
                t0 = mem64[stack + frame.tool_mode]
                if t0 == 0 then
                    // Normal run mode: break at first positional so remaining flags pass to Lua arg[1..]
                    mem64[stack + frame.opt_script] = s_src_ptr
                    s_i += 1
                    mem64[stack + frame.args_start] = s_i
                    break
                end
                t1 = mem64[stack + frame.n_files]
                if t1 == 0 then
                    mem64[stack + frame.opt_script] = s_src_ptr
                end
                t1 += 1
                mem64[stack + frame.n_files] = t1
                s_i += 1
            end

            // Check if any tool flag (--check, --compile, -o, -l, -s) was given
            t0 = mem64[stack + frame.tool_mode]
            if t0 ~= 0 then
                // Resolve opt_compile implications & suppressions:
                // - --check suppresses output file even if -o/-c was also given
                // - -o implies --compile unless --check is set
                // - -s alone (without --check or -l) implies --compile
                t0 = mem64[stack + frame.opt_check]
                if t0 ~= 0 then
                    t1 = 0
                    mem64[stack + frame.opt_compile] = t1
                else
                    t1 = mem64[stack + frame.opt_out]
                    if t1 ~= 0 then
                        t0 = 1
                        mem64[stack + frame.opt_compile] = t0
                    else
                        t1 = mem64[stack + frame.opt_strip]
                        if t1 ~= 0 then
                            t0 = mem64[stack + frame.opt_list]
                            if t0 == 0 then
                                t0 = 1
                                mem64[stack + frame.opt_compile] = t0
                            end
                        end
                    end
                end

                // Conflict check 1: -l/--list combined with -o - (stdout)
                t0 = mem64[stack + frame.opt_list]
                if t0 ~= 0 then
                    a0 = mem64[stack + frame.opt_out]
                    if a0 ~= 0 then
                        addr @a1, flag_stdin
                        invoke cstr_eq
                        if r0 ~= 0 then
                            a0 = osio.STDERR_FD
                            addr @a1, err_list_stdout
                            movi @a2, err_list_stdout_e - err_list_stdout
                            invoke osio.write_all
                            r0 = 1
                            goto .main_ret
                        end
                    end
                end

                // Conflict check 2: --compile with >1 input files (or -e + file)
                t0 = mem64[stack + frame.opt_compile]
                if t0 ~= 0 then
                    t1 = mem64[stack + frame.n_files]
                    if t1 >u 1 then
                        a0 = osio.STDERR_FD
                        addr @a1, err_multi_compile
                        movi @a2, err_multi_compile_e - err_multi_compile
                        invoke osio.write_all
                        r0 = 1
                        goto .main_ret
                    end
                    t0 = mem64[stack + frame.opt_eval]
                    if t0 ~= 0 then
                        if t1 >u 0 then
                            a0 = osio.STDERR_FD
                            addr @a1, err_multi_compile
                            movi @a2, err_multi_compile_e - err_multi_compile
                            invoke osio.write_all
                            r0 = 1
                            goto .main_ret
                        end
                    end
                end

                // Initialize Kahlua VM
                invoke init_cli_vm
                if r0 ~= 0 then
                    r0 = 99
                    goto .main_ret
                end

                // Dispatch: --check (or multi-file pure -l) vs single-input --compile/-l
                t0 = mem64[stack + frame.opt_check]
                t1 = mem64[stack + frame.n_files]
                s_tbl = 0
                if t0 ~= 0 then
                    s_tbl = 1
                elseif t1 >u 1 then
                    s_tbl = 1
                end

                if s_tbl ~= 0 then
                    // Check / multi-file list mode (uncapped number of files)
                    s_src_len = 0   // exit_code = 0
                    if t1 == 0 then
                        // Single input from -e or stdin
                        a0 = 0
                        a1 = mem64[stack + frame.opt_eval]
                        addr_stack @a2, frame.kv
                        invoke tool_load_one
                        if r0 ~= 0 then
                            s_src_len = 1
                        else
                            t0 = mem64[stack + frame.opt_list]
                            if t0 ~= 0 then
                                addr_stack @a0, frame.kv
                                a1 := t0
                                invoke tool_disasm_kv
                                if r0 ~= 0 then
                                    s_src_len = 1
                                end
                            end
                        end
                    else
                        // If -e was also passed alongside files in --check, check it first
                        t0 = mem64[stack + frame.opt_eval]
                        if t0 ~= 0 then
                            a0 = 0
                            a1 := t0
                            addr_stack @a2, frame.kv
                            invoke tool_load_one
                            if r0 ~= 0 then
                                s_src_len = 1
                            else
                                t0 = mem64[stack + frame.opt_list]
                                if t0 ~= 0 then
                                    addr_stack @a0, frame.kv
                                    a1 := t0
                                    invoke tool_disasm_kv
                                    if r0 ~= 0 then
                                        s_src_len = 1
                                    end
                                end
                            end
                            addr_stack @a0, frame.kv
                            invoke kahlua.kahlua_val_set_nil
                            addr @a0, cli_vm
                            invoke kahlua.kahlua_gc_collect
                        end

                        // Re-walk argv[1..argc-1], skipping flags, checking every positional file
                        t0 = 0
                        mem64[stack + frame.stop_flags] = t0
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
                            if t0 == 0 then
                                t1 = mem8[s_src_ptr + 0]
                                if t1 == 45 then
                                    a0 := s_src_ptr
                                    invoke classify_flag
                                    if r0 == 1 then
                                        // --
                                        t0 = 1
                                        mem64[stack + frame.stop_flags] = t0
                                        s_i += 1
                                        continue
                                    elseif r0 == 3 then
                                        // --fuel <N>
                                        s_i += 2
                                        continue
                                    elseif r0 == 4 then
                                        // -e <code>
                                        s_i += 2
                                        continue
                                    elseif r0 == 8 then
                                        // -o <path>
                                        s_i += 2
                                        continue
                                    elseif r0 == 5 then
                                        // - (stdin)
                                        s_src_ptr = 0
                                    else
                                        // boolean flag
                                        s_i += 1
                                        continue
                                    end
                                end
                            end

                            a0 := s_src_ptr
                            a1 = 0
                            addr_stack @a2, frame.kv
                            invoke tool_load_one
                            if r0 ~= 0 then
                                s_src_len = 1
                            else
                                t0 = mem64[stack + frame.opt_list]
                                if t0 ~= 0 then
                                    addr_stack @a0, frame.kv
                                    a1 := t0
                                    invoke tool_disasm_kv
                                    if r0 ~= 0 then
                                        s_src_len = 1
                                    end
                                end
                            end

                            // Reclaim heap between files so checking 100+ files never fills 4 MiB heap
                            addr_stack @a0, frame.kv
                            invoke kahlua.kahlua_val_set_nil
                            addr @a0, cli_vm
                            invoke kahlua.kahlua_gc_collect

                            s_i += 1
                        end
                    end

                    addr @a0, cli_vm
                    invoke kahlua.kahlua_destroy
                    r0 := s_src_len
                    goto .main_ret
                else
                    // Single-input --compile / -c / -o / -l mode
                    a0 = mem64[stack + frame.opt_script]
                    a1 = mem64[stack + frame.opt_eval]
                    addr_stack @a2, frame.kv
                    invoke tool_load_one
                    if r0 ~= 0 then
                        addr @a0, cli_vm
                        invoke kahlua.kahlua_destroy
                        r0 = 1
                        goto .main_ret
                    end

                    t0 = mem64[stack + frame.opt_list]
                    if t0 ~= 0 then
                        addr_stack @a0, frame.kv
                        a1 := t0
                        invoke tool_disasm_kv
                        if r0 ~= 0 then
                            addr @a0, cli_vm
                            invoke kahlua.kahlua_destroy
                            r0 = 1
                            goto .main_ret
                        end
                    end

                    t0 = mem64[stack + frame.opt_compile]
                    if t0 ~= 0 then
                        addr_stack @a0, frame.kv
                        a1 = mem64[stack + frame.opt_strip]
                        a2 = mem64[stack + frame.opt_out]
                        invoke tool_dump_kbc1_kv
                        if r0 ~= 0 then
                            addr @a0, cli_vm
                            invoke kahlua.kahlua_destroy
                            r0 = 1
                            goto .main_ret
                        end
                    end

                    addr @a0, cli_vm
                    invoke kahlua.kahlua_destroy
                    r0 = 0
                    goto .main_ret
                end
            end

            // Normal Execution Mode:
            // Load Lua / KBC1 source from -e <code>, <script>, or stdin
            a0 = mem64[stack + frame.opt_script]
            a1 = mem64[stack + frame.opt_eval]
            addr_stack @a2, frame.src_dyn_cap
            invoke read_input_source
            s_src_ptr := r0
            s_src_len := r1
            if s_src_len <s 0 then
                a0 = osio.STDERR_FD
                addr @a1, err_open_file
                movi @a2, err_open_file_e - err_open_file
                invoke osio.write_all
                r0 = 1
                goto .main_ret
            end

            // Initialize Kahlua VM with 128-bit OS CSPRNG SipHash-1-3 key
            invoke init_cli_vm
            if r0 ~= 0 then
                t0 = mem64[stack + frame.src_dyn_cap]
                if t0 ~= 0 then
                    a0 := s_src_ptr
                    a1 := t0
                    invoke osvm.free
                end
                r0 = 99
                goto .main_ret
            end

            // Optional W^X bounded LRU Tier 1 JIT code-cache slab
            t0 = mem64[stack + frame.opt_jit]
            if t0 ~= 0 then
                addr @a0, cli_vm
                addr @a1, host_jit_alloc
                addr @a2, host_jit_seal
                addr @a3, host_jit_free
                invoke kahlua.kahlua_set_jit_hooks

                addr @a0, cli_vm
                a1 = 0
                movi @a2, JIT_SLAB_BYTES
                addr @a3, host_jit_write_begin
                addr @a4, host_jit_seal
                invoke kahlua.kahlua_set_jit_slab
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

            // Evaluate script (auto-detects Lua source or KBC1 bytecode)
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

            // Free dynamic source buffer if allocated
            t0 = mem64[stack + frame.src_dyn_cap]
            if t0 ~= 0 then
                a0 := s_src_ptr
                a1 := t0
                invoke osvm.free
            end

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
flag_check:    byte "--check", 0
flag_p:        byte "-p", 0
flag_compile:  byte "--compile", 0
flag_c:        byte "-c", 0
flag_o:        byte "-o", 0
flag_strip:    byte "--strip", 0
flag_s:        byte "-s", 0
flag_list:     byte "--list", 0
flag_l:        byte "-l", 0
flag_ll:       byte "-ll", 0
s_empty:       byte 0

default_kbc_out: byte "kahlua.kbc", 0

cname_cmdline:   byte "=(command line)"
cname_cmdline_e:
cname_stdin:     byte "=stdin"
cname_stdin_e:
lbl_cmdline:     byte "(command line)"
lbl_cmdline_e:
lbl_stdin:       byte "stdin"
lbl_stdin_e:

str_colon_sp:    byte ": "
str_nl:          byte 10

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

err_usage:
    byte "usage:", 10
    byte "  kahlua_host [--jit] [--fuel <N>] [-e <code> | <script.lua|script.kbc>] [--] [args...]", 10
    byte "  kahlua_host --check|-p [-e <code> | <file1> [<file2> ...]]", 10
    byte "  kahlua_host --compile|-c [-s|--strip] [-l|--list|-ll] [-o <out.kbc>] [-e <code> | <file>]", 10
    byte "  kahlua_host -l|--list|-ll [-l] [-s] [-o <out.kbc>] [-e <code> | <file>]", 10
err_usage_e:
err_open_file:  byte "kahlua_host: cannot read script file", 10
err_open_file_e:
err_cannot_read: byte "cannot read file"
err_cannot_read_e:
err_write_file:  byte "cannot write output file"
err_write_file_e:
err_dump_fail:   byte "failed to serialize KBC1 bytecode"
err_dump_fail_e:
err_oom:         byte "out of memory"
err_oom_e:
err_unknown:     byte "unknown error"
err_unknown_e:
err_multi_compile: byte "kahlua_host: --compile accepts at most one input file", 10
err_multi_compile_e:
err_list_stdout: byte "kahlua_host: cannot combine -l/--list with -o - (stdout)", 10
err_list_stdout_e:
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
emit ostime.text
emit osvm.text
emit osvm.text_jit
emit osnet.text
emit kahlua.text
emit kahlua.rodata

text_end:
if_abi darwin
    if_arch aarch64
        align 0x4000
    else
        align 0x1000
    end
    data_seg:
        emit mo_exe.got_jit
    linkedit_seg:
        emit mo_exe.fixups_jit(base=ehdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
    linkedit_end:

    // Leave the file-backed fixups clear; __bss still spans from linkedit_seg.
    region bss, address=linkedit_end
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
elseif_abi win64
    align 0x1000
    rdata_start:
    iat_start:
        emit osio.iat
        emit osfs.iat
        emit osproc.iat
        emit osrand.iat
        emit ostime.iat
        emit osvm.iat
        emit osnet.iat
    iat_end:
    align 4
    idt_start:
        emit osio.idt
        emit osfs.idt
        emit osproc.idt
        emit osrand.idt
        emit ostime.idt
        emit osvm.idt
        emit osnet.idt
        fill 20, 0
    idt_end:
    align 8
    emit osio.rdata
    emit osfs.rdata
    emit osproc.rdata
    emit osrand.rdata
    emit ostime.rdata
    emit osvm.rdata
    emit osnet.rdata
    align 0x1000
    rdata_end:
    data_start:
    region bss, address=data_start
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
