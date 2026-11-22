// SPDX-License-Identifier: Apache-2.0
// Co-simulation hook (B7): with +cosim, every commit record of the core is compared against
// Spike (sim/cosim/cosim.h). On a mismatch the report goes to stderr, the run is reported as
// an ERROR and stops. Needs the same +elf as the host.
module overisc_sim_cosim
  import overisc_commit_pkg::*;
#(
    parameter longint RESET_VECTOR = 64'h8000_0000,
    parameter longint DRAM_BASE = 64'h8000_0000,
    parameter longint DRAM_SIZE = 64'h0800_0000,
    parameter longint MHARTID = 0
) (
    input logic clk,
    input logic rst,
    input commit_t [NRET-1:0] commit
);

  import "DPI-C" function int overisc_cosim_init(
    input string  elf,
    input longint reset_pc,
    input longint dram_base,
    input longint dram_size,
    input longint mhartid
  );
  import "DPI-C" function int overisc_cosim_step(
    input longint order,
    input longint pc,
    input int     insn,
    input int     is_rvc,
    input int     priv,
    input int     trap_valid,
    input longint trap_cause,
    input longint trap_tval,
    input int     rd_valid,
    input int     rd_addr,
    input longint rd_data,
    input int     mem_valid,
    input longint mem_vaddr,
    input longint mem_paddr,
    input int     mem_rmask,
    input int     mem_wmask,
    input longint mem_rdata,
    input longint mem_wdata,
    input int     csr_valid,
    input int     csr_addr,
    input longint csr_wdata,
    input int     inject
  );
  import "DPI-C" function void overisc_sim_report(
    input int     kind,
    input longint value,
    input longint cycles
  );

  localparam int ResultError = 4;  // SimResultKind in sim_state.h

  bit enabled;
  bit failed;

  initial begin
    string elf;
    enabled = 1'b0;
    failed  = 1'b0;
    if ($test$plusargs("cosim")) begin
      if (!$value$plusargs(
              "elf=%s", elf
          ) || overisc_cosim_init(
              elf, RESET_VECTOR, DRAM_BASE, DRAM_SIZE, MHARTID
          ) != 0) begin
        $display("ERROR: cannot set up the co-simulation");
        overisc_sim_report(ResultError, 0, 0);
        $finish;
      end else begin
        enabled = 1'b1;
        $display("[cosim] comparing every commit against Spike");
      end
    end
  end

  always @(posedge clk) begin
    if (!rst && enabled && !failed) begin
      automatic bit stop = 1'b0;
      for (int i = 0; i < NRET; i++) begin
        if (!stop && commit[i].valid) begin
          if (overisc_cosim_step(
                  commit[i].order,
                  commit[i].pc,
                  int'(commit[i].insn),
                  int'(commit[i].is_rvc),
                  int'(commit[i].priv),
                  int'(commit[i].trap.valid),
                  commit[i].trap.cause,
                  commit[i].trap.tval,
                  int'(commit[i].rd.valid),
                  int'(commit[i].rd.addr),
                  commit[i].rd.data,
                  int'(commit[i].mem.valid),
                  commit[i].mem.vaddr,
                  longint'(commit[i].mem.paddr),
                  int'(commit[i].mem.rmask),
                  int'(commit[i].mem.wmask),
                  commit[i].mem.rdata,
                  commit[i].mem.wdata,
                  int'(commit[i].csr.valid),
                  int'(commit[i].csr.addr),
                  commit[i].csr.wdata,
                  int'(commit[i].inject)
              ) != 0) begin
            stop = 1'b1;
            failed <= 1'b1;
            $display("ERROR: co-simulation mismatch (report above)");
            overisc_sim_report(ResultError, 0, 0);
            $finish;
          end
        end
      end
    end
  end

endmodule
