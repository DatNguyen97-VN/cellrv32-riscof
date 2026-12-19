# main.elf -> main.bin / main.hex / main.asm, then simulate and make DUT-cellrv32.signature

RISCV_PREFIX  ?= riscv32-unknown-elf-
# add source lines with: make OBJDUMP_FLAGS="-d -S -z"
OBJDUMP_FLAGS ?= -d
IMAGE_GEN     := ../cellrv32/sw/image_gen/image_gen

SETUP_SCRIPT  ?= ./questa_setup.sh
SIM_SCRIPT    ?= ./questa_sim.sh
# e.g. SIM_ARGS="-gRISCV_C=true -gRISCV_F=true"
SIM_ARGS      ?= -gRISCV_F=true
# -all = run until the testbench finishes
export QUESTA_TIMEOUT ?= -all

UART_OUT  := cellrv32.uart0.sim_mode.data.out
SIGNATURE := DUT-cellrv32.signature

.DEFAULT_GOAL := main.hex
.PHONY: sim clean

$(IMAGE_GEN): $(IMAGE_GEN).c
	gcc -Wall -O -g $< -o $@

main.bin: main.elf
	@$(RISCV_PREFIX)objcopy -I elf32-little $< -j .text -O binary $@

main.asm: main.elf                       # relative name keeps the "main.elf: file format" header
	@$(RISCV_PREFIX)objdump $(OBJDUMP_FLAGS) $< > $@

main.hex: main.bin main.asm $(IMAGE_GEN) # main.bin must stay first ($<)
	@$(IMAGE_GEN) -raw_hex $< $@ $(notdir $(CURDIR))

# setup -> simulate -> copy the UART sim-mode dump to the signature file
sim: clean main.hex
	@rm -f $(UART_OUT) $(SIGNATURE)
	@$(SETUP_SCRIPT)
	@$(SIM_SCRIPT) $(SIM_ARGS)
	@test -s $(UART_OUT) || { echo "error: $(UART_OUT) missing or empty (timeout/hang?)"; exit 1; }
	@cp $(UART_OUT) $(SIGNATURE) && echo "signature: $(SIGNATURE) ($$(wc -l < $(SIGNATURE)) lines)"

clean:
	@rm -f *.bin *.hex *.asm *.out *.signature