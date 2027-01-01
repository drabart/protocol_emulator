# cocotb testbench for the PE16 ALU.

SIM ?= icarus
FST ?= -fst
TOPLEVEL_LANG ?= verilog

SRC_DIR = $(CURDIR)/../../src

SIM_BUILD = sim_build
COMPILE_ARGS += -DFUNCTIONAL
ifeq ($(SIM),icarus)
COMPILE_ARGS += -g2012
endif

VERILOG_SOURCES += $(SRC_DIR)/cpu/pe16_pkg.sv
VERILOG_SOURCES += $(SRC_DIR)/cpu/execute/alu.sv
VERILOG_SOURCES += $(PWD)/tb_alu.sv

TOPLEVEL = tb_alu
COCOTB_TEST_MODULES = test_alu

include $(shell cocotb-config --makefiles)/Makefile.sim
