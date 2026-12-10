# Makefile for RV32I Core - Centralized Build System

# --- Tools ---
VERILATOR = verilator
CXX = g++
SDL_CFLAGS = $(shell sdl2-config --cflags)
SDL_LDFLAGS = $(shell sdl2-config --libs)
PWD = $(shell pwd)

# --- Directories ---
SRC_DIR = src
CORE_DIR = src/core
CORE_MODULES_DIR = src/core/modules
CORE_UTILS_DIR = src/core/utils
MEM_DIR = src/memory
PERIPH_DIR = src/peripherals
SIM_DIR = sim
BUILD_DIR = build
# One Verilator output directory PER MODE. They used to share build/obj_dir,
# which meant building the GUI simulator left object files compiled with SDL
# flags where the headless build's incremental sub-make could later reuse them
# (Verilator does not rewrite generated sources whose content is unchanged, so a
# stale .o can outlive the mode switch). Separate dirs make each simulator's
# incremental state independent, which is what lets the runner build every time.
OBJ_DIR_HEADLESS = $(BUILD_DIR)/obj_dir_headless
OBJ_DIR_GUI      = $(BUILD_DIR)/obj_dir_gui
OBJ_DIR_COV      = $(BUILD_DIR)/obj_dir_cov

# --- Files ---
VERILOG_SRCS = $(SRC_DIR)/SoC.v \
               $(CORE_DIR)/*.v \
               $(CORE_MODULES_DIR)/*.v \
               $(CORE_UTILS_DIR)/*.v \
               $(MEM_DIR)/*.v \
               $(PERIPH_DIR)/*.v

# EVERY header under sim/, at any depth. These are build prerequisites: without
# them, editing sim/common/*.h left every simulator binary untouched -- verified
# by changing the shm name constant and finding the new string absent from the rebuilt binary.
# That is the same stale-binary class the file targets below exist to close, and
# it sits directly under the VRAM gate's observation channel.
#
# `find` rather than a wildcard, deliberately. Every target below passes
# -I$(PWD)/$(SIM_DIR), so sim/ ITSELF is an include root: a header dropped at
# sim/foo.h is includable as #include "foo.h" and would sail past a
# common/*.h-only glob, reopening the hole behind a fix that looks complete.
# Enumerating directories by hand has the same problem one level down -- sim/
# already has common/ and display/, and nothing stops a third. One tree walk per
# make invocation is nothing against a silently stale binary.
#
# `:=` and not `=`, which is the opposite of the local style used by SDL_CFLAGS
# and PWD above. GNU make expands `=` on every reference, so with three targets
# a plain `=` would re-run this find three times per invocation -- including on
# `make clean` -- and the cost argument for choosing find over wildcard would
# stop being true. `:=` evaluates once at parse time.
SIM_HDRS := $(shell find $(SIM_DIR) -name '*.h')

# Source manifest: the sorted list of every input file, rewritten only when the
# LIST changes. Timestamps catch an added or edited file but never a deleted one
# (nothing ends up newer than the binary), so without this a removed .v or .h
# left make no-op'ing with exit 0 against a binary built from files that no
# longer exist. With the manifest as a prerequisite, a deletion changes the
# list, the manifest becomes newer than the binary, and the simulator rebuilds
# -- or fails loudly if a remaining source still includes the deleted header.
#
# It is written at parse time ($(shell ...)), compared with cmp, and replaced
# only on a difference, so an unchanged tree keeps the old mtime and stays a
# no-op. The temp file carries the shell's pid so two concurrent make runs
# cannot interleave writes. Skipped when `clean` is the only goal.
SRC_MANIFEST := $(BUILD_DIR)/.source_manifest
SRC_LIST := $(sort $(wildcard $(VERILOG_SRCS)) $(SIM_HDRS) $(wildcard $(SIM_DIR)/*.cpp))
ifneq ($(MAKECMDGOALS),clean)
$(shell mkdir -p $(BUILD_DIR) && t=$(SRC_MANIFEST).$$$$ && \
        printf '%s\n' $(SRC_LIST) > $$t && \
        if cmp -s $$t $(SRC_MANIFEST); then rm -f $$t; else mv -f $$t $(SRC_MANIFEST); fi)
endif
# Fallback rule for when the parse-time write above could not stick: in
# `make clean headless`, clean deletes build/ after this file was parsed, and
# without a rule the manifest could not be recreated.
$(SRC_MANIFEST): | directories
	@printf '%s\n' $(SRC_LIST) > $@

# Default App path updated to new location
APP ?= src/memory/instructions/instr.txt
ARGS ?=

# --- Flags ---
# Common Verilator Flags
V_FLAGS = -cc --exe -j 4 -Wall -Wno-fatal -Wno-CASEINCOMPLETE -Wno-WIDTHTRUNC \
          -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-EOFNEWLINE -Wno-DECLFILENAME -Wno-WIDTHEXPAND \
          -DSIMULATION \
          -I$(SRC_DIR) -I$(CORE_DIR) -I$(CORE_MODULES_DIR) -I$(CORE_UTILS_DIR) -I$(MEM_DIR) -I$(PERIPH_DIR) \
          --trace --trace-depth 99 --trace-structs --trace-max-array 32 \
          --top-module SoC
# -Mdir is per-target (see OBJ_DIR_* above), so it is NOT part of V_FLAGS.

# Optimization Flags (O3 for speed in both modes)
OPT_FLAGS = -O3

# --- Targets ---
#
# Build freshness contract
# ------------------------
# Every simulator below is a REAL FILE target whose prerequisites are the RTL
# and the C++ wrapper it is built from. Two things follow, and both matter:
#
#   1. `make headless` on an unchanged tree is a no-op (no Verilator run).
#   2. Touching any .v triggers exactly one rebuild.
#
# The previous `*_verilate` targets had no file behind them, so make could never
# distinguish "already current" from "never built" and re-ran Verilator on every
# invocation. That cost was why runner.py skipped the build whenever the binary
# merely existed -- which in turn meant `runner.py test` could silently run a
# simulator compiled from older Verilog than the working tree. With the targets
# below the runner can afford to build every time, so that hole is closed.
#
# `directories` is an ORDER-ONLY prerequisite (`| directories`). It is phony, so
# as a normal prerequisite it would make every target permanently out of date.
#
# What counts as a prerequisite, and why each target lists all of it:
#   VERILOG_SRCS  every .v under src/
#   SIM_HDRS      every .h anywhere under sim/, at any depth -- not just
#                 sim/common/, because -I$(PWD)/$(SIM_DIR) makes sim/ an include
#                 root in its own right
#   the copied wrapper .cpp files, and this Makefile itself
#
# All THREE simulator targets need SIM_HDRS, including gui. Do not reason from
# sim_soc.cpp's own includes -- it pulls in no project header directly, but the
# gui target links sim_vram_dpi.cpp, which pulls in all of them.
#
# If you add a source category, add it to all three targets. sim/*.h was missed
# once already, and the symptom is silent: the build reports success and leaves
# the old binary in place, so tests keep passing against code that is not there.
#
#   SRC_MANIFEST  the list of all of the above, so DELETING a source or header
#                 is detected too (see the comment where it is defined)
#
# Each recipe ends with `touch $@`. Verilator does not rewrite generated files
# whose content is unchanged, so a rebuild triggered by, say, a comment-only
# edit can leave the sub-make with nothing to relink; without the touch the
# binary would stay older than its prerequisites and rebuild on every run.
#
# -MP in -CFLAGS: Verilator's generated makefile compiles with -MMD, so each
# object has a .d file listing the headers it included. Without -MP, deleting
# one of those headers left a .d rule naming a file that no longer exists, and
# every later build failed with "No rule to make target" -- even after the
# #include was removed -- until `make clean`. -MP adds an empty rule per header,
# so the build fails only while some source still includes it, and recovers on
# its own once the source is fixed.
.PHONY: all headless headless_trace gui coverage clean directories

all: headless gui

directories:
	@mkdir -p $(BUILD_DIR)
	@mkdir -p $(OBJ_DIR_HEADLESS) $(OBJ_DIR_GUI) $(OBJ_DIR_COV)

# --- Simulator wrapper sources are copied into build/ to keep src clean ---
$(BUILD_DIR)/sim_headless.cpp: $(SIM_DIR)/sim_headless.cpp | directories
	@cp $< $@

$(BUILD_DIR)/sim_soc.cpp: $(SIM_DIR)/sim_soc.cpp | directories
	@cp $< $@

$(BUILD_DIR)/sim_vram_dpi.cpp: $(SIM_DIR)/sim_vram_dpi.cpp | directories
	@cp $< $@

# --- 1. Headless Target (Performance / Verification) ---
# Output: build/sim_headless
HEADLESS_EXE = $(BUILD_DIR)/sim_headless

$(HEADLESS_EXE): $(VERILOG_SRCS) $(SIM_HDRS) $(SRC_MANIFEST) $(BUILD_DIR)/sim_headless.cpp $(BUILD_DIR)/sim_vram_dpi.cpp Makefile
	@echo "[Makefile] Building Headless Simulation..."
	@$(VERILATOR) $(V_FLAGS) $(OPT_FLAGS) -Mdir $(OBJ_DIR_HEADLESS) \
		$(VERILOG_SRCS) $(PWD)/$(BUILD_DIR)/sim_headless.cpp \
		$(PWD)/$(BUILD_DIR)/sim_vram_dpi.cpp \
		-LDFLAGS "-pthread -lrt" \
		-CFLAGS "-MP -I$(PWD)/$(SIM_DIR) $(OPT_FLAGS)" \
		-o ../sim_headless
	@$(MAKE) -s -C $(OBJ_DIR_HEADLESS) -f VSoC.mk
	@touch $@

headless: $(HEADLESS_EXE)

# --- 1b. Headless Trace ---
# There is no separate trace binary. V_FLAGS already carries --trace, so the
# ordinary headless simulator writes a waveform whenever it is given +VCD=<path>
# (that is what `runner.py run --trace` does).
#
# A `headless_trace` target used to live here. It was unreachable from the
# runner, and its Verilator invocation contained literal "\t" escape text in
# place of a line continuation, so it could never have run. Removed rather than
# carried forward as a trap.

# --- 2. GUI Target (SDL2 Visualization) ---
# Output: build/sim_gui
GUI_EXE = $(BUILD_DIR)/sim_gui

$(GUI_EXE): $(VERILOG_SRCS) $(SIM_HDRS) $(SRC_MANIFEST) $(BUILD_DIR)/sim_soc.cpp $(BUILD_DIR)/sim_vram_dpi.cpp Makefile
	@echo "[Makefile] Building GUI Simulation..."
	@$(VERILATOR) $(V_FLAGS) -Mdir $(OBJ_DIR_GUI) \
		$(VERILOG_SRCS) $(PWD)/$(BUILD_DIR)/sim_soc.cpp $(PWD)/$(BUILD_DIR)/sim_vram_dpi.cpp \
		-LDFLAGS "$(SDL_LDFLAGS)" \
		-CFLAGS "-MP $(SDL_CFLAGS) -I$(PWD)/$(SIM_DIR)" \
		-o ../sim_gui
	@$(MAKE) -s -C $(OBJ_DIR_GUI) -f VSoC.mk
	@touch $@

gui: $(GUI_EXE)

# --- 3. Coverage Target ---
# Output: build/sim_cov
COV_EXE = $(BUILD_DIR)/sim_cov

$(COV_EXE): $(VERILOG_SRCS) $(SIM_HDRS) $(SRC_MANIFEST) $(BUILD_DIR)/sim_headless.cpp $(BUILD_DIR)/sim_vram_dpi.cpp Makefile
	@echo "[Makefile] Building Coverage Simulation..."
	@$(VERILATOR) $(V_FLAGS) --coverage $(OPT_FLAGS) -Mdir $(OBJ_DIR_COV) \
		$(VERILOG_SRCS) $(PWD)/$(BUILD_DIR)/sim_headless.cpp $(PWD)/$(BUILD_DIR)/sim_vram_dpi.cpp \
		-LDFLAGS "-pthread -lrt" \
		-CFLAGS "-MP -I$(PWD)/$(SIM_DIR) $(OPT_FLAGS)" \
		-o ../sim_cov
	@$(MAKE) -s -C $(OBJ_DIR_COV) -f VSoC.mk
	@touch $@

coverage: $(COV_EXE)

# --- Cleanup ---
clean:
	rm -rf $(BUILD_DIR)
