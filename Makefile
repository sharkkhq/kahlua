# Kahlua — Freestanding Lua 5.5 VM in Hydro & Portable Sapphire Assembly

# Keep Sapphire and Hydro together when using a local toolchain.
LOCAL_SAPPHIRE := $(firstword $(wildcard ../sapphire/sapphire $(HOME)/Sharkk/sapphire/sapphire))
SAPPHIRE  ?= $(or $(shell command -v sapphire),$(LOCAL_SAPPHIRE),sapphire)
HYDRO     ?= $(if $(findstring /,$(SAPPHIRE)),$(dir $(SAPPHIRE)))hydro
BUILD_DIR ?= build

QEMU_A64  ?= qemu-aarch64

UNAME_S := $(shell uname -s)
UNAME_M := $(shell uname -m)
ifeq ($(UNAME_S),Darwin)
  HOST_ABI := darwin_a64
  HOST_CLI := $(BUILD_DIR)/kahlua_cli_darwin_a64
  CODESIGN = codesign -s - -f $@
else ifeq ($(UNAME_M),aarch64)
  HOST_ABI := aapcs64
  HOST_CLI := $(BUILD_DIR)/kahlua_cli_arm64
  CODESIGN = @true
else ifeq ($(UNAME_M),arm64)
  HOST_ABI := aapcs64
  HOST_CLI := $(BUILD_DIR)/kahlua_cli_arm64
  CODESIGN = @true
else
  HOST_ABI := sysv_x64
  HOST_CLI := $(BUILD_DIR)/kahlua_cli_x64
  CODESIGN = @true
endif

HOST_CLI_BIN := $(BUILD_DIR)/kahlua_host

KAHLUA_COMMON_DEPS := kahlua/lib.asm kahlua/vm_loop.asm kahlua/jit_rt.asm kahlua/disasm.asm kahlua/vm.asm kahlua/comp.asm kahlua/std.asm kahlua/core.asm kahlua/rt.asm

.PHONY: all hydro cli host-cli test test-host test-cases test-jit test-arm64 test-arm64-jit test-host-cli check-lua bench bench-compare exe gex check clean

all: check test exe

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

# Recompile Hydro (.hydro) sources to portable dual-arch Sapphire assembly (.asm)
# Hydro `export struct/function` emits typed `// hydro:` interop headers automatically.
hydro: kahlua/core.asm kahlua/std.asm kahlua/comp.asm kahlua/jit_x64.asm kahlua/jit_a64.asm kahlua/disasm.asm kahlua/vm.asm

kahlua/core.asm: src/core.hydro kahlua/rt.asm kahlua/jit_rt.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/std.asm: src/std.hydro kahlua/core.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/comp.asm: src/comp.hydro kahlua/core.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/jit_x64.asm: src/jit_x64.hydro kahlua/core.asm kahlua/jit_rt.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/jit_a64.asm: src/jit_a64.hydro kahlua/core.asm kahlua/jit_rt.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/disasm.asm: src/disasm.hydro kahlua/core.asm kahlua/rt.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/vm.asm: src/vm.hydro kahlua/core.asm kahlua/std.asm kahlua/comp.asm
	$(HYDRO) compile -t portable $< -o $@

# Portable multi-OS/arch CLI runners (sysv_x64, darwin_x64, aapcs64, win64_a64, darwin_a64)
cli: $(BUILD_DIR)/kahlua_cli_x64 $(BUILD_DIR)/kahlua_cli_darwin_x64 $(BUILD_DIR)/kahlua_cli_arm64 $(BUILD_DIR)/kahlua_cli_win64_a64.exe $(BUILD_DIR)/kahlua_cli_darwin_a64

$(BUILD_DIR)/kahlua_cli_x64: tests/cli.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_x64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 -o $@ tests/cli.asm
	@chmod +x $@

$(BUILD_DIR)/kahlua_cli_darwin_x64: tests/cli.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_x64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target darwin_x64 -o $@ tests/cli.asm
	@chmod +x $@

$(BUILD_DIR)/kahlua_cli_arm64: tests/cli.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_a64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target aapcs64 -o $@ tests/cli.asm
	@chmod +x $@

$(BUILD_DIR)/kahlua_cli_win64_a64.exe: tests/cli.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_a64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target win64_a64 -o $@ tests/cli.asm

$(BUILD_DIR)/kahlua_cli_darwin_a64: tests/cli.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_a64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target darwin_a64 -o $@ tests/cli.asm
	@chmod +x $@
	$(CODESIGN)

# Standalone cross-OS opt-in host CLI (separate from freestanding kahlua/lib.asm)
host-cli: $(HOST_CLI_BIN)

$(HOST_CLI_BIN): cli/kahlua_host.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_x64.asm kahlua/jit_a64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target $(HOST_ABI) -o $@ cli/kahlua_host.asm
	@chmod +x $@
	$(CODESIGN)

# Native non-Python data-driven test case runner (built for HOST_ABI)
# Sapphire 2.0 pruning can misalign osproc.find_on_path on AArch64.
$(BUILD_DIR)/run_cases: tests/run_cases.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --no-prune --target $(HOST_ABI) -o $@ tests/run_cases.asm
	@chmod +x $@
	$(CODESIGN)

# Native 20-test ABI/embedding suite (built for HOST_ABI)
$(BUILD_DIR)/kahlua_test: tests/host_test.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_x64.asm kahlua/jit_a64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target $(HOST_ABI) -o $@ tests/host_test.asm
	@chmod +x $@
	$(CODESIGN)

test-host: $(BUILD_DIR)/kahlua_test
	./$(BUILD_DIR)/kahlua_test

test-cases: $(BUILD_DIR)/run_cases $(HOST_CLI)
	./$(BUILD_DIR)/run_cases tests/cases ./$(HOST_CLI)

test-jit: $(BUILD_DIR)/run_cases $(HOST_CLI)
	./$(BUILD_DIR)/run_cases tests/cases ./$(HOST_CLI) --jit

test-arm64: $(BUILD_DIR)/run_cases $(BUILD_DIR)/kahlua_cli_arm64
	./$(BUILD_DIR)/run_cases tests/cases $(QEMU_A64) ./$(BUILD_DIR)/kahlua_cli_arm64

test-arm64-jit: $(BUILD_DIR)/run_cases $(BUILD_DIR)/kahlua_cli_arm64
	./$(BUILD_DIR)/run_cases tests/cases $(QEMU_A64) ./$(BUILD_DIR)/kahlua_cli_arm64 --jit

check-lua: $(HOST_CLI_BIN)
	@ok_files=$$(grep -L '^-- expect-err: COMP' tests/cases/*.lua) && ./$(HOST_CLI_BIN) --check $$ok_files tests/host_cli_smoke.lua || (echo "FAIL: kahlua_host --check on valid corpus"; exit 1)
	@for f in $$(grep -l '^-- expect-err: COMP' tests/cases/*.lua); do \
	    if ./$(HOST_CLI_BIN) --check "$$f" 2>/dev/null; then echo "FAIL: expected compile error on $$f"; exit 1; fi; \
	done
	@echo "PASS: check-lua (all valid & expect-err: COMP files verified by kahlua_host --check)"

test-host-cli: $(HOST_CLI_BIN) check-lua
	@out=$$(./$(HOST_CLI_BIN) -e "print(21*2)") && test "$$out" = "42" || (echo "FAIL: kahlua_host -e"; exit 1)
	@out=$$(./$(HOST_CLI_BIN) tests/host_cli_smoke.lua alpha beta) && test "$$out" = "ok-host-cli" || (echo "FAIL: kahlua_host smoke (interp): $$out"; exit 1)
	@out=$$(./$(HOST_CLI_BIN) --jit tests/host_cli_smoke.lua alpha beta) && test "$$out" = "ok-host-cli" || (echo "FAIL: kahlua_host smoke (--jit): $$out"; exit 1)
	@./$(HOST_CLI_BIN) --compile -s -o $(BUILD_DIR)/smoke_kbc.kbc -e "local a, b = 'kbc', '42'; local s = 0; for i = 1, 5 do s = s + i end; print(a .. '-' .. b .. '-' .. s)" || (echo "FAIL: kahlua_host --compile"; exit 1)
	@./$(HOST_CLI_BIN) --check $(BUILD_DIR)/smoke_kbc.kbc || (echo "FAIL: kahlua_host --check .kbc"; exit 1)
	@./$(HOST_CLI_BIN) -l -l $(BUILD_DIR)/smoke_kbc.kbc | grep -q "FOR_LOOP" || (echo "FAIL: kahlua_host -l -l .kbc"; exit 1)
	@out=$$(./$(HOST_CLI_BIN) $(BUILD_DIR)/smoke_kbc.kbc) && test "$$out" = "kbc-42-15" || (echo "FAIL: kahlua_host run .kbc: $$out"; exit 1)
	@out=$$(./$(HOST_CLI_BIN) --jit $(BUILD_DIR)/smoke_kbc.kbc) && test "$$out" = "kbc-42-15" || (echo "FAIL: kahlua_host --jit run .kbc: $$out"; exit 1)
	@./$(HOST_CLI_BIN) --compile -o $(BUILD_DIR)/host_cli_smoke.lua.kbc tests/host_cli_smoke.lua && ./$(HOST_CLI_BIN) --check $(BUILD_DIR)/host_cli_smoke.lua.kbc || (echo "FAIL: kahlua_host compile+check host_cli_smoke.lua"; exit 1)
	@rm -f $(BUILD_DIR)/smoke_kbc.kbc $(BUILD_DIR)/host_cli_smoke.lua.kbc
	@echo "PASS: test-host-cli (-e, interp/jit smoke, --check, --compile -s, -l -l, .kbc exec)"

ifeq ($(HOST_ABI),sysv_x64)
test: test-host test-cases test-jit test-arm64 test-arm64-jit test-host-cli
else
test: test-host test-cases test-jit test-host-cli
endif

# Compile-time Tier 1 typing benchmark (RDTSC cycles/compile & cycles/byte)
bench: hydro | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 -o $(BUILD_DIR)/kahlua_bench_comp tests/bench_comp.asm
	@chmod +x $(BUILD_DIR)/kahlua_bench_comp
	./$(BUILD_DIR)/kahlua_bench_comp

# Standalone cross-runtime benchmarks (Kahlua vs PUC Lua vs LuaJIT vs Luau)
$(BUILD_DIR)/kahlua_bench_cli: bench/cli_bench.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_x64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 --prune -o $@ bench/cli_bench.asm
	@chmod +x $@

$(BUILD_DIR)/bench_measure: bench/measure.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 -o $@ bench/measure.asm
	@chmod +x $@

bench-compare: $(BUILD_DIR)/kahlua_bench_cli $(BUILD_DIR)/bench_measure
	python3 bench/run_bench.py

# Dual-arch (x86_64 + aarch64) freestanding EXE1 smoke builds
exe: hydro | $(BUILD_DIR)
	$(SAPPHIRE) build --emit exe --target sysv_x64 --prune -o $(BUILD_DIR)/kahlua_smoke_x64.exe tests/exe_smoke.asm
	$(SAPPHIRE) build --emit exe --target aapcs64  --prune -o $(BUILD_DIR)/kahlua_smoke_arm64.exe tests/exe_smoke.asm

gex: exe

# Static multi-OS/arch Sapphire contract verification (6-ABI runtime + 5-ABI full binaries)
check: hydro
	$(SAPPHIRE) check --check-unemitted --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --contracts kahlua/rt.asm
	$(SAPPHIRE) check --check-unemitted --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --contracts kahlua/jit_rt.asm
	$(SAPPHIRE) check --emit exe --prune --target sysv_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --contracts tests/exe_smoke.asm
	$(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_a64 --contracts tests/host_test.asm
	$(SAPPHIRE) check --target sysv_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --contracts tests/cli.asm
	$(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_a64 --contracts tests/run_cases.asm
	$(SAPPHIRE) check --target sysv_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --contracts cli/kahlua_host.asm

clean:
	rm -rf $(BUILD_DIR)
