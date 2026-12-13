# Makefile for the cellrv32-riscof compliance flow
# Place it in the repo root (next to run.sh and config.ini).
#
#   make help                       show usage
#   make                            generate the FULL ISA yaml, then run run.sh
#   make ISA=RV32I_Zfinx_Zicond     generate yaml for this ISA, then run run.sh
#   make EXTS="M C Zicsr Zba"       same, ISA composed from a list of extensions

SHELL := /usr/bin/env bash

# ---- paths (override on the command line if your layout differs) -------------
GEN      ?= plugin-cellrv32/cellrv32_gen_isa.py
ISA_YAML ?= plugin-cellrv32/cellrv32_isa.yaml
RUN      ?= ./run.sh
PYTHON   ?= python3

# ---- ISA selection ------------------------------------------------------------
ISA_FULL ?= RV32IMACUZicsr_Zifencei_Zba_Zbb_Zbc_Zbs_Zfinx_Zhinx_Zicond
BASE     ?= I
EXTS     ?=

# priority: ISA=... on the command line  >  EXTS="..."  >  ISA_FULL
ifeq ($(origin ISA),undefined)
  ifneq ($(strip $(EXTS)),)
    # single-letter tokens are glued to the base, longer ones joined with '_'
    ISA := RV32$(BASE)$(shell for e in $(EXTS); do [ $$(printf %s $$e | wc -c) -eq 1 ] && printf '%s' $$e; done)$(shell for e in $(EXTS); do [ $$(printf %s $$e | wc -c) -gt 1 ] && printf '_%s' $$e; done)
  else
    ISA := $(ISA_FULL)
  endif
endif

.DEFAULT_GOAL := all
.PHONY: all gen run validate isa list-ext clean help

all: run

## gen: write $(ISA_YAML) for the selected ISA (old file kept as .bak when it changes)
gen:
	@test -f $(GEN) || { echo "error: $(GEN) not found (set GEN=path/to/gen_isa_yaml.py)"; exit 1; }
	@$(PYTHON) -I $(GEN) "$(ISA)" -o $(ISA_YAML).new
	@if [ -f $(ISA_YAML) ] && ! cmp -s $(ISA_YAML) $(ISA_YAML).new; then \
	    cp -f $(ISA_YAML) $(ISA_YAML).bak; echo "backup: $(ISA_YAML).bak"; fi
	@mv -f $(ISA_YAML).new $(ISA_YAML)

## run: gen + run.sh (RISCOF run, then pass/fail check of the report)
run: gen
	@echo ">>> running tests for ISA: $(ISA)"
	@$(RUN)

## validate: gen + check the yaml with riscv-config via riscof
validate: gen
	riscof validateyaml --config=config.ini

## isa: print the ISA string that would be used (no files written)
isa:
	@echo "$(ISA)"
	@$(PYTHON) -I $(GEN) "$(ISA)" -o -  >/dev/null

## list-ext: show the extensions the generator accepts
list-ext:
	@$(PYTHON) -I $(GEN) --list

## clean: remove the RISCOF work directory
clean:
	rm -rf riscof_work

help:
	@printf '%s\n' \
	'cellrv32-riscof Makefile' \
	'' \
	'Targets' \
	'  make [all|run]   generate cellrv32_isa.yaml, then run run.sh   (default)' \
	'  make gen         only (re)generate the ISA yaml' \
	'  make validate    generate + riscof validateyaml' \
	'  make isa         print the ISA string / check it is accepted' \
	'  make list-ext    list supported extensions' \
	'  make clean       remove riscof_work' \
	'' \
	'Choosing the ISA (highest priority first)' \
	'  1) make ISA=RV32I_Zfinx_Zicond          exact ISA string' \
	'  2) make EXTS="M C Zicsr Zba"            composed list (BASE=I by default,' \
	'                                          use BASE=E for RV32E)' \
	'  3) make                                 full ISA (ISA_FULL)' \
	'' \
	'How gen_isa_yaml.py builds the yaml' \
	'  - single letters A C E I M U set bits in misa (A=0 C=2 E=4 I=8 M=12 U=20)' \
	'  - Z* extensions (Zicsr Zifencei Zicond Zba Zbb Zbc Zbs Zfinx Zhinx) only go' \
	'    into the ISA string, misa is unchanged' \
	'  - implied extensions are added: Zfinx -> Zicsr, Zhinx -> Zfinx' \
	'  - unsupported input (F, D, RV64, I+E, unknown Z...) is rejected' \
	'  Direct use:  python3 gen_isa_yaml.py RV32I_Zfinx_Zicond -o cellrv32_isa.yaml' \
	'  New extension in the core: add its name to SUPPORTED_Z in gen_isa_yaml.py,' \
	'  or try it once with  python3 gen_isa_yaml.py <ISA> --allow Zxyz' \
	'' \
	'Variables' \
	'  GEN=$(GEN)  ISA_YAML=$(ISA_YAML)  RUN=$(RUN)' \
	'  ISA_FULL=$(ISA_FULL)' \
	'' \
	'Reminder: the plugin (riscof_cellrv32.py) must map every extension to the' \
	'testbench generics, otherwise the DUT runs without that feature.'
