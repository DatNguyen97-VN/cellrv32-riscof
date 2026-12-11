// #################################################################################################
// # << cellrv32-riscof - Testbench for running RISCOF >>                                          #
// # ********************************************************************************************* #
// # Minimal CELLRV32 CPU testbench for running the RISCOF-based architecture test framework.      #
// # The simulation mode of UART0 is used to dump processing data (test signatures) to a file.     #
// #                                                                                               #
// # An external IMEM (2MB, RAM) is initialized by a plain ASCII HEX file (one 32-bit word, 8 hex  #
// # chars, per line) that contains the executable and all relevant data. A 2-state array is used  #
// # to minimize simulation memory footprint.                                                      #
// #                                                                                               #
// # Furthermore, the testbench features simulation triggers via memory-mapped registers:          #
// # - trigger end of simulation using $finish                                                     #
// # - trigger machine software interrupt (MSI)                                                    #
// # - trigger machine external interrupt (MEI)                                                    #
// #################################################################################################

`timescale 1ns/1ps

module cellrv32_riscof_tb #(
  parameter string IMEM_FILE    = "main.hex", // memory initialization file
  parameter bit    RISCV_B      = 1'b0, // bit-manipulation ISA extension
  parameter bit    RISCV_C      = 1'b0, // compressed ISA extension
  parameter bit    RISCV_E      = 1'b0, // embedded ISA extension
  parameter bit    RISCV_M      = 1'b0, // hardware mul/div ISA extension
  parameter bit    RISCV_U      = 1'b0, // user-mode ISA extension
  parameter bit    RISCV_Zfinx  = 1'b0, // FP32 ISA extension
  parameter bit    RISCV_Zhinx  = 1'b0, // FP16 ISA extension
  parameter bit    RISCV_Zicond = 1'b0  // conditional operations ISA extension
);

  // external IMEM size in bytes 
  localparam int unsigned IMEM_SIZE_C  = 4*512*1024;
  localparam int unsigned IMEM_WORDS_C = IMEM_SIZE_C/4;
  localparam int unsigned IMEM_AW_C    = $clog2(IMEM_WORDS_C); // 19 -> addr[20:2]

  // generators/triggers 
  logic clk_gen = 1'b0;
  logic rst_gen = 1'b0;
  logic msi     = 1'b0;
  logic mei     = 1'b0;

  // Wishbone bus 
  typedef struct packed {
    logic [31:0] addr;
    logic [31:0] wdata;
    logic [31:0] rdata;
    logic        we;
    logic [03:0] sel;
    logic        stb;
    logic        cyc;
    logic        ack;
  } wishbone_t;

  wishbone_t wb_cpu;

  // Clock/Reset Generator ----------------------------------------------------------------
  always #5ns clk_gen = ~clk_gen;

  initial begin
    rst_gen = 1'b0;
    #100ns;
    rst_gen = 1'b1;
  end


  // The Core of the Problem --------------------------------------------------------------
  cellrv32_top #(
    // General --
    .CLOCK_FREQUENCY              (100000000),
    .INT_BOOTLOADER_EN            (1'b0),
    // RISC-V CPU Extensions --
    .CPU_EXTENSION_RISCV_B        (RISCV_B),
    .CPU_EXTENSION_RISCV_C        (RISCV_C),
    .CPU_EXTENSION_RISCV_E        (RISCV_E),
    .CPU_EXTENSION_RISCV_M        (RISCV_M),
    .CPU_EXTENSION_RISCV_U        (RISCV_U),
    .CPU_EXTENSION_RISCV_Zfinx    (RISCV_Zfinx),
    .CPU_EXTENSION_RISCV_Zhinx    (RISCV_Zhinx),
    .CPU_EXTENSION_RISCV_Zicond   (RISCV_Zicond),
    .CPU_EXTENSION_RISCV_Zicntr   (1'b1),
    .CPU_EXTENSION_RISCV_Zifencei (1'b1),
    // Extension Options --
    .FAST_MUL_EN                  (1'b0),
    .FAST_SHIFT_EN                (1'b1),
    // Internal Instruction memory --
    .MEM_INT_IMEM_EN              (1'b0),
    // Internal Data memory --
    .MEM_INT_DMEM_EN              (1'b0),
    // External memory interface --
    .MEM_EXT_EN                   (1'b1),
    .MEM_EXT_TIMEOUT              (8),
    .MEM_EXT_PIPE_MODE            (1'b1),
    .MEM_EXT_BIG_ENDIAN           (1'b0),
    .MEM_EXT_ASYNC_RX             (1'b0),
    .MEM_EXT_ASYNC_TX             (1'b0),
    // Processor peripherals --
    .IO_MTIME_EN                  (1'b1),
    .IO_UART0_EN                  (1'b1)
  ) cellrv32_top_inst (
    // Global control --
    .clk_i       (clk_gen),
    .rstn_i      (rst_gen),
    // Wishbone bus interface (available if MEM_EXT_EN = true) --
    .wb_tag_o    (),
    .wb_adr_o    (wb_cpu.addr),
    .wb_dat_i    (wb_cpu.rdata),
    .wb_dat_o    (wb_cpu.wdata),
    .wb_we_o     (wb_cpu.we),
    .wb_sel_o    (wb_cpu.sel),
    .wb_stb_o    (wb_cpu.stb),
    .wb_cyc_o    (wb_cpu.cyc),
    .wb_ack_i    (wb_cpu.ack),
    .wb_err_i    (1'b0),
    // CPU Interrupts --
    .mtime_irq_i (1'b0),
    .msw_irq_i   (msi),
    .mext_irq_i  (mei)
  );


  // External IMEM ------------------------------------------------------------------------
  bit [31:0] imem [0:IMEM_WORDS_C-1]; // 2-state memory, zero-initialized by default

  initial begin
    // one 32-bit word (8 hex chars) per line, starting at word index 0
    $readmemh(IMEM_FILE, imem);
  end

  wire [IMEM_AW_C-1:0] imem_idx = wb_cpu.addr[IMEM_AW_C+1:2];

  always_ff @(posedge clk_gen) begin : ext_imem_rw
    wb_cpu.ack <= wb_cpu.cyc & wb_cpu.stb;
    if (wb_cpu.cyc && wb_cpu.stb) begin
      if (wb_cpu.we) begin // write access
        for (int i = 0; i < 4; i++) begin
          if (wb_cpu.sel[i]) // byte-wide access
            imem[imem_idx][i*8 +: 8] <= wb_cpu.wdata[i*8 +: 8];
        end
      end else begin // read access (word aligned)
        wb_cpu.rdata <= imem[imem_idx];
      end
    end
  end : ext_imem_rw


  // Simulation Triggers ------------------------------------------------------------------
  always_ff @(posedge clk_gen) begin : sim_triggers
    if (wb_cpu.cyc && wb_cpu.stb && wb_cpu.we && (wb_cpu.addr == 32'hF0000000)) begin
      case (wb_cpu.wdata)
        32'hCAFECAFE: begin // end simulation
          $warning("Finishing simulation.");
          $finish;
        end
        32'h11111111: begin // set machine software interrupt (MSI)
          $warning("Set MSI.");
          msi <= 1'b1;
        end
        32'h22222222: begin // clear machine software interrupt (MSI)
          $warning("Clear MSI.");
          msi <= 1'b0;
        end
        32'h33333333: begin // set machine external interrupt (MEI)
          $warning("Set MEI.");
          mei <= 1'b1;
        end
        32'h44444444: begin // clear machine external interrupt (MEI)
          $warning("Clear MEI.");
          mei <= 1'b0;
        end
        default: ;
      endcase
    end
  end : sim_triggers

endmodule : cellrv32_riscof_tb
