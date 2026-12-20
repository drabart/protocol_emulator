# Unit test for src/register_block.v (cocotb + Icarus).
#
#   source ../../tools/env-sim.sh
#   make -B
#
SIM ?= icarus
FST ?= -fst
TOPLEVEL_LANG ?= verilog

SRC_DIR := $(abspath $(CURDIR)/../../src)

VERILOG_SOURCES += $(SRC_DIR)/register_block.v
VERILOG_SOURCES += $(CURDIR)/tb.v

TOPLEVEL = tb
COCOTB_TEST_MODULES = test_register_block

include $(shell cocotb-config --makefiles)/Makefile.sim
