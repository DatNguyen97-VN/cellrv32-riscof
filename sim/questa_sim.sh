#!/usr/bin/env bash

set -e

cd $(dirname "$0")

VSIM="${VSIM:-vsim.exe}"

# Start simulation
QUESTA_TIMEOUT="100ms" # prevent simulation from running forever in case of a deadlock

# custom arguments
QUESTA_RUN_ARGS="${@}"

echo "Using simulation runtime args: $QUESTA_TIMEOUT";

#run simulation
# -voptargs="+acc" option for debug mode to add wave internal signal
$VSIM -do "source add_wave_debug.tcl; run $QUESTA_TIMEOUT; exit" $QUESTA_RUN_ARGS -l sim_log.log -debugDB -voptargs=+acc cellrv32.cellrv32_riscof_tb -c

# Rename final signature file
cp -f cellrv32.uart0.sim_mode.data.out DUT-cellrv32.signature

# Copy simulation log to output directory
cp -f sim_log.log DUT-cellrv32-sim_log.log