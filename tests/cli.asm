// tests/cli.asm — Portable 6-Target (sysv_x64, darwin_x64, win64_x64, aapcs64, darwin_a64, win64_a64) Kahlua CLI Runner
// Usage: kahlua_cli [--jit] [<file.lua>]
// Reads Lua source from <file.lua> (or stdin if omitted), runs kahlua_eval (1 MiB heap, 2M fuel,
// optional 256 KiB bounded LRU W^X JIT code-cache slab), writes output to stdout, and exits with KAHLUA_ERR_*.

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
import "std/os/vm.asm" as osvm
import "kahlua/lib.asm" as kahlua

HEAP_BYTES     = 1048576   // 1 MiB (matches Ruby Milotic / lua.exe)
JIT_SLAB_BYTES = 262144    // 256 KiB bounded LRU W^X code-cache slab
SRC_CAP        = 262144    // 256 KiB max script
OUT_CAP        = 65536     // 64 KiB stdout buffer
EVAL_FUEL      = 2000000   // 2M instructions

ehdr:
if_abi darwin
    emit mo_exe.hdr_libsystem_bss(entry=mo_exe._start, base=ehdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=mem_end - linkedit_seg)
    emit mo_exe.start_main(entry_fn=cli_main)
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
            bl cli_main
            bl osproc.exit
        else
            xor ecx, ecx
            xor edx, edx
            xor r8d, r8d
            and rsp, -16
            sub rsp, 32
            call cli_main
            mov rcx, rax
            call osproc.exit
        end
else
    emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
    _start:
        emit elf_exe.start_main(entry_fn=cli_main)
end

// ---- Portable 6-ABI W^X JIT Slab Host Adapters (wrapping std/os/vm.asm) ----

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

contract cli_main
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_net 0
end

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

// ---- Main CLI Entry Point (argc, argv, envp) -> exit_code ----

align 16
cli_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_len @ abi.s0, s_jit @ abi.s1, s_file @ abi.s2, s_buf @ abi.s3, s_argc @ abi.s4, s_argv @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, align 16
            s_argc := a0
            s_argv := a1

            // Walk argv[1..argc-1]: recognize "--jit" and first non-flag positional <file.lua>
            s_jit  = 0
            s_file = 0
            t0 = 1
            while t0 <u s_argc do
                t1 := t0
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
                    r0 = 1
                    goto .cli_done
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
                r0 = 99
                goto .cli_done
            end

            // Optional strict-W^X bounded LRU Tier 1 JIT code-cache slab when invoked with --jit
            if s_jit ~= 0 then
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

            // Destroy VM (cleanly frees JIT code-cache slab)
            addr @a0, cli_vm
            invoke kahlua.kahlua_destroy

            r0 := s_jit
        .cli_done:
        end
        ret
    end

// ---- Emitted Runtime Code & Rodata ----
emit osio.text
emit osfs.text
emit osproc.text
emit osvm.text
emit osvm.text_jit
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
        cli_vm:   reserve u8[kahlua.KAHLUA_VM_SIZE], align=16
        cli_heap: reserve u8[HEAP_BYTES], align=16
        cli_src:  reserve u8[SRC_CAP], align=16
        cli_out:  reserve u8[OUT_CAP], align=16
        mem_end:
    end
elseif_abi win64
    align 0x1000
    rdata_start:
    iat_start:
        emit osio.iat
        emit osfs.iat
        emit osproc.iat
        emit osvm.iat
    iat_end:
    align 4
    idt_start:
        emit osio.idt
        emit osfs.idt
        emit osproc.idt
        emit osvm.idt
        fill 20, 0
    idt_end:
    align 8
    emit osio.rdata
    emit osfs.rdata
    emit osproc.rdata
    emit osvm.rdata
    align 0x1000
    rdata_end:
    data_start:
    region bss, address=data_start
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
