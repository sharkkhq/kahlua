# Kahlua — Freestanding Lua 5.5 VM in Hydro & Portable Kyogre Assembly

KYOGRE    ?= $(HOME)/projects/kyogre/kyogre
HYDRO     ?= $(HOME)/projects/kyogre/hydro
BUILD_DIR ?= build

.PHONY: all hydro test gex check clean

all: check test gex

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

# Recompile Hydro (.hydro) sources to portable dual-arch Kyogre assembly (.asm)
# Note: preserves `// hydro:` module interop headers (.hdr) for downstream Hydro modules.
hydro: kahlua/kahlua_core.asm kahlua/kahlua_std.asm kahlua/kahlua_comp.asm kahlua/kahlua_vm.asm

kahlua/kahlua_core.asm: kahlua/kahlua_core.hydro kahlua/kahlua_core.hdr kahlua/kahlua_rt.asm | $(BUILD_DIR)
	$(HYDRO) compile -t portable $< -o $(BUILD_DIR)/kahlua_core.gen.asm
	cat kahlua/kahlua_core.hdr $(BUILD_DIR)/kahlua_core.gen.asm > $@

kahlua/kahlua_std.asm: kahlua/kahlua_std.hydro kahlua/kahlua_std.hdr kahlua/kahlua_core.asm | $(BUILD_DIR)
	$(HYDRO) compile -t portable $< -o $(BUILD_DIR)/kahlua_std.gen.asm
	cat kahlua/kahlua_std.hdr $(BUILD_DIR)/kahlua_std.gen.asm > $@

kahlua/kahlua_comp.asm: kahlua/kahlua_comp.hydro kahlua/kahlua_comp.hdr kahlua/kahlua_core.asm | $(BUILD_DIR)
	$(HYDRO) compile -t portable $< -o $(BUILD_DIR)/kahlua_comp.gen.asm
	cat kahlua/kahlua_comp.hdr $(BUILD_DIR)/kahlua_comp.gen.asm > $@

kahlua/kahlua_vm.asm: kahlua/kahlua_vm.hydro kahlua/kahlua_core.asm kahlua/kahlua_std.asm kahlua/kahlua_comp.asm | $(BUILD_DIR)
	$(HYDRO) compile -t portable $< -o $@

# Native Linux x86_64 19-test Lua 5.5 conformance & stress suite
test: | $(BUILD_DIR)
	$(KYOGRE) build --target sysv_x64 -o $(BUILD_DIR)/kahlua_test tests/host_test.asm
	@chmod +x $(BUILD_DIR)/kahlua_test
	./$(BUILD_DIR)/kahlua_test

# Dual-arch (x86_64 + aarch64) freestanding GEX1 smoke builds
gex: | $(BUILD_DIR)
	$(KYOGRE) build --emit gex --target sysv_x64 --prune -o $(BUILD_DIR)/kahlua_smoke_x64.exe tests/gex_smoke.asm
	$(KYOGRE) build --emit gex --target aapcs64  --prune -o $(BUILD_DIR)/kahlua_smoke_arm64.exe tests/gex_smoke.asm

# Static dual-arch Kyogre contract verification
check:
	$(KYOGRE) check --emit gex --prune --target sysv_x64,aapcs64 --contracts tests/gex_smoke.asm

clean:
	rm -rf $(BUILD_DIR)
