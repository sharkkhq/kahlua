// kahlua/kahlua_lib.asm — Temporary Ruby compatibility shim (forwards to kahlua/lib.asm)
// Remove once Ruby migrates its imports to `kahlua/lib.asm`.

import "kahlua/lib.asm" as impl

KAHLUA_VM_SIZE    = impl.KAHLUA_VM_SIZE
KAHLUA_ERR_OK     = impl.KAHLUA_ERR_OK
KAHLUA_ERR_COMP   = impl.KAHLUA_ERR_COMP
KAHLUA_ERR_RT     = impl.KAHLUA_ERR_RT
KAHLUA_ERR_FUEL   = impl.KAHLUA_ERR_FUEL
KAHLUA_ERR_OOM    = impl.KAHLUA_ERR_OOM

alias kahlua_init              = impl.kahlua_init
alias kahlua_eval              = impl.kahlua_eval
alias kahlua_register_native   = impl.kahlua_register_native
alias kahlua_set_host_dispatch = impl.kahlua_set_host_dispatch
alias kahlua_new_ext_str       = impl.kahlua_new_ext_str
alias kahlua_set_global_str    = impl.kahlua_set_global_str

region rodata, align=16
    emit impl.rodata
end

region text
    emit impl.text
end
