// kahlua/kahlua_rt.asm — Kahlua Dual-Arch Portable Runtime Bridge & Read-Only String Table
// Zero-byte-on-import (`region rodata` + `region text`, compatible with both `--emit gex` and `--emit bin`).
// Portable i64/u64 div/mod, Lua 5.5 floor div/mod, IEEE-754 f64 SSE2/FP arithmetic,
// memory primitives, and host native dispatch on both sysv_x64 and aapcs64.

// hydro: function rt_idiv_i64(a: i64, b: i64): i64
// hydro: function rt_imod_i64(a: i64, b: i64): i64
// hydro: function rt_udiv_u64(a: u64, b: u64): u64
// hydro: function rt_umod_u64(a: u64, b: u64): u64
// hydro: function rt_floor_div_i64(a: i64, b: i64): i64
// hydro: function rt_floor_mod_i64(a: i64, b: i64): i64
// hydro: function rt_f64_add(a: u64, b: u64): u64
// hydro: function rt_f64_sub(a: u64, b: u64): u64
// hydro: function rt_f64_mul(a: u64, b: u64): u64
// hydro: function rt_f64_div(a: u64, b: u64): u64
// hydro: function rt_i64_to_f64(a: i64): u64
// hydro: function rt_f64_to_i64(a: u64): i64
// hydro: function rt_f64_cmp(a: u64, b: u64): i64
// hydro: function rt_f64_floor(a: u64): u64
// hydro: function rt_f64_ceil(a: u64): u64
// hydro: function rt_f64_sqrt(a: u64): u64
// hydro: function rt_f64_sin(a: u64): u64
// hydro: function rt_f64_cos(a: u64): u64
// hydro: function rt_f64_tan(a: u64): u64
// hydro: function rt_f64_asin(a: u64): u64
// hydro: function rt_f64_acos(a: u64): u64
// hydro: function rt_f64_atan(a: u64): u64
// hydro: function rt_f64_atan2(y: u64, x: u64): u64
// hydro: function rt_f64_exp(a: u64): u64
// hydro: function rt_f64_log(a: u64): u64
// hydro: function rt_f64_fmod(x: u64, y: u64): u64
// hydro: function rt_sin_addr(): u64
// hydro: function rt_cos_addr(): u64
// hydro: function rt_memcpy(dst: *u8, src: *const u8, n: u64): *u8
// hydro: function rt_memset(dst: *u8, val: u64, n: u64): *u8
// hydro: function rt_memcmp(a: *const u8, b: *const u8, n: u64): i64
// hydro: function rt_memeq(a: *const u8, b: *const u8, n: u64): u64
// hydro: function rt_find_byte(ptr: *const u8, len: u64, b0: u8): (u64, bool)
// hydro: function rt_find_byte3(ptr: *const u8, len: u64, packed: u32): (u64, bool)
// hydro: function rt_find_mem(hay: *const u8, hay_len: u64, needle: *const u8, needle_len: u64): (u64, bool)
// hydro: function rt_scan_i64(cur: *const u8, end_ptr: *const u8): (*const u8, i64)
// hydro: function rt_scan_f64_bits(cur: *const u8, end_ptr: *const u8): (*const u8, u64)
// hydro: function rt_seg_init(a: *u8, base: *u8, size: u64, hooks: *const u8): bool
// hydro: function rt_seg_alloc(a: *u8, size: u64): *u8
// hydro: function rt_seg_free(a: *u8, ptr: *u8)
// hydro: function rt_seg_realloc(a: *u8, ptr: *u8, new_size: u64): *u8
// hydro: function rt_siphash13_64(k0: u64, k1: u64, ptr: *const u8, len: u32): u64
// hydro: function rt_str_ptr(id: u32): *const u8
// hydro: function rt_str_len(id: u32): u64
// hydro: function rt_host_call(fn_ptr: u64, vm: *u8, native_id: u32, nargs: u32): i64
// hydro: function rt_call_u64_u64(fn_ptr: u64, a: u64, b: u64): u64

import "std/simd/mem.asm" as smem
import "std/simd/scan.asm" as sscan
import "std/math_f64_bits.asm" as mf64
import "std/parse.asm" as sparse
import "std/alloc/seg.asm" as seg

if_arch x86
    bits 64
end

contract rt_idiv_i64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_imod_i64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_udiv_u64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_umod_u64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_floor_div_i64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_floor_mod_i64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_f64_add
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_sub
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_mul
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_div
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_i64_to_f64
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_to_i64
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_cmp
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_floor
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_ceil
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_sqrt
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_sin
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_cos
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_tan
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_asin
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_acos
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_atan
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_atan2
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_exp
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_log
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_f64_fmod
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_sin_addr
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_cos_addr
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_memcpy
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_memset
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_memcmp
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_memeq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_find_byte
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_find_byte3
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_find_mem
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_scan_i64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_scan_f64_bits
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_seg_init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_seg_alloc
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_seg_free
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_seg_realloc
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_siphash13_64
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_str_ptr
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_str_len
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
contract rt_host_dispatch_cb
    callback
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_host_call
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_u64_u64_cb
    callback
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end
contract rt_call_u64_u64
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_net 0
end

RT_STR_COUNT = 181

region rodata
    align 8
    rs_0:  byte "nil", 0
    rs_1:  byte "true", 0
    rs_2:  byte "false", 0
    rs_3:  byte "boolean", 0
    rs_4:  byte "number", 0
    rs_5:  byte "string", 0
    rs_6:  byte "table", 0
    rs_7:  byte "function", 0
    rs_8:  byte "userdata", 0
    rs_9:  byte "print", 0
    rs_10: byte "tostring", 0
    rs_11: byte "tonumber", 0
    rs_12: byte "type", 0
    rs_13: byte "pairs", 0
    rs_14: byte "ipairs", 0
    rs_15: byte "next", 0
    rs_16: byte "select", 0
    rs_17: byte "pcall", 0
    rs_18: byte "error", 0
    rs_19: byte "assert", 0
    rs_20: byte "create", 0
    rs_21: byte "insert", 0
    rs_22: byte "remove", 0
    rs_23: byte "concat", 0
    rs_24: byte "len", 0
    rs_25: byte "sub", 0
    rs_26: byte "find", 0
    rs_27: byte "lower", 0
    rs_28: byte "upper", 0
    rs_29: byte "math", 0
    rs_30: byte "abs", 0
    rs_31: byte "min", 0
    rs_32: byte "max", 0
    rs_33: byte "floor", 0
    rs_34: byte "ceil", 0
    rs_35: byte "n", 0
    rs_36: byte "_ENV", 0
    rs_37: byte "#", 0
    rs_38: byte "syntax error", 0
    rs_39: byte "attempt to assign to const variable", 0
    rs_40: byte "global already defined", 0
    rs_41: byte "attempt to divide by zero", 0
    rs_42: byte "attempt to perform arithmetic on invalid type", 0
    rs_43: byte "attempt to compare invalid types", 0
    rs_44: byte "attempt to index a non-table value", 0
    rs_45: byte "attempt to call a non-function value", 0
    rs_46: byte "attempt to concatenate invalid types", 0
    rs_47: byte "attempt to get length of invalid type", 0
    rs_48: byte "table index is nil or NaN", 0
    rs_49: byte "instruction fuel exhausted", 0
    rs_50: byte "out of memory", 0
    rs_51: byte "stack overflow", 0
    rs_52: byte "assertion failed!", 0
    rs_53: byte "bad argument", 0
    rs_54: byte "break outside loop", 0
    rs_55: byte "cannot use '...' outside a vararg function", 0
    rs_56: byte "inf", 0
    rs_57: byte "nan", 0
    rs_58: byte "too many local variables", 0
    rs_59: byte "too many upvalues", 0
    rs_60: byte "syntax nesting too deep", 0
    rs_61: byte "too many constants", 0
    rs_62: byte "jump offset too large", 0
    rs_63: byte "type mismatch", 0
    rs_64: byte "pack", 0
    rs_65: byte "unpack", 0
    rs_66: byte "move", 0
    rs_67: byte "sort", 0
    rs_68: byte "byte", 0
    rs_69: byte "char", 0
    rs_70: byte "rep", 0
    rs_71: byte "reverse", 0
    rs_72: byte "format", 0
    rs_73: byte "huge", 0
    rs_74: byte "pi", 0
    rs_75: byte "maxinteger", 0
    rs_76: byte "mininteger", 0
    rs_77: byte "tointeger", 0
    rs_78: byte "ult", 0
    rs_79: byte "sqrt", 0
    rs_80: byte "fmod", 0
    rs_81: byte "integer", 0
    rs_82: byte "float", 0
    rs_83: byte "rawget", 0
    rs_84: byte "rawset", 0
    rs_85: byte "rawequal", 0
    rs_86: byte "rawlen", 0
    rs_87: byte "_G", 0
    rs_88: byte "setmetatable", 0
    rs_89: byte "getmetatable", 0
    rs_90: byte "__metatable", 0
    rs_91: byte "__index", 0
    rs_92: byte "__newindex", 0
    rs_93: byte "__call", 0
    rs_94: byte "__tostring", 0
    rs_95: byte "__len", 0
    rs_96: byte "__concat", 0
    rs_97: byte "__add", 0
    rs_98: byte "__sub", 0
    rs_99: byte "__mul", 0
    rs_100: byte "__div", 0
    rs_101: byte "__idiv", 0
    rs_102: byte "__mod", 0
    rs_103: byte "__pow", 0
    rs_104: byte "__unm", 0
    rs_105: byte "__band", 0
    rs_106: byte "__bor", 0
    rs_107: byte "__bxor", 0
    rs_108: byte "__bnot", 0
    rs_109: byte "__shl", 0
    rs_110: byte "__shr", 0
    rs_111: byte "__eq", 0
    rs_112: byte "__lt", 0
    rs_113: byte "__le", 0
    rs_114: byte "cannot change a protected metatable", 0
    rs_115: byte "metamethod chain too long", 0
    rs_116: byte "'__tostring' must return a string", 0
    rs_117: byte "invalid order function for sorting", 0
    rs_118: byte "xpcall", 0
    rs_119: byte "debug", 0
    rs_120: byte "traceback", 0
    rs_121: byte "[string]", 0
    rs_122: byte "error in error handling", 0
    rs_123: byte "packsize", 0
    rs_124: byte "match", 0
    rs_125: byte "gmatch", 0
    rs_126: byte "gsub", 0
    rs_127: byte "utf8", 0
    rs_128: byte "codepoint", 0
    rs_129: byte "codes", 0
    rs_130: byte "offset", 0
    rs_131: byte "charpattern", 0
    rs_132: byte "random", 0
    rs_133: byte "randomseed", 0
    rs_134: byte "sin", 0
    rs_135: byte "cos", 0
    rs_136: byte "tan", 0
    rs_137: byte "asin", 0
    rs_138: byte "acos", 0
    rs_139: byte "atan", 0
    rs_140: byte "exp", 0
    rs_141: byte "log", 0
    rs_142: byte "rad", 0
    rs_143: byte "deg", 0
    rs_144: byte "modf", 0
    rs_145: byte "variable-length format", 0
    rs_146: byte "malformed pattern", 0
    rs_147: byte "invalid UTF-8 code", 0
    rs_148: byte "load", 0
    rs_149: byte "collectgarbage", 0
    rs_150: byte "collect", 0
    rs_151: byte "count", 0
    rs_152: byte "coroutine", 0
    rs_153: byte "resume", 0
    rs_154: byte "yield", 0
    rs_155: byte "status", 0
    rs_156: byte "wrap", 0
    rs_157: byte "isyieldable", 0
    rs_158: byte "running", 0
    rs_159: byte "thread", 0
    rs_160: byte "suspended", 0
    rs_161: byte "normal", 0
    rs_162: byte "dead", 0
    rs_163: byte "cannot resume dead coroutine", 0
    rs_164: byte "cannot resume non-suspended coroutine", 0
    rs_165: byte "attempt to yield from outside a coroutine", 0
    rs_166: byte "attempt to yield across a C-call boundary", 0
    rs_167: byte "binary chunks are not supported", 0
    rs_168: byte "cannot resume running coroutine", 0
    rs_169: byte "coroutine depth exceeded", 0
    rs_170: byte "=load", 0
    rs_171: byte "require", 0
    rs_172: byte "package", 0
    rs_173: byte "loaded", 0
    rs_174: byte "preload", 0
    rs_175: byte "searchers", 0
    rs_176: byte "path", 0
    rs_177: byte "config", 0
    rs_178: byte "./?.lua;./?/init.lua", 0
    rs_179: byte 47, 10, 59, 10, 63, 10, 33, 10, 45, 10, 0
    rs_180: byte "dump", 0

    align 8
    rs_offs:
        dword rs_0 - rs_0,   rs_1 - rs_0,   rs_2 - rs_0,   rs_3 - rs_0
        dword rs_4 - rs_0,   rs_5 - rs_0,   rs_6 - rs_0,   rs_7 - rs_0
        dword rs_8 - rs_0,   rs_9 - rs_0,   rs_10 - rs_0,  rs_11 - rs_0
        dword rs_12 - rs_0,  rs_13 - rs_0,  rs_14 - rs_0,  rs_15 - rs_0
        dword rs_16 - rs_0,  rs_17 - rs_0,  rs_18 - rs_0,  rs_19 - rs_0
        dword rs_20 - rs_0,  rs_21 - rs_0,  rs_22 - rs_0,  rs_23 - rs_0
        dword rs_24 - rs_0,  rs_25 - rs_0,  rs_26 - rs_0,  rs_27 - rs_0
        dword rs_28 - rs_0,  rs_29 - rs_0,  rs_30 - rs_0,  rs_31 - rs_0
        dword rs_32 - rs_0,  rs_33 - rs_0,  rs_34 - rs_0,  rs_35 - rs_0
        dword rs_36 - rs_0,  rs_37 - rs_0,  rs_38 - rs_0,  rs_39 - rs_0
        dword rs_40 - rs_0,  rs_41 - rs_0,  rs_42 - rs_0,  rs_43 - rs_0
        dword rs_44 - rs_0,  rs_45 - rs_0,  rs_46 - rs_0,  rs_47 - rs_0
        dword rs_48 - rs_0,  rs_49 - rs_0,  rs_50 - rs_0,  rs_51 - rs_0
        dword rs_52 - rs_0,  rs_53 - rs_0,  rs_54 - rs_0,  rs_55 - rs_0
        dword rs_56 - rs_0,  rs_57 - rs_0,  rs_58 - rs_0,  rs_59 - rs_0
        dword rs_60 - rs_0,  rs_61 - rs_0,  rs_62 - rs_0,  rs_63 - rs_0
        dword rs_64 - rs_0,  rs_65 - rs_0,  rs_66 - rs_0,  rs_67 - rs_0
        dword rs_68 - rs_0,  rs_69 - rs_0,  rs_70 - rs_0,  rs_71 - rs_0
        dword rs_72 - rs_0,  rs_73 - rs_0,  rs_74 - rs_0,  rs_75 - rs_0
        dword rs_76 - rs_0,  rs_77 - rs_0,  rs_78 - rs_0,  rs_79 - rs_0
        dword rs_80 - rs_0,  rs_81 - rs_0,  rs_82 - rs_0,  rs_83 - rs_0
        dword rs_84 - rs_0,  rs_85 - rs_0,  rs_86 - rs_0,  rs_87 - rs_0
        dword rs_88 - rs_0,  rs_89 - rs_0,  rs_90 - rs_0,  rs_91 - rs_0
        dword rs_92 - rs_0,  rs_93 - rs_0,  rs_94 - rs_0,  rs_95 - rs_0
        dword rs_96 - rs_0,  rs_97 - rs_0,  rs_98 - rs_0,  rs_99 - rs_0
        dword rs_100 - rs_0, rs_101 - rs_0, rs_102 - rs_0, rs_103 - rs_0
        dword rs_104 - rs_0, rs_105 - rs_0, rs_106 - rs_0, rs_107 - rs_0
        dword rs_108 - rs_0, rs_109 - rs_0, rs_110 - rs_0, rs_111 - rs_0
        dword rs_112 - rs_0, rs_113 - rs_0, rs_114 - rs_0, rs_115 - rs_0
        dword rs_116 - rs_0, rs_117 - rs_0, rs_118 - rs_0, rs_119 - rs_0
        dword rs_120 - rs_0, rs_121 - rs_0, rs_122 - rs_0, rs_123 - rs_0
        dword rs_124 - rs_0, rs_125 - rs_0, rs_126 - rs_0, rs_127 - rs_0
        dword rs_128 - rs_0, rs_129 - rs_0, rs_130 - rs_0, rs_131 - rs_0
        dword rs_132 - rs_0, rs_133 - rs_0, rs_134 - rs_0, rs_135 - rs_0
        dword rs_136 - rs_0, rs_137 - rs_0, rs_138 - rs_0, rs_139 - rs_0
        dword rs_140 - rs_0, rs_141 - rs_0, rs_142 - rs_0, rs_143 - rs_0
        dword rs_144 - rs_0, rs_145 - rs_0, rs_146 - rs_0, rs_147 - rs_0
        dword rs_148 - rs_0, rs_149 - rs_0, rs_150 - rs_0, rs_151 - rs_0
        dword rs_152 - rs_0, rs_153 - rs_0, rs_154 - rs_0, rs_155 - rs_0
        dword rs_156 - rs_0, rs_157 - rs_0, rs_158 - rs_0, rs_159 - rs_0
        dword rs_160 - rs_0, rs_161 - rs_0, rs_162 - rs_0, rs_163 - rs_0
        dword rs_164 - rs_0, rs_165 - rs_0, rs_166 - rs_0, rs_167 - rs_0
        dword rs_168 - rs_0, rs_169 - rs_0, rs_170 - rs_0, rs_171 - rs_0
        dword rs_172 - rs_0, rs_173 - rs_0, rs_174 - rs_0, rs_175 - rs_0
        dword rs_176 - rs_0, rs_177 - rs_0, rs_178 - rs_0, rs_179 - rs_0
        dword rs_180 - rs_0

    rs_lens:
        byte 3, 4, 5, 7, 6, 6, 5, 8
        byte 8, 5, 8, 8, 4, 5, 6, 4
        byte 6, 5, 5, 6, 6, 6, 6, 6
        byte 3, 3, 4, 5, 5, 4, 3, 3
        byte 3, 5, 4, 1, 4, 1, 12, 35
        byte 22, 25, 45, 32, 34, 36, 36, 37
        byte 25, 26, 13, 14, 17, 12, 18, 42
        byte 3, 3, 24, 17, 23, 18, 21, 13
        byte 4, 6, 4, 4, 4, 4, 3, 7
        byte 6, 4, 2, 10, 10, 9, 3, 4
        byte 4, 7, 5, 6, 6, 8, 6, 2
        byte 12, 12, 11, 7, 10, 6, 10, 5
        byte 8, 5, 5, 5, 5, 6, 5, 5
        byte 5, 6, 5, 6, 6, 5, 5, 4
        byte 4, 4, 35, 25, 33, 34, 6, 5
        byte 9, 8, 23, 8, 5, 6, 4, 4
        byte 9, 5, 6, 11, 6, 10, 3, 3
        byte 3, 4, 4, 4, 3, 3, 3, 3
        byte 4, 22, 17, 18, 4, 14, 7, 5
        byte 9, 6, 5, 6, 4, 11, 7, 6
        byte 9, 6, 4, 28, 37, 41, 41, 31
        byte 31, 24, 5, 7, 7, 6, 7, 9
        byte 4, 6, 20, 10, 4
    align 8
    rt_trig_consts:
        qword 0x3FE45F306DC9C883 // +0:   INV_PIO2 (2/pi)
        qword 0x3FF921FB54400000 // +8:   PIO2_HI
        qword 0x3DD0B4611A600000 // +16:  PIO2_MID
        qword 0x3BA3198A2E037073 // +24:  PIO2_LO
        qword 0x3FF0000000000000 // +32:  ONE (1.0)
        qword 0x3CE952C77030AD4A // +40:  SIN_C17
        qword 0xBD6AE7F3E733B81F // +48:  SIN_C15
        qword 0x3DE6124613A86D09 // +56:  SIN_C13
        qword 0xBE5AE64567F544E4 // +64:  SIN_C11
        qword 0x3EC71DE3A556C734 // +72:  SIN_C9
        qword 0xBF2A01A01A01A01A // +80:  SIN_C7
        qword 0x3F81111111111111 // +88:  SIN_C5
        qword 0xBFC5555555555555 // +96:  SIN_C3
        qword 0x3D2AE7F3E733B81F // +104: COS_C16
        qword 0xBDA93974A8C07C9D // +112: COS_C14
        qword 0x3E21EED8EFF8D898 // +120: COS_C12
        qword 0xBE927E4FB7789F5C // +128: COS_C10
        qword 0x3EFA01A01A01A01A // +136: COS_C8
        qword 0xBF56C16C16C16C17 // +144: COS_C6
        qword 0x3FA5555555555555 // +152: COS_C4
        qword 0xBFE0000000000000 // +160: COS_C2
end

region text
    align 4
    rt_idiv_i64:
        if_abi win64_x64
            test rdx, rdx
            jz .idiv_zero_w64
            mov r8, rdx
            mov rax, rcx
            mov r9, 0x8000000000000000
            cmp rax, r9
            jne .idiv_do_w64
            cmp r8, -1
            je .idiv_min_w64
        .idiv_do_w64:
            cqo
            idiv r8
            ret
        .idiv_min_w64:
            ret
        .idiv_zero_w64:
            xor eax, eax
            ret
        elseif_arch x86
            test rsi, rsi
            jz .idiv_zero_x64
            mov rax, rdi
            mov rcx, 0x8000000000000000
            cmp rax, rcx
            jne .idiv_do_x64
            cmp rsi, -1
            je .idiv_min_x64
        .idiv_do_x64:
            cqo
            idiv rsi
            ret
        .idiv_min_x64:
            ret
        .idiv_zero_x64:
            xor eax, eax
            ret
        elseif_arch aarch64
            cbz x1, .idiv_zero_a64
            sdiv x0, x0, x1
            ret
        .idiv_zero_a64:
            mov x0, #0
            ret
        end

    align 4
    rt_imod_i64:
        if_abi win64_x64
            test rdx, rdx
            jz .imod_zero_w64
            mov r8, rdx
            mov rax, rcx
            mov r9, 0x8000000000000000
            cmp rax, r9
            jne .imod_do_w64
            cmp r8, -1
            je .imod_zero_w64
        .imod_do_w64:
            cqo
            idiv r8
            mov rax, rdx
            ret
        .imod_zero_w64:
            xor eax, eax
            ret
        elseif_arch x86
            test rsi, rsi
            jz .imod_zero_x64
            mov rax, rdi
            mov rcx, 0x8000000000000000
            cmp rax, rcx
            jne .imod_do_x64
            cmp rsi, -1
            je .imod_zero_x64
        .imod_do_x64:
            cqo
            idiv rsi
            mov rax, rdx
            ret
        .imod_zero_x64:
            xor eax, eax
            ret
        elseif_arch aarch64
            cbz x1, .imod_zero_a64
            sdiv x2, x0, x1
            msub x0, x2, x1, x0
            ret
        .imod_zero_a64:
            mov x0, #0
            ret
        end

    align 4
    rt_udiv_u64:
        if_abi win64_x64
            test rdx, rdx
            jz .udiv_zero_w64
            mov r8, rdx
            mov rax, rcx
            xor edx, edx
            div r8
            ret
        .udiv_zero_w64:
            xor eax, eax
            ret
        elseif_arch x86
            test rsi, rsi
            jz .udiv_zero_x64
            mov rax, rdi
            xor edx, edx
            div rsi
            ret
        .udiv_zero_x64:
            xor eax, eax
            ret
        elseif_arch aarch64
            cbz x1, .udiv_zero_a64
            udiv x0, x0, x1
            ret
        .udiv_zero_a64:
            mov x0, #0
            ret
        end

    align 4
    rt_umod_u64:
        if_abi win64_x64
            test rdx, rdx
            jz .umod_zero_w64
            mov r8, rdx
            mov rax, rcx
            xor edx, edx
            div r8
            mov rax, rdx
            ret
        .umod_zero_w64:
            xor eax, eax
            ret
        elseif_arch x86
            test rsi, rsi
            jz .umod_zero_x64
            mov rax, rdi
            xor edx, edx
            div rsi
            mov rax, rdx
            ret
        .umod_zero_x64:
            xor eax, eax
            ret
        elseif_arch aarch64
            cbz x1, .umod_zero_a64
            udiv x2, x0, x1
            msub x0, x2, x1, x0
            ret
        .umod_zero_a64:
            mov x0, #0
            ret
        end

    align 4
    rt_floor_div_i64:
        if_abi win64_x64
            test rdx, rdx
            jz .fdiv_zero_w64
            mov r8, rdx
            mov rax, rcx
            mov r9, 0x8000000000000000
            cmp rax, r9
            jne .fdiv_do_w64
            cmp r8, -1
            je .fdiv_done_w64
        .fdiv_do_w64:
            cqo
            idiv r8
            test rdx, rdx
            jz .fdiv_done_w64
            mov r9, rdx
            xor r9, r8
            jns .fdiv_done_w64
            dec rax
        .fdiv_done_w64:
            ret
        .fdiv_zero_w64:
            xor eax, eax
            ret
        elseif_arch x86
            test rsi, rsi
            jz .fdiv_zero_x64
            mov rax, rdi
            mov rcx, 0x8000000000000000
            cmp rax, rcx
            jne .fdiv_do_x64
            cmp rsi, -1
            je .fdiv_done_x64
        .fdiv_do_x64:
            cqo
            idiv rsi
            test rdx, rdx
            jz .fdiv_done_x64
            mov rcx, rdx
            xor rcx, rsi
            jns .fdiv_done_x64
            dec rax
        .fdiv_done_x64:
            ret
        .fdiv_zero_x64:
            xor eax, eax
            ret
        elseif_arch aarch64
            cbz x1, .fdiv_zero_a64
            sdiv x2, x0, x1
            msub x3, x2, x1, x0
            cbz x3, .fdiv_done_a64
            eor x4, x3, x1
            tbnz x4, #63, .fdiv_adj_a64
            mov x0, x2
            ret
        .fdiv_adj_a64:
            sub x0, x2, #1
            ret
        .fdiv_done_a64:
            mov x0, x2
            ret
        .fdiv_zero_a64:
            mov x0, #0
            ret
        end

    align 4
    rt_floor_mod_i64:
        if_abi win64_x64
            test rdx, rdx
            jz .fmod_zero_w64
            mov r8, rdx
            mov rax, rcx
            mov r9, 0x8000000000000000
            cmp rax, r9
            jne .fmod_do_w64
            cmp r8, -1
            je .fmod_zero_w64
        .fmod_do_w64:
            cqo
            idiv r8
            mov rax, rdx
            test rax, rax
            jz .fmod_done_w64
            mov r9, rax
            xor r9, r8
            jns .fmod_done_w64
            add rax, r8
        .fmod_done_w64:
            ret
        .fmod_zero_w64:
            xor eax, eax
            ret
        elseif_arch x86
            test rsi, rsi
            jz .fmod_zero_x64
            mov rax, rdi
            mov rcx, 0x8000000000000000
            cmp rax, rcx
            jne .fmod_do_x64
            cmp rsi, -1
            je .fmod_zero_x64
        .fmod_do_x64:
            cqo
            idiv rsi
            mov rax, rdx
            test rax, rax
            jz .fmod_done_x64
            mov rcx, rax
            xor rcx, rsi
            jns .fmod_done_x64
            add rax, rsi
        .fmod_done_x64:
            ret
        .fmod_zero_x64:
            xor eax, eax
            ret
        elseif_arch aarch64
            cbz x1, .fmod_zero_a64
            sdiv x2, x0, x1
            msub x3, x2, x1, x0
            cbz x3, .fmod_done_a64
            eor x4, x3, x1
            tbnz x4, #63, .fmod_adj_a64
            mov x0, x3
            ret
        .fmod_adj_a64:
            add x0, x3, x1
            ret
        .fmod_done_a64:
            mov x0, x3
            ret
        .fmod_zero_a64:
            mov x0, #0
            ret
        end

    align 4
    rt_f64_add:
        if_arch x86
            if_abi win64_x64
                movq xmm0, rcx
                movq xmm1, rdx
            else
                movq xmm0, rdi
                movq xmm1, rsi
            end
            addsd xmm0, xmm1
            movq rax, xmm0
            ret
        elseif_arch aarch64
            fmov d0, x0
            fmov d1, x1
            fadd d0, d0, d1
            fmov x0, d0
            ret
        end

    align 4
    rt_f64_sub:
        if_arch x86
            if_abi win64_x64
                movq xmm0, rcx
                movq xmm1, rdx
            else
                movq xmm0, rdi
                movq xmm1, rsi
            end
            subsd xmm0, xmm1
            movq rax, xmm0
            ret
        elseif_arch aarch64
            fmov d0, x0
            fmov d1, x1
            fsub d0, d0, d1
            fmov x0, d0
            ret
        end

    align 4
    rt_f64_mul:
        if_arch x86
            if_abi win64_x64
                movq xmm0, rcx
                movq xmm1, rdx
            else
                movq xmm0, rdi
                movq xmm1, rsi
            end
            mulsd xmm0, xmm1
            movq rax, xmm0
            ret
        elseif_arch aarch64
            fmov d0, x0
            fmov d1, x1
            fmul d0, d0, d1
            fmov x0, d0
            ret
        end

    align 4
    rt_f64_div:
        if_arch x86
            if_abi win64_x64
                movq xmm0, rcx
                movq xmm1, rdx
            else
                movq xmm0, rdi
                movq xmm1, rsi
            end
            divsd xmm0, xmm1
            movq rax, xmm0
            ret
        elseif_arch aarch64
            fmov d0, x0
            fmov d1, x1
            fdiv d0, d0, d1
            fmov x0, d0
            ret
        end

    align 4
    rt_i64_to_f64:
        if_arch x86
            if_abi win64_x64
                cvtsi2sd xmm0, rcx
            else
                cvtsi2sd xmm0, rdi
            end
            movq rax, xmm0
            ret
        elseif_arch aarch64
            scvtf d0, x0
            fmov x0, d0
            ret
        end

    align 4
    rt_f64_to_i64:
        if_arch x86
            if_abi win64_x64
                movq xmm0, rcx
            else
                movq xmm0, rdi
            end
            cvttsd2si rax, xmm0
            ret
        elseif_arch aarch64
            fmov d0, x0
            fcvtzs x0, d0
            ret
        end

    align 4
    rt_f64_cmp:
        if_arch x86
            if_abi win64_x64
                movq xmm0, rcx
                movq xmm1, rdx
            else
                movq xmm0, rdi
                movq xmm1, rsi
            end
            ucomisd xmm0, xmm1
            jp .fcmp_nan_x64
            jb .fcmp_lt_x64
            ja .fcmp_gt_x64
            xor eax, eax
            ret
        .fcmp_lt_x64:
            mov rax, -1
            ret
        .fcmp_gt_x64:
            mov eax, 1
            ret
        .fcmp_nan_x64:
            mov eax, 2
            ret
        elseif_arch aarch64
            fmov d0, x0
            fmov d1, x1
            fcmp d0, d1
            b.vs .fcmp_nan_a64
            b.lt .fcmp_lt_a64
            b.gt .fcmp_gt_a64
            mov x0, #0
            ret
        .fcmp_lt_a64:
            mov x0, #-1
            ret
        .fcmp_gt_a64:
            mov x0, #1
            ret
        .fcmp_nan_a64:
            mov x0, #2
            ret
        end

    align 4
    rt_f64_floor:
        do
            tail_invoke mf64.floor
        end

    align 4
    rt_f64_ceil:
        do
            tail_invoke mf64.ceil
        end

    align 4
    rt_f64_tan:
        do
            tail_invoke mf64.tan
        end

    align 4
    rt_f64_asin:
        do
            tail_invoke mf64.asin
        end

    align 4
    rt_f64_acos:
        do
            tail_invoke mf64.acos
        end

    align 4
    rt_f64_atan:
        do
            tail_invoke mf64.atan
        end

    align 4
    rt_f64_atan2:
        do
            tail_invoke mf64.atan2
        end

    align 4
    rt_f64_exp:
        do
            tail_invoke mf64.exp
        end

    align 4
    rt_f64_log:
        do
            tail_invoke mf64.log
        end

    align 4
    rt_f64_fmod:
        do
            tail_invoke mf64.fmod
        end

    align 4
    rt_f64_sqrt:
        if_arch x86
            if_abi win64_x64
                movq xmm0, rcx
            else
                movq xmm0, rdi
            end
            sqrtsd xmm0, xmm0
            movq rax, xmm0
            ret
        elseif_arch aarch64
            fmov d0, x0
            fsqrt d0, d0
            fmov x0, d0
            ret
        end

    align 16
    rt_f64_sin:
        do
            let x @ abi.arg0, r0 @ abi.ret0, tbl @ abi.t0, k @ abi.t1, tmp @ abi.arg1
            tmp := x
            tmp >>= 52
            tmp &= 0x7FF
            if tmp == 0x7FF then
                movi @r0, 0x7FF8000000000000
                ret
            end
            k := x
            k <<= 1
            if k == 0 then
                r0 := x
                ret
            end
            addr @tbl, rt_trig_consts
            if_arch x86
                movq xmm0, @x
                movsd xmm1, [@tbl + 0]
                mulsd xmm1, xmm0
                cvtsd2si @k, xmm1
                cvtsi2sd xmm1, @k
                movsd xmm2, xmm1
                mulsd xmm2, [@tbl + 8]
                subsd xmm0, xmm2
                movsd xmm2, xmm1
                mulsd xmm2, [@tbl + 16]
                subsd xmm0, xmm2
                mulsd xmm1, [@tbl + 24]
                subsd xmm0, xmm1          // xmm0 = r
                movsd xmm1, xmm0
                mulsd xmm1, xmm1          // xmm1 = r2
                mov @tmp, @k
                and @tmp, 3
                test @tmp, 1
                jnz .sin_use_cos_x64
                movsd xmm2, [@tbl + 88]
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 96]
                movapd xmm5, xmm1
                mulsd xmm5, xmm5          // xmm5 = r4
                movsd xmm3, [@tbl + 72]
                mulsd xmm3, xmm1
                addsd xmm3, [@tbl + 80]
                movsd xmm4, [@tbl + 56]
                mulsd xmm4, xmm1
                addsd xmm4, [@tbl + 64]
                mulsd xmm3, xmm5
                addsd xmm3, xmm2          // xmm3 = p03
                movsd xmm2, [@tbl + 40]
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 48]   // xmm2 = p67
                mulsd xmm1, xmm0          // xmm1 = r3
                mulsd xmm2, xmm5
                addsd xmm2, xmm4          // xmm2 = p47
                mulsd xmm5, xmm5          // xmm5 = r8
                mulsd xmm2, xmm5
                addsd xmm2, xmm3          // xmm2 = p
                mulsd xmm2, xmm1
                addsd xmm0, xmm2
                movq @r0, xmm0
                jmp .sin_sign_x64
            .sin_use_cos_x64:
                movsd xmm2, [@tbl + 152]
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 160]
                movapd xmm5, xmm1
                mulsd xmm5, xmm5          // xmm5 = r4
                movsd xmm3, [@tbl + 136]
                mulsd xmm3, xmm1
                addsd xmm3, [@tbl + 144]
                movsd xmm4, [@tbl + 120]
                mulsd xmm4, xmm1
                addsd xmm4, [@tbl + 128]
                mulsd xmm3, xmm5
                addsd xmm3, xmm2          // xmm3 = p03
                movsd xmm2, [@tbl + 104]
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 112]  // xmm2 = p67
                mulsd xmm2, xmm5
                addsd xmm2, xmm4          // xmm2 = p47
                mulsd xmm5, xmm5          // xmm5 = r8
                mulsd xmm2, xmm5
                addsd xmm2, xmm3          // xmm2 = p
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 32]
                movq @r0, xmm2
            .sin_sign_x64:
            elseif_arch aarch64
                fmov d0, @x
                ldr d1, [@tbl, #0]
                fmul d1, d1, d0
                fcvtns @k, d1
                scvtf d1, @k
                ldr d2, [@tbl, #8]
                fmsub d0, d1, d2, d0
                ldr d2, [@tbl, #16]
                fmsub d0, d1, d2, d0
                ldr d2, [@tbl, #24]
                fmsub d0, d1, d2, d0      // d0 = r
                fmul d1, d0, d0           // d1 = r2
                and @tmp, @k, #3
                tbnz @tmp, #0, .sin_use_cos_a64
                fmul d5, d1, d1           // d5 = r4
                ldr d2, [@tbl, #88]
                ldr d6, [@tbl, #96]
                fmadd d2, d2, d1, d6      // d2 = p01
                ldr d3, [@tbl, #72]
                ldr d6, [@tbl, #80]
                fmadd d3, d3, d1, d6      // d3 = p23
                ldr d4, [@tbl, #56]
                ldr d6, [@tbl, #64]
                fmadd d4, d4, d1, d6      // d4 = p45
                fmadd d3, d3, d5, d2      // d3 = p03
                ldr d2, [@tbl, #40]
                ldr d6, [@tbl, #48]
                fmadd d2, d2, d1, d6      // d2 = p67
                fmul d1, d1, d0           // d1 = r3
                fmadd d2, d2, d5, d4      // d2 = p47
                fmul d5, d5, d5           // d5 = r8
                fmadd d2, d2, d5, d3      // d2 = p
                fmadd d0, d2, d1, d0
                fmov @r0, d0
                b .sin_sign_a64
            .sin_use_cos_a64:
                fmul d5, d1, d1           // d5 = r4
                ldr d2, [@tbl, #152]
                ldr d6, [@tbl, #160]
                fmadd d2, d2, d1, d6      // d2 = p01
                ldr d3, [@tbl, #136]
                ldr d6, [@tbl, #144]
                fmadd d3, d3, d1, d6      // d3 = p23
                ldr d4, [@tbl, #120]
                ldr d6, [@tbl, #128]
                fmadd d4, d4, d1, d6      // d4 = p45
                fmadd d3, d3, d5, d2      // d3 = p03
                ldr d2, [@tbl, #104]
                ldr d6, [@tbl, #112]
                fmadd d2, d2, d1, d6      // d2 = p67
                fmadd d2, d2, d5, d4      // d2 = p47
                fmul d5, d5, d5           // d5 = r8
                fmadd d2, d2, d5, d3      // d2 = p
                ldr d6, [@tbl, #32]
                fmadd d2, d2, d1, d6
                fmov @r0, d2
            .sin_sign_a64:
            end
            tmp &= 2
            tmp <<= 62
            r0 ^= tmp
            ret
        end

    align 16
    rt_f64_cos:
        do
            let x @ abi.arg0, r0 @ abi.ret0, tbl @ abi.t0, k @ abi.t1, tmp @ abi.arg1
            tmp := x
            tmp >>= 52
            tmp &= 0x7FF
            if tmp == 0x7FF then
                movi @r0, 0x7FF8000000000000
                ret
            end
            k := x
            k <<= 1
            if k == 0 then
                movi @r0, 0x3FF0000000000000
                ret
            end
            addr @tbl, rt_trig_consts
            if_arch x86
                movq xmm0, @x
                movsd xmm1, [@tbl + 0]
                mulsd xmm1, xmm0
                cvtsd2si @k, xmm1
                cvtsi2sd xmm1, @k
                movsd xmm2, xmm1
                mulsd xmm2, [@tbl + 8]
                subsd xmm0, xmm2
                movsd xmm2, xmm1
                mulsd xmm2, [@tbl + 16]
                subsd xmm0, xmm2
                mulsd xmm1, [@tbl + 24]
                subsd xmm0, xmm1          // xmm0 = r
                movsd xmm1, xmm0
                mulsd xmm1, xmm1          // xmm1 = r2
                mov @tmp, @k
                add @tmp, 1
                and @tmp, 3
                test @tmp, 1
                jnz .cos_use_cos_x64
                movsd xmm2, [@tbl + 88]
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 96]
                movapd xmm5, xmm1
                mulsd xmm5, xmm5          // xmm5 = r4
                movsd xmm3, [@tbl + 72]
                mulsd xmm3, xmm1
                addsd xmm3, [@tbl + 80]
                movsd xmm4, [@tbl + 56]
                mulsd xmm4, xmm1
                addsd xmm4, [@tbl + 64]
                mulsd xmm3, xmm5
                addsd xmm3, xmm2          // xmm3 = p03
                movsd xmm2, [@tbl + 40]
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 48]   // xmm2 = p67
                mulsd xmm1, xmm0          // xmm1 = r3
                mulsd xmm2, xmm5
                addsd xmm2, xmm4          // xmm2 = p47
                mulsd xmm5, xmm5          // xmm5 = r8
                mulsd xmm2, xmm5
                addsd xmm2, xmm3          // xmm2 = p
                mulsd xmm2, xmm1
                addsd xmm0, xmm2
                movq @r0, xmm0
                jmp .cos_sign_x64
            .cos_use_cos_x64:
                movsd xmm2, [@tbl + 152]
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 160]
                movapd xmm5, xmm1
                mulsd xmm5, xmm5          // xmm5 = r4
                movsd xmm3, [@tbl + 136]
                mulsd xmm3, xmm1
                addsd xmm3, [@tbl + 144]
                movsd xmm4, [@tbl + 120]
                mulsd xmm4, xmm1
                addsd xmm4, [@tbl + 128]
                mulsd xmm3, xmm5
                addsd xmm3, xmm2          // xmm3 = p03
                movsd xmm2, [@tbl + 104]
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 112]  // xmm2 = p67
                mulsd xmm2, xmm5
                addsd xmm2, xmm4          // xmm2 = p47
                mulsd xmm5, xmm5          // xmm5 = r8
                mulsd xmm2, xmm5
                addsd xmm2, xmm3          // xmm2 = p
                mulsd xmm2, xmm1
                addsd xmm2, [@tbl + 32]
                movq @r0, xmm2
            .cos_sign_x64:
            elseif_arch aarch64
                fmov d0, @x
                ldr d1, [@tbl, #0]
                fmul d1, d1, d0
                fcvtns @k, d1
                scvtf d1, @k
                ldr d2, [@tbl, #8]
                fmsub d0, d1, d2, d0
                ldr d2, [@tbl, #16]
                fmsub d0, d1, d2, d0
                ldr d2, [@tbl, #24]
                fmsub d0, d1, d2, d0      // d0 = r
                fmul d1, d0, d0           // d1 = r2
                add @tmp, @k, #1
                and @tmp, @tmp, #3
                tbnz @tmp, #0, .cos_use_cos_a64
                fmul d5, d1, d1           // d5 = r4
                ldr d2, [@tbl, #88]
                ldr d6, [@tbl, #96]
                fmadd d2, d2, d1, d6      // d2 = p01
                ldr d3, [@tbl, #72]
                ldr d6, [@tbl, #80]
                fmadd d3, d3, d1, d6      // d3 = p23
                ldr d4, [@tbl, #56]
                ldr d6, [@tbl, #64]
                fmadd d4, d4, d1, d6      // d4 = p45
                fmadd d3, d3, d5, d2      // d3 = p03
                ldr d2, [@tbl, #40]
                ldr d6, [@tbl, #48]
                fmadd d2, d2, d1, d6      // d2 = p67
                fmul d1, d1, d0           // d1 = r3
                fmadd d2, d2, d5, d4      // d2 = p47
                fmul d5, d5, d5           // d5 = r8
                fmadd d2, d2, d5, d3      // d2 = p
                fmadd d0, d2, d1, d0
                fmov @r0, d0
                b .cos_sign_a64
            .cos_use_cos_a64:
                fmul d5, d1, d1           // d5 = r4
                ldr d2, [@tbl, #152]
                ldr d6, [@tbl, #160]
                fmadd d2, d2, d1, d6      // d2 = p01
                ldr d3, [@tbl, #136]
                ldr d6, [@tbl, #144]
                fmadd d3, d3, d1, d6      // d3 = p23
                ldr d4, [@tbl, #120]
                ldr d6, [@tbl, #128]
                fmadd d4, d4, d1, d6      // d4 = p45
                fmadd d3, d3, d5, d2      // d3 = p03
                ldr d2, [@tbl, #104]
                ldr d6, [@tbl, #112]
                fmadd d2, d2, d1, d6      // d2 = p67
                fmadd d2, d2, d5, d4      // d2 = p47
                fmul d5, d5, d5           // d5 = r8
                fmadd d2, d2, d5, d3      // d2 = p
                ldr d6, [@tbl, #32]
                fmadd d2, d2, d1, d6
                fmov @r0, d2
            .cos_sign_a64:
            end
            tmp &= 2
            tmp <<= 62
            r0 ^= tmp
            ret
        end

    align 4
    rt_sin_addr:
        do
            let r0 @ abi.ret0
            addr @r0, rt_f64_sin
            ret
        end

    align 4
    rt_cos_addr:
        do
            let r0 @ abi.ret0
            addr @r0, rt_f64_cos
            ret
        end

    align 4
    rt_memcpy:
        do
            tail_invoke smem.copy
        end

    align 4
    rt_memset:
        do
            tail_invoke smem.set
        end

    align 4
    rt_memeq:
        do
            tail_invoke smem.eq
        end

    align 4
    rt_find_byte:
        do
            tail_invoke sscan.find_byte
        end

    align 4
    rt_find_byte3:
        do
            tail_invoke sscan.find_byte3
        end

    align 4
    rt_scan_i64:
        do
            tail_invoke sparse.scan_i64
        end

    align 4
    rt_scan_f64_bits:
        do
            tail_invoke sparse.scan_f64_bits
        end

    align 4
    rt_seg_init:
        do
            tail_invoke seg.seg_init
        end

    align 4
    rt_seg_alloc:
        do
            tail_invoke seg.seg_alloc
        end

    align 4
    rt_seg_free:
        do
            tail_invoke seg.seg_free
        end

    align 4
    rt_seg_realloc:
        do
            tail_invoke seg.seg_realloc
        end

    align 4
    rt_find_mem:
        do
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let s_hay @ abi.s0, s_hlen @ abi.s1
            frame save abi.lr, abi.s0, abi.s1, locals(nd: u8[24]), align 16
                s_hay := a0
                s_hlen := a1
                addr_stack @a0, frame.nd
                a1 := a2
                a2 := a3
                invoke sscan.mem_needle_init
                a0 := s_hay
                a1 := s_hlen
                addr_stack @a2, frame.nd
                invoke sscan.find_mem
            end
            ret
        end

    // Leaf 6-ABI SipHash-1-3: rt_siphash13_64(k0, k1, ptr, len: u32) -> u64
    // 0-stack leaf on SysV/Darwin/ARM64; 1 saved reg (rbx) on Win64 x64.
    // Guard-page & NULL(len==0) safe; precomputes (orig_len & 0xFF) << 56 before block loop.
    align 16
    rt_siphash13_64:
        if_abi win64_x64
            push rbx
            mov r10, 0x736f6d6570736575
            xor r10, rcx                // v0
            mov r11, 0x646f72616e646f6d
            xor r11, rdx                // v1
            mov rax, 0x6c7967656e657261
            xor rcx, rax                // v2
            mov rax, 0x7465646279746573
            xor rdx, rax                // v3
            mov r9d, r9d                // zero-extend u32 len
            mov rbx, r9
            shl rbx, 56                 // b = (orig_len & 0xFF) << 56
        .sh_blk_w64:
            cmp r9, 8
            jb .sh_tail_w64
            mov rax, qword [r8]
            add r8, 8
            sub r9, 8
            xor rdx, rax
            add r10, r11
            rol r11, 13
            xor r11, r10
            rol r10, 32
            add rcx, rdx
            rol rdx, 16
            xor rdx, rcx
            add r10, rdx
            rol rdx, 21
            xor rdx, r10
            add rcx, r11
            rol r11, 17
            xor r11, rcx
            rol rcx, 32
            xor r10, rax
            jmp .sh_blk_w64
        .sh_tail_w64:
            xor eax, eax
        .sh_tloop_w64:
            sub r9, 1
            jb .sh_tdone_w64
            shl rax, 8
            mov al, byte [r8 + r9]
            jmp .sh_tloop_w64
        .sh_tdone_w64:
            or rbx, rax
            xor rdx, rbx
            add r10, r11
            rol r11, 13
            xor r11, r10
            rol r10, 32
            add rcx, rdx
            rol rdx, 16
            xor rdx, rcx
            add r10, rdx
            rol rdx, 21
            xor rdx, r10
            add rcx, r11
            rol r11, 17
            xor r11, rcx
            rol rcx, 32
            xor r10, rbx
            xor rcx, 0xFF
            mov r9d, 3
        .sh_fin_w64:
            add r10, r11
            rol r11, 13
            xor r11, r10
            rol r10, 32
            add rcx, rdx
            rol rdx, 16
            xor rdx, rcx
            add r10, rdx
            rol rdx, 21
            xor rdx, r10
            add rcx, r11
            rol r11, 17
            xor r11, rcx
            rol rcx, 32
            sub r9d, 1
            jnz .sh_fin_w64
            mov rax, r10
            xor rax, r11
            xor rax, rcx
            xor rax, rdx
            pop rbx
            ret
        elseif_arch x86
            mov r8, 0x736f6d6570736575
            xor r8, rdi                 // v0
            mov r9, 0x646f72616e646f6d
            xor r9, rsi                 // v1
            mov r10, 0x6c7967656e657261
            xor r10, rdi                // v2
            mov r11, 0x7465646279746573
            xor r11, rsi                // v3
            mov ecx, ecx                // zero-extend u32 len
            mov rdi, rcx
            shl rdi, 56                 // b = (orig_len & 0xFF) << 56
        .sh_blk_x64:
            cmp rcx, 8
            jb .sh_tail_x64
            mov rax, qword [rdx]
            add rdx, 8
            sub rcx, 8
            xor r11, rax
            add r8, r9
            rol r9, 13
            xor r9, r8
            rol r8, 32
            add r10, r11
            rol r11, 16
            xor r11, r10
            add r8, r11
            rol r11, 21
            xor r11, r8
            add r10, r9
            rol r9, 17
            xor r9, r10
            rol r10, 32
            xor r8, rax
            jmp .sh_blk_x64
        .sh_tail_x64:
            xor eax, eax
        .sh_tloop_x64:
            sub rcx, 1
            jb .sh_tdone_x64
            shl rax, 8
            mov al, byte [rdx + rcx]
            jmp .sh_tloop_x64
        .sh_tdone_x64:
            or rdi, rax
            xor r11, rdi
            add r8, r9
            rol r9, 13
            xor r9, r8
            rol r8, 32
            add r10, r11
            rol r11, 16
            xor r11, r10
            add r8, r11
            rol r11, 21
            xor r11, r8
            add r10, r9
            rol r9, 17
            xor r9, r10
            rol r10, 32
            xor r8, rdi
            xor r10, 0xFF
            mov esi, 3
        .sh_fin_x64:
            add r8, r9
            rol r9, 13
            xor r9, r8
            rol r8, 32
            add r10, r11
            rol r11, 16
            xor r11, r10
            add r8, r11
            rol r11, 21
            xor r11, r8
            add r10, r9
            rol r9, 17
            xor r9, r10
            rol r10, 32
            sub esi, 1
            jnz .sh_fin_x64
            mov rax, r8
            xor rax, r9
            xor rax, r10
            xor rax, r11
            ret
        elseif_arch aarch64
            movz x4, #0x6575
            movk x4, #0x7073, lsl #16
            movk x4, #0x6d65, lsl #32
            movk x4, #0x736f, lsl #48
            eor x4, x4, x0              // v0
            movz x5, #0x6f6d
            movk x5, #0x6e64, lsl #16
            movk x5, #0x7261, lsl #32
            movk x5, #0x646f, lsl #48
            eor x5, x5, x1              // v1
            movz x6, #0x7261
            movk x6, #0x6e65, lsl #16
            movk x6, #0x6765, lsl #32
            movk x6, #0x6c79, lsl #48
            eor x6, x6, x0              // v2
            movz x7, #0x6573
            movk x7, #0x7974, lsl #16
            movk x7, #0x6462, lsl #32
            movk x7, #0x7465, lsl #48
            eor x7, x7, x1              // v3
            mov w3, w3                  // zero-extend u32 len
            lsl x9, x3, #56             // b = (orig_len & 0xFF) << 56
        .sh_blk_a64:
            cmp x3, #8
            b.lo .sh_tail_a64
            ldr x10, [x2], #8
            sub x3, x3, #8
            eor x7, x7, x10
            add x4, x4, x5
            ror x5, x5, #51
            eor x5, x5, x4
            ror x4, x4, #32
            add x6, x6, x7
            ror x7, x7, #48
            eor x7, x7, x6
            add x4, x4, x7
            ror x7, x7, #43
            eor x7, x7, x4
            add x6, x6, x5
            ror x5, x5, #47
            eor x5, x5, x6
            ror x6, x6, #32
            eor x4, x4, x10
            b .sh_blk_a64
        .sh_tail_a64:
            mov x10, #0
        .sh_tloop_a64:
            cbz x3, .sh_tdone_a64
            sub x3, x3, #1
            ldrb w11, [x2, x3]
            lsl x10, x10, #8
            orr x10, x10, x11
            b .sh_tloop_a64
        .sh_tdone_a64:
            orr x9, x9, x10
            eor x7, x7, x9
            add x4, x4, x5
            ror x5, x5, #51
            eor x5, x5, x4
            ror x4, x4, #32
            add x6, x6, x7
            ror x7, x7, #48
            eor x7, x7, x6
            add x4, x4, x7
            ror x7, x7, #43
            eor x7, x7, x4
            add x6, x6, x5
            ror x5, x5, #47
            eor x5, x5, x6
            ror x6, x6, #32
            eor x4, x4, x9
            eor x6, x6, #0xFF
            mov w11, #3
        .sh_fin_a64:
            add x4, x4, x5
            ror x5, x5, #51
            eor x5, x5, x4
            ror x4, x4, #32
            add x6, x6, x7
            ror x7, x7, #48
            eor x7, x7, x6
            add x4, x4, x7
            ror x7, x7, #43
            eor x7, x7, x4
            add x6, x6, x5
            ror x5, x5, #47
            eor x5, x5, x6
            ror x6, x6, #32
            subs w11, w11, #1
            b.ne .sh_fin_a64
            eor x0, x4, x5
            eor x0, x0, x6
            eor x0, x0, x7
            ret
        end

    align 4
    rt_memcmp:
        do
            let a @ abi.arg0, b @ abi.arg1, n @ abi.arg2, r0 @ abi.ret0, i @ abi.t0, x @ abi.t1, y @ abi.arg3
            i = 0
            while i <u n do
                x := n
                x -= i
                if x <u 8 then
                    break
                end
                x = mem64[a + i]
                y = mem64[b + i]
                if x ~= y then
                    break
                end
                i += 8
            end
            while i <u n do
                x = mem8[a + i]
                y = mem8[b + i]
                if x ~= y then
                    if x <u y then
                        r0 = -1
                    else
                        r0 = 1
                    end
                    ret
                end
                i += 1
            end
            r0 = 0
            ret
        end

    align 4
    rt_str_ptr:
        do
            let id @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
            if id >=u RT_STR_COUNT then
                id = 0
            end
            addr @t0, rs_offs
            t1 := id
            t1 <<= 2
            t1 = mem32[t0 + t1]
            addr @t0, rs_0
            r0 := t0
            r0 += t1
            ret
        end

    align 4
    rt_str_len:
        do
            let id @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
            if id >=u RT_STR_COUNT then
                id = 0
            end
            addr @t0, rs_lens
            r0 = mem8[t0 + id]
            ret
        end

    align 4
    rt_host_call:
        if_abi win64_x64
            test rcx, rcx
            jz .hc_null_w64
            sub rsp, 40
            mov r10, rcx
            mov rcx, rdx
            mov rdx, r8
            mov r8, r9
            call r10  // advise:contract rt_host_dispatch_cb
            add rsp, 40
            ret
        .hc_null_w64:
            mov rax, -1
            ret
        elseif_arch x86
            test rdi, rdi
            jz .hc_null_x64
            sub rsp, 8
            mov rax, rdi
            mov rdi, rsi
            mov rsi, rdx
            mov rdx, rcx
            call rax  // advise:contract rt_host_dispatch_cb
            add rsp, 8
            ret
        .hc_null_x64:
            mov rax, -1
            ret
        elseif_arch aarch64
            cbz x0, .hc_null_a64
            stp x29, x30, [sp, #-16]!
            mov x9, x0
            mov x0, x1
            mov x1, x2
            mov x2, x3
            blr x9  // advise:contract rt_host_dispatch_cb
            ldp x29, x30, [sp], #16
            ret
        .hc_null_a64:
            mov x0, #-1
            ret
        end

    align 4
    rt_call_u64_u64:
        do
            let fn @ abi.t0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
            if a0 == 0 then
                r0 = 0
                ret
            end
            frame save abi.lr, align 16
                fn := a0
                a0 := a1
                a1 := a2
                invoke_ind @fn // advise:contract rt_u64_u64_cb
            end
            ret
        end
end
