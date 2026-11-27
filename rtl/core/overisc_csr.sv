// SPDX-License-Identifier: CERN-OHL-P-2.0
// Control and Status Register module of Overisc core.

module overisc_csr
  import overisc_cfg_pkg::*, overisc_csr_priv_pkg::*;
  import overisc_commit_pkg::commit_csr_t;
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
    input [XLEN-1:0] trap_value,

    output commit_csr_t commit_csr,

    output csr_arr_t csrs
);

  task automatic write_csr_we(output logic [XLEN-1:0] csr_w, input logic [XLEN-1:0] csr_wmask,
                              logic [XLEN-1:0] csr_wdata);
    for (int i = 0; i < XLEN; ++i) begin
      if (csr_wmask[i]) begin
        csr_w[i] = csr_wdata[i];
      end
    end
  endtask

  // TODO: Add mask-based writer to compare timing closure.

  task automatic write_csr(output logic [XLEN-1:0] csr_w, input logic [XLEN-1:0] csr_wmask,
                           logic [XLEN-1:0] csr_wdata);
    write_csr_we(csr_w, csr_wmask, csr_wdata);
  endtask

  csr_arr_t csr_arr, csr_arr_w;

  logic [XLEN-1:0] wmask;

  always_comb begin
    // setup
    csr_arr_w = csr_arr;

    // logic
    wmask = get_csr_wmask(waddr);
    if (tvalid) begin
      csr_arr_w.mepc = pc;
      csr_arr_w.mcause.intrpt = '0;  // TODO
      csr_arr_w.mcause.ecode = cause;
      csr_arr_w.mtval = trap_value;
    end else if (wvalid) begin
      unique case (waddr) inside
        CSR_MSTATUS: write_csr(csr_arr_w.mstatus, wmask, wdata);
        CSR_MIE: write_csr(csr_arr_w.mie, wmask, wdata);
        CSR_MTVEC: write_csr(csr_arr_w.mtvec, wmask, wdata);
        CSR_MSCRATCH: write_csr(csr_arr_w.mscratch, wmask, wdata);
        CSR_MEPC: write_csr(csr_arr_w.mepc, wmask, wdata);
        CSR_MCAUSE: write_csr(csr_arr_w.mcause, wmask, wdata);
        CSR_MTVAL: write_csr(csr_arr_w.mtval, wmask, wdata);
        default: ;
      endcase
    end

    // output
    unique case (raddr) inside
      CSR_MSTATUS: rdata = csr_arr.mstatus;
      CSR_MISA: rdata = csr_arr.misa;
      CSR_MIE: rdata = csr_arr.mie;
      CSR_MTVEC: rdata = csr_arr.mtvec;
      CSR_MSCRATCH: rdata = csr_arr.mscratch;
      CSR_MEPC: rdata = csr_arr.mepc;
      CSR_MCAUSE: rdata = csr_arr.mcause;
      CSR_MTVAL: rdata = csr_arr.mtval;
      CSR_MIP: rdata = csr_arr.mip;
      CSR_MVENDORID: rdata = csr_arr.mvendorid;
      CSR_MARCHID: rdata = csr_arr.marchid;
      CSR_MIMPID: rdata = csr_arr.mimpid;
      CSR_MHARTID: rdata = csr_arr.mhartid;
      CSR_MCONFIGPTR: rdata = csr_arr.mconfigptr;
      default: rdata = '0;
    endcase

    commit_csr.valid = wvalid;
    commit_csr.addr  = waddr;
    unique case (waddr) inside
      CSR_MSTATUS: commit_csr.wdata = csr_arr_w.mstatus;
      CSR_MISA: commit_csr.wdata = csr_arr_w.misa;
      CSR_MIE: commit_csr.wdata = csr_arr_w.mie;
      CSR_MTVEC: commit_csr.wdata = csr_arr_w.mtvec;
      CSR_MSCRATCH: commit_csr.wdata = csr_arr_w.mscratch;
      CSR_MEPC: commit_csr.wdata = csr_arr_w.mepc;
      CSR_MCAUSE: commit_csr.wdata = csr_arr_w.mcause;
      CSR_MTVAL: commit_csr.wdata = csr_arr_w.mtval;
      CSR_MIP: commit_csr.wdata = csr_arr_w.mip;
      CSR_MVENDORID: commit_csr.wdata = csr_arr_w.mvendorid;
      CSR_MARCHID: commit_csr.wdata = csr_arr_w.marchid;
      CSR_MIMPID: commit_csr.wdata = csr_arr_w.mimpid;
      CSR_MHARTID: commit_csr.wdata = csr_arr_w.mhartid;
      CSR_MCONFIGPTR: commit_csr.wdata = csr_arr_w.mconfigptr;
      default: commit_csr.wdata = '0;
    endcase

    csrs = csr_arr;

  end

  always_ff @(posedge clk) begin
    csr_arr <= csr_arr_w;

    if (rst) begin
      csr_arr <= '0; // TODO: Exclude some CSRs that don't require explicit reset, so that timing closure can become easier.
      csr_arr.mstatus[12:11] <= PRIV_M;
      csr_arr.misa <= 'h8000_0000_0000_1101;  // TODO
      csr_arr.mvendorid <= '0;  // TODO
      csr_arr.marchid <= '0;  // TODO
      csr_arr.mimpid <= '0;  // TODO
      csr_arr.mhartid <= MHARTID;
      csr_arr.mconfigptr <= '0;  // TODO
    end
  end

endmodule
