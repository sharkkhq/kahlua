// tests/cli.asm — Portable Multi-OS/Arch (sysv_x64, aapcs64, darwin_a64) Kahlua CLI Runner
// Usage: kahlua_cli [--jit] [<file.lua>]
// Reads Lua source from <file.lua> (or stdin if omitted), runs kahlua_eval (1 MiB heap, 2M fuel),
// writes output to stdout, and exits with KAHLUA_ERR_* (0=OK, 1=COMP, 2=RT, 3=FUEL, 4=OOM).

if_abi darwin_a64
    org 0x100000000
    import "std/abi/macho64.asm" as mo
    import "std/macho64_exe.asm" as mo_exe
    import "std/abi/darwin.asm" as dsys
    MAP_JIT = 0x0800
else
    org 0x400000
    import "std/elf64_exe.asm" as elf_exe
    import "std/abi/linux.asm" as sys
end
import "std/os/io.asm" as osio
import "std/os/fs.asm" as osfs
import "std/os/proc.asm" as osproc
import "kahlua/lib.asm" as kahlua

HEAP_BYTES = 1048576   // 1 MiB (matches Ruby Milotic / lua.exe)
SRC_CAP    = 262144    // 256 KiB max script
OUT_CAP    = 65536     // 64 KiB stdout buffer
EVAL_FUEL  = 2000000   // 2M instructions

ehdr:
if_abi darwin_a64
    emit mo_exe.hdr_libsystem_bss(entry=_start, base=ehdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=mem_end - linkedit_seg)
else
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
end

// ---- JIT Host Hook Contracts & Implementations ----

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

    // darwin_jit_alloc(x0=size) -> x0=rw_ptr (or 0)
    align 16
    darwin_jit_alloc:
        frame save x29, x30, x19, align 16
            // sz = (size + 0x3fff) & ~0x3fff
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
end

// ---- Main CLI Entry Point ----

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_len @ abi.s0, s_jit @ abi.s1, s_file @ abi.s2, s_buf @ abi.s3, s_argc @ abi.s4, s_argv @ abi.s5

        // Extract (argc, argv): macOS LC_MAIN passes x0=argc, x1=argv; Linux passes [sp]=argc, sp+8=argv
        if_abi darwin_a64
            mov @s_argc, x0
            mov @s_argv, x1
        elseif_arch aarch64
            ldr @s_argc, [sp]
            add @s_argv, sp, #8
        else
            mov @s_argc, [rsp]
            lea @s_argv, [rsp + 8]
            and rsp, -16
        end

        // Walk argv[1..argc-1]: recognize "--jit" and first non-flag positional <file.lua>
        s_jit  = 0
        s_file = 0
        t0 = 1
        while t0 <u s_argc do
            t1 = t0
            t1 <<= 3
            a0 = mem64[s_argv + t1]
            if a0 ~= 0 then
                a1 = mem8[a0 + 0]
                if a1 == 45 then
                    // Flag starting with '-': check "--jit\0"
                    a2 = mem8[a0 + 1]
                    if a2 == 45 then
                        a3 = mem8[a0 + 2]
                        if a3 == 106 then
                            a4 = mem8[a0 + 3]
                            if a4 == 105 then
                                a5 = mem8[a0 + 4]
                                if a5 == 116 then
                                    a1 = mem8[a0 + 5]
                                    if a1 == 0 then
                                        s_jit = 1
                                    end
                                end
                            end
                        end
                    end
                else
                    // First non-flag positional argument is <file.lua>
                    if s_file == 0 then
                        s_file := a0
                    end
                end
            end
            t0 += 1
        end

        // Read Lua source from <file.lua> if provided, otherwise from stdin
        if s_file ~= 0 then
            a0 := s_file
            addr @a1, cli_src
            movi @a2, SRC_CAP
            invoke osfs.read_file_buf
            if r0 <s 0 then
                a0 = 1
                invoke osproc.exit
            end
            s_len := r0
        else
            s_len = 0
            movi @s_argc, SRC_CAP
            addr @s_buf, cli_src
            while s_len <u s_argc do
                a0 = osio.STDIN_FD
                a1 := s_buf
                a1 += s_len
                a2 := s_argc
                a2 -= s_len
                invoke osio.read
                if r0 <=s 0 then
                    break
                end
                s_len += r0
            end
        end

        // Initialize Kahlua VM
        addr @a0, cli_vm
        addr @a1, cli_heap
        movi @a2, HEAP_BYTES
        invoke kahlua.kahlua_init
        if r0 ~= 0 then
            a0 = 99
            invoke osproc.exit
        end

        // Optional strict-W^X Tier 1 JIT mode when invoked with --jit
        if s_jit ~= 0 then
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

        // Evaluate script
        addr @a0, cli_vm
        addr @a1, cli_src
        a2 := s_len
        movi @a3, EVAL_FUEL
        addr @a4, cli_out
        movi @a5, OUT_CAP
        invoke kahlua.kahlua_eval
        s_buf := r0
        s_jit := r1

        // Write captured output to stdout
        if s_buf >u 0 then
            a0 = osio.STDOUT_FD
            addr @a1, cli_out
            a2 := s_buf
            invoke osio.write_all
        end

        // Exit with KAHLUA_ERR_* code
        a0 := s_jit
        invoke osproc.exit
    end

// ---- Emitted Runtime Code & Rodata ----
emit osio.text
emit osfs.text
emit osproc.text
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
        cli_vm:   reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
        cli_heap: reserve u8[HEAP_BYTES], align=16
        cli_src:  reserve u8[SRC_CAP], align=16
        cli_out:  reserve u8[OUT_CAP], align=16
        mem_end:
    end
else
    align 0x1000
    bss_start:
    region bss, address=bss_start
        cli_vm:   reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
        cli_heap: reserve u8[HEAP_BYTES], align=16
        cli_src:  reserve u8[SRC_CAP], align=16
        cli_out:  reserve u8[OUT_CAP], align=16
        mem_end:
    end
end
