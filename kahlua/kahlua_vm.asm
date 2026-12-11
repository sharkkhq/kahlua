// kahlua/kahlua_vm.asm — Temporary Ruby compatibility shim (forwards to kahlua/vm.asm)
// Remove once Ruby migrates to `kahlua/lib.asm`.

import "kahlua/vm.asm" as impl

alias kahlua_vm_init              = impl.kahlua_vm_init
alias kahlua_vm_eval              = impl.kahlua_vm_eval
alias kahlua_vm_register_native   = impl.kahlua_vm_register_native
alias kahlua_vm_set_host_dispatch = impl.kahlua_vm_set_host_dispatch
alias kahlua_vm_new_ext_str       = impl.kahlua_vm_new_ext_str
alias kahlua_vm_set_global_str    = impl.kahlua_vm_set_global_str
