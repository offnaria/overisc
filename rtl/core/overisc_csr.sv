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
    input [XLEN-1:0] wdata
);

  logic [XLEN-1:0] mtvec, mtvec_w;
  logic [XLEN-1:0] mepc, mepc_w;
  logic [XLEN-1:0] mcause, mcause_w;
  logic [XLEN-1:0] mhartid, mhartid_w;

  always_comb begin
    // setup
    mtvec_w = mtvec;
    mepc_w = mepc;
    mcause_w = mcause;
    mhartid_w = mhartid;

    // logic
    if (wvalid) begin
      unique case (waddr) inside
        CSR_MTVEC: mtvec_w[XLEN-1:2] = wdata[XLEN-1:2];
        CSR_MEPC: mepc_w = wdata;
        CSR_MCAUSE: mcause_w = wdata;
        default: ;
      endcase
    end

    // output
    unique case (raddr) inside
      CSR_MTVEC: rdata = mtvec;
      CSR_MEPC: rdata = mepc;
      CSR_MCAUSE: rdata = mcause;
      CSR_MHARTID: rdata = mhartid;
      default: rdata = '0;
    endcase

  end

  always_ff @(posedge clk) begin
    mtvec <= mtvec_w;
    mepc <= mepc_w;
    mcause <= mcause_w;
    mhartid <= mhartid_w;

    // TODO: Reset CSR values with `rst`. Only programs that explicitly initialize CSRs are supported for now.
    if (rst) begin
      mtvec[1:0] <= '0;  // Only direct mode is implemented for now.
      mhartid <= MHARTID;
    end
  end

endmodule
