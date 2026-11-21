// SPDX-License-Identifier: CERN-OHL-P-2.0
// Control and Status Register module of Overisc core.

module overisc_csr
  import overisc_cfg_pkg::*, overisc_csr_priv_pkg::*;
#(
    parameter logic [XLEN-1:0] MHARTID = '0
) (
    input clk,
    input rst,

    input csr_addr_e raddr,
    output logic [XLEN-1:0] rdata,

    input csr_addr_e waddr,
    input wvalid,
    input [XLEN-1:0] wdata,

    input tvalid,  // trap valid
    input [XLEN-1:0] pc,
    input trap_cause_u cause,

    output csr_arr_t csrs
);

  csr_arr_t csr_arr, csr_arr_w;

  always_comb begin
    // setup
    csr_arr_w = csr_arr;

    // logic
    if (tvalid) begin
      csr_arr_w.mepc = pc;
      csr_arr_w.mcause.intrpt = '0;  // TODO
      csr_arr_w.mcause.ecode = cause;
    end else if (wvalid) begin
      unique case (waddr) inside
        CSR_MTVEC: csr_arr_w.mtvec[XLEN-1:2] = wdata[XLEN-1:2];
        CSR_MEPC: csr_arr_w.mepc = wdata;
        CSR_MCAUSE: csr_arr_w.mcause = wdata;
        default: ;
      endcase
    end

    // output
    unique case (raddr) inside
      CSR_MTVEC: rdata = csr_arr.mtvec;
      CSR_MEPC: rdata = csr_arr.mepc;
      CSR_MCAUSE: rdata = csr_arr.mcause;
      CSR_MHARTID: rdata = csr_arr.mhartid;
      default: rdata = '0;
    endcase
    csrs = csr_arr;

  end

  always_ff @(posedge clk) begin
    csr_arr <= csr_arr_w;

    // TODO: Reset CSR values with `rst`. Only programs that explicitly initialize CSRs are supported for now.
    if (rst) begin
      csr_arr.mtvec[1:0] <= '0;  // Only direct mode is implemented for now.
      csr_arr.mcause.rsvd <= '0;
      csr_arr.mhartid <= MHARTID;
    end
  end

endmodule
