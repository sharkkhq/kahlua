# Kahlua — Freestanding Lua 5.5 VM in Hydro & Portable Sapphire Assembly

SAPPHIRE  ?= $(HOME)/Projects/sapphire/sapphire
HYDRO     ?= $(HOME)/Projects/sapphire/hydro
BUILD_DIR ?= build

.PHONY: all hydro test exe gex check clean

all: check test exe

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

# Recompile Hydro (.hydro) sources to portable dual-arch Sapphire assembly (.asm)
# Note: preserves `// hydro:` module interop headers (.hdr) for downstream Hydro modules.
hydro: kahlua/core.asm kahlua/std.asm kahlua/comp.asm kahlua/vm.asm

kahlua/core.asm: src/core.hydro src/core.hdr kahlua/rt.asm | $(BUILD_DIR)
	$(HYDRO) compile -t portable $< -o $(BUILD_DIR)/core.gen.asm
	cat src/core.hdr $(BUILD_DIR)/core.gen.asm > $@

kahlua/std.asm: src/std.hydro src/std.hdr kahlua/core.asm | $(BUILD_DIR)
	$(HYDRO) compile -t portable $< -o $(BUILD_DIR)/std.gen.asm
	cat src/std.hdr $(BUILD_DIR)/std.gen.asm > $@

kahlua/comp.asm: src/comp.hydro src/comp.hdr kahlua/core.asm | $(BUILD_DIR)
	$(HYDRO) compile -t portable $< -o $(BUILD_DIR)/comp.gen.asm
	cat src/comp.hdr $(BUILD_DIR)/comp.gen.asm > $@

kahlua/vm.asm: src/vm.hydro kahlua/core.asm kahlua/std.asm kahlua/comp.asm | $(BUILD_DIR)
	$(HYDRO) compile -t portable $< -o $@

# Native Linux x86_64 19-test Lua 5.5 conformance & stress suite
test: | $(BUILD_DIR)
	$(SAPPHIRE) build --target sysv_x64 -o $(BUILD_DIR)/kahlua_test tests/host_test.asm
	@chmod +x $(BUILD_DIR)/kahlua_test
	./$(BUILD_DIR)/kahlua_test

# Dual-arch (x86_64 + aarch64) freestanding EXE1 smoke builds
exe: | $(BUILD_DIR)
	$(SAPPHIRE) build --emit exe --target sysv_x64 --prune -o $(BUILD_DIR)/kahlua_smoke_x64.exe tests/exe_smoke.asm
	$(SAPPHIRE) build --emit exe --target aapcs64  --prune -o $(BUILD_DIR)/kahlua_smoke_arm64.exe tests/exe_smoke.asm

gex: exe

# Static dual-arch Sapphire contract verification
check:
	$(SAPPHIRE) check --emit exe --prune --target sysv_x64,aapcs64 --contracts tests/exe_smoke.asm

clean:
	rm -rf $(BUILD_DIR)
