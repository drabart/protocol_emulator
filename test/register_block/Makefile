# Unit test for src/cpu/decode/register_block.sv (cocotb + Icarus).
#
#   source ../../tools/env-sim.sh
#   make -B
#
SIM ?= icarus
FST ?= -fst
TOPLEVEL_LANG ?= verilog

SRC_DIR := $(abspath $(CURDIR)/../../src)

COMPILE_ARGS += -g2012

VERILOG_SOURCES += $(SRC_DIR)/cpu/decode/register_block.sv
VERILOG_SOURCES += $(CURDIR)/tb.v

TOPLEVEL = tb
COCOTB_TEST_MODULES = test_register_block

include $(shell cocotb-config --makefiles)/Makefile.sim
