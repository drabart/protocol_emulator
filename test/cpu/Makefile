# cocotb testbench for the PE16 CPU.
#
# Run from this directory:
#   make
# or:
#   make SIM=verilator
#
# The IHP SRAM behavioural models come from the PDK submodule.

SIM ?= icarus
FST ?= -fst
TOPLEVEL_LANG ?= verilog

SRC_DIR = $(CURDIR)/../../src

PROJECT_SOURCES = \
  cpu/pe16_pkg.sv \
  cpu/fetch/fetch.sv \
  cpu/fetch/instruction_memory.sv \
  cpu/decode/decode.sv \
  cpu/decode/register_block.sv \
  cpu/execute/alu.sv \
  cpu/execute/execute.sv \
  cpu/memory_access/memory_access.sv \
  cpu/memory_access/data_memory.sv \
  cpu/cpu_control.sv \
  cpu/pe16_cpu.sv

MACRO_VERILOG = $(CURDIR)/../../IHP-Open-PDK/ihp-sg13cmos5l/libs.ref/sg13cmos5l_sram/verilog
SRAM_MODELS = $(MACRO_VERILOG)/RM_IHPSG13_1P_core_behavioral_bm_bist.v \
              $(MACRO_VERILOG)/RM_IHPSG13_1P_1024x16_c2_bm_bist.v \
              $(MACRO_VERILOG)/RM_IHPSG13_1P_512x16_c2_bm_bist.v

SIM_BUILD = sim_build
COMPILE_ARGS += -DFUNCTIONAL
ifeq ($(SIM),icarus)
COMPILE_ARGS += -g2012
endif

VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
VERILOG_SOURCES += $(SRAM_MODELS)
VERILOG_SOURCES += $(PWD)/tb_cpu.sv

TOPLEVEL = tb_cpu
COCOTB_TEST_MODULES = test_cpu

include $(shell cocotb-config --makefiles)/Makefile.sim
