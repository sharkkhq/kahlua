# Kahlua — Freestanding Lua 5.5 VM in Hydro & Portable Sapphire Assembly

SAPPHIRE  ?= $(HOME)/Projects/sapphire/sapphire
HYDRO     ?= $(HOME)/Projects/sapphire/hydro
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

KAHLUA_COMMON_DEPS := kahlua/lib.asm kahlua/vm_loop.asm kahlua/jit_rt.asm kahlua/vm.asm kahlua/comp.asm kahlua/std.asm kahlua/core.asm kahlua/rt.asm

.PHONY: all hydro cli test test-host test-cases test-jit test-arm64 test-arm64-jit bench bench-compare exe gex check clean

all: check test exe

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

# Recompile Hydro (.hydro) sources to portable dual-arch Sapphire assembly (.asm)
# Hydro `export struct/function` emits typed `// hydro:` interop headers automatically.
hydro: kahlua/core.asm kahlua/std.asm kahlua/comp.asm kahlua/jit_x64.asm kahlua/jit_a64.asm kahlua/vm.asm

kahlua/core.asm: src/core.hydro kahlua/rt.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/std.asm: src/std.hydro kahlua/core.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/comp.asm: src/comp.hydro kahlua/core.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/jit_x64.asm: src/jit_x64.hydro kahlua/core.asm kahlua/jit_rt.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/jit_a64.asm: src/jit_a64.hydro kahlua/core.asm kahlua/jit_rt.asm
	$(HYDRO) compile -t portable $< -o $@

kahlua/vm.asm: src/vm.hydro kahlua/core.asm kahlua/std.asm kahlua/comp.asm
	$(HYDRO) compile -t portable $< -o $@

# Portable multi-OS/arch CLI runners (sysv_x64 + aapcs64 + darwin_a64)
cli: $(BUILD_DIR)/kahlua_cli_x64 $(BUILD_DIR)/kahlua_cli_arm64 $(BUILD_DIR)/kahlua_cli_darwin_a64

$(BUILD_DIR)/kahlua_cli_x64: tests/cli.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_x64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 -o $@ tests/cli.asm
	@chmod +x $@

$(BUILD_DIR)/kahlua_cli_arm64: tests/cli.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_a64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target aapcs64 -o $@ tests/cli.asm
	@chmod +x $@

$(BUILD_DIR)/kahlua_cli_darwin_a64: tests/cli.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_a64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target darwin_a64 -o $@ tests/cli.asm
	@chmod +x $@
	$(CODESIGN)

# Native non-Python data-driven test case runner (built for HOST_ABI)
$(BUILD_DIR)/run_cases: tests/run_cases.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target $(HOST_ABI) -o $@ tests/run_cases.asm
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

ifeq ($(HOST_ABI),sysv_x64)
test: test-host test-cases test-jit test-arm64 test-arm64-jit
else
test: test-host test-cases test-jit
endif

# Compile-time Tier 1 typing benchmark (RDTSC cycles/compile & cycles/byte)
bench: | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 -o $(BUILD_DIR)/kahlua_bench_comp tests/bench_comp.asm
	@chmod +x $(BUILD_DIR)/kahlua_bench_comp
	./$(BUILD_DIR)/kahlua_bench_comp

# Standalone cross-runtime benchmarks (Kahlua vs PUC Lua vs LuaJIT vs Luau)
$(BUILD_DIR)/kahlua_bench_cli: bench/cli_bench.asm $(KAHLUA_COMMON_DEPS) kahlua/jit_x64.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 -o $@ bench/cli_bench.asm
	@chmod +x $@

$(BUILD_DIR)/bench_measure: bench/measure.asm | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 -o $@ bench/measure.asm
	@chmod +x $@

bench-compare: $(BUILD_DIR)/kahlua_bench_cli $(BUILD_DIR)/bench_measure
	python3 bench/run_bench.py

# Dual-arch (x86_64 + aarch64) freestanding EXE1 smoke builds
exe: | $(BUILD_DIR)
	$(SAPPHIRE) build --emit exe --target sysv_x64 --prune -o $(BUILD_DIR)/kahlua_smoke_x64.exe tests/exe_smoke.asm
	$(SAPPHIRE) build --emit exe --target aapcs64  --prune -o $(BUILD_DIR)/kahlua_smoke_arm64.exe tests/exe_smoke.asm

gex: exe

# Static multi-OS/arch Sapphire contract verification (sysv_x64, aapcs64, darwin_a64)
check:
	$(SAPPHIRE) check --emit exe --prune --target sysv_x64,aapcs64,darwin_a64 --contracts tests/exe_smoke.asm
	$(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_a64 --contracts tests/host_test.asm
	$(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_a64 --contracts tests/cli.asm
	$(SAPPHIRE) check --target sysv_x64,aapcs64,darwin_a64 --contracts tests/run_cases.asm

clean:
	rm -rf $(BUILD_DIR)
