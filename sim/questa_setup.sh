#!/usr/bin/env bash

set -e

cd $(dirname "$0")

VLIB=${VLIB:-vlib.exe}
VMAP=${VMAP:-vmap.exe}
VLOG=${VLOG:-vlog.exe}
VCOM=${VCOM:-vcom.exe}
VOPT=${VOPT:-vopt.exe}

CELLV32_LOCAL_RTL=${CELLV32_LOCAL_RTL:-../cellrv32/rtl}

# Create and map the library
rm -rf cellrv32
$VLIB cellrv32

# Compile the package and sv files
$VLOG -sv -mfcu -work cellrv32 \
      "$CELLV32_LOCAL_RTL"/core/packages/*.svh \
      "$CELLV32_LOCAL_RTL"/core/*.sv \
      "$CELLV32_LOCAL_RTL"/core/mem/*.sv \
	cellrv32_riscof_tb.sv

# Optimize design
$VOPT -work cellrv32 cellrv32.cellrv32_top -o optver