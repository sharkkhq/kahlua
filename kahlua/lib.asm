// kahlua/lib.asm — Kahlua Lua 5.5 VM Public Embedding API
// Zero-byte-on-import (`region rodata` + `region text`) with zero-byte `alias` exports.

import "kahlua/rt.asm" as rt
import "kahlua/core.asm" as core
import "kahlua/std.asm" as std
import "kahlua/comp.asm" as comp
import "kahlua/jit_rt.asm" as jit_rt
if_arch x86
    import "kahlua/jit_x64.asm" as jit_x64
elseif_arch aarch64
    import "kahlua/jit_a64.asm" as jit_a64
end
import "kahlua/vm.asm" as vm
import "kahlua/vm_loop.asm" as vm_loop

KAHLUA_VM_SIZE    = 256
KAHLUA_ERR_OK     = 0
KAHLUA_ERR_COMP   = 1
KAHLUA_ERR_RT     = 2
KAHLUA_ERR_FUEL   = 3
KAHLUA_ERR_OOM    = 4

// Zero-byte public API aliases
alias kahlua_init              = vm.kahlua_vm_init
alias kahlua_eval              = vm_loop.kahlua_vm_eval
alias kahlua_register_native   = vm.kahlua_vm_register_native
alias kahlua_set_host_dispatch = vm.kahlua_vm_set_host_dispatch
alias kahlua_set_jit_hooks     = vm.kahlua_vm_set_jit_hooks
alias kahlua_new_ext_str       = vm.kahlua_vm_new_ext_str
alias kahlua_set_global_str    = vm.kahlua_vm_set_global_str

region rodata
    emit rt.rodata
end

region text
    emit vm_loop.text
    emit vm.text
    if_arch x86
        emit jit_x64.text
    elseif_arch aarch64
        emit jit_a64.text
    end
    emit jit_rt.text
    emit comp.text
    emit std.text
    emit core.text
    emit rt.text
end
