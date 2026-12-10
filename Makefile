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
# Known gap: make expands VERILOG_SRCS' wildcards and runs SIM_HDRS' find when it
# parses this file, so ADDING or EDITING a source is detected, but DELETING one
# is not (nothing ends up newer than the binary). Run `make clean` after removing
# a source file.
#
# Deleting a HEADER that some source still included behaves the same way, and is
# just as silent: `find` runs at parse time, so the header simply drops out of
# SIM_HDRS, nothing is newer than the binary, and make no-ops with exit 0. The
# suite then passes green against a binary built from a file that no longer
# exists -- while the source still #includes it and could not compile.
# The loud symptom arrives only later, when something else forces the recipe to
# run and Verilator's per-object .d files still name the header:
#     No rule to make target '.../sim/probe.h', needed by 'sim_vram_dpi.o'
# `make clean` after removing EITHER a source or a header.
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

$(HEADLESS_EXE): $(VERILOG_SRCS) $(SIM_HDRS) $(BUILD_DIR)/sim_headless.cpp $(BUILD_DIR)/sim_vram_dpi.cpp Makefile
	@echo "[Makefile] Building Headless Simulation..."
	@$(VERILATOR) $(V_FLAGS) $(OPT_FLAGS) -Mdir $(OBJ_DIR_HEADLESS) \
		$(VERILOG_SRCS) $(PWD)/$(BUILD_DIR)/sim_headless.cpp \
		$(PWD)/$(BUILD_DIR)/sim_vram_dpi.cpp \
		-LDFLAGS "-pthread -lrt" \
		-CFLAGS "-I$(PWD)/$(SIM_DIR) $(OPT_FLAGS)" \
		-o ../sim_headless
	@$(MAKE) -s -C $(OBJ_DIR_HEADLESS) -f VSoC.mk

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

$(GUI_EXE): $(VERILOG_SRCS) $(SIM_HDRS) $(BUILD_DIR)/sim_soc.cpp $(BUILD_DIR)/sim_vram_dpi.cpp Makefile
	@echo "[Makefile] Building GUI Simulation..."
	@$(VERILATOR) $(V_FLAGS) -Mdir $(OBJ_DIR_GUI) \
		$(VERILOG_SRCS) $(PWD)/$(BUILD_DIR)/sim_soc.cpp $(PWD)/$(BUILD_DIR)/sim_vram_dpi.cpp \
		-LDFLAGS "$(SDL_LDFLAGS)" \
		-CFLAGS "$(SDL_CFLAGS) -I$(PWD)/$(SIM_DIR)" \
		-o ../sim_gui
	@$(MAKE) -s -C $(OBJ_DIR_GUI) -f VSoC.mk

gui: $(GUI_EXE)

# --- 3. Coverage Target ---
# Output: build/sim_cov
COV_EXE = $(BUILD_DIR)/sim_cov

$(COV_EXE): $(VERILOG_SRCS) $(SIM_HDRS) $(BUILD_DIR)/sim_headless.cpp $(BUILD_DIR)/sim_vram_dpi.cpp Makefile
	@echo "[Makefile] Building Coverage Simulation..."
	@$(VERILATOR) $(V_FLAGS) --coverage $(OPT_FLAGS) -Mdir $(OBJ_DIR_COV) \
		$(VERILOG_SRCS) $(PWD)/$(BUILD_DIR)/sim_headless.cpp $(PWD)/$(BUILD_DIR)/sim_vram_dpi.cpp \
		-LDFLAGS "-pthread -lrt" \
		-CFLAGS "-I$(PWD)/$(SIM_DIR) $(OPT_FLAGS)" \
		-o ../sim_cov
	@$(MAKE) -s -C $(OBJ_DIR_COV) -f VSoC.mk

coverage: $(COV_EXE)

# --- Cleanup ---
clean:
	rm -rf $(BUILD_DIR)
