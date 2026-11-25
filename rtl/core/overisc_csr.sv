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

  csr_arr_t csr_arr, csr_arr_w;

  always_comb begin
    // setup
    csr_arr_w = csr_arr;

    // logic
    if (tvalid) begin
      csr_arr_w.mepc = pc;
      csr_arr_w.mcause.intrpt = '0;  // TODO
      csr_arr_w.mcause.ecode = cause;
      csr_arr_w.mtval = trap_value;
    end else if (wvalid) begin
      unique case (waddr) inside
        CSR_MIE: begin
          // csr_arr_w.mie[CSR_MIE_SSIE] = wdata[CSR_MIE_SSIE];
          csr_arr_w.mie[CSR_MIE_MSIE] = wdata[CSR_MIE_MSIE];
          // csr_arr_w.mie[CSR_MIE_STIE] = wdata[CSR_MIE_STIE];
          csr_arr_w.mie[CSR_MIE_MTIE] = wdata[CSR_MIE_MTIE];
          // csr_arr_w.mie[CSR_MIE_SEIE] = wdata[CSR_MIE_SEIE];
          csr_arr_w.mie[CSR_MIE_MEIE] = wdata[CSR_MIE_MEIE];
        end
        CSR_MTVEC: csr_arr_w.mtvec[XLEN-1:2] = wdata[XLEN-1:2];
        CSR_MEPC: csr_arr_w.mepc = wdata;
        CSR_MCAUSE: csr_arr_w.mcause = wdata;
        CSR_MTVAL: csr_arr_w.mtval = wdata;
        default: ;
      endcase
    end

    // Static CSR values.
    csr_arr_w.mstatus = '0;  // TODO
    csr_arr_w.mstatus[12:11] = PRIV_M;  // TODO
    csr_arr_w.mie[CSR_MIE_Z0] = '0;
    csr_arr_w.mie[CSR_MIE_SSIE] = '0;  // TODO: remove
    csr_arr_w.mie[CSR_MIE_Z1] = '0;
    csr_arr_w.mie[CSR_MIE_Z2] = '0;
    csr_arr_w.mie[CSR_MIE_STIE] = '0;  // TODO: remove
    csr_arr_w.mie[CSR_MIE_Z3] = '0;
    csr_arr_w.mie[CSR_MIE_Z4] = '0;
    csr_arr_w.mie[CSR_MIE_SEIE] = '0;  // TODO: remove
    csr_arr_w.mie[CSR_MIE_Z5] = '0;
    csr_arr_w.mie[XLEN-1:CSR_MIE_Z6] = '0;
    csr_arr_w.mtvec[1:0] = '0;  // Only direct mode is implemented for now.
    csr_arr_w.mcause.rsvd = '0;
    csr_arr_w.mhartid = MHARTID;

    // output
    unique case (raddr) inside
      CSR_MSTATUS: rdata = csr_arr.mstatus;
      CSR_MTVEC: rdata = csr_arr.mtvec;
      CSR_MEPC: rdata = csr_arr.mepc;
      CSR_MCAUSE: rdata = csr_arr.mcause;
      CSR_MHARTID: rdata = csr_arr.mhartid;
      default: rdata = '0;
    endcase

    commit_csr.valid = wvalid;
    commit_csr.addr  = waddr;
    unique case (waddr) inside
      CSR_MSTATUS: commit_csr.wdata = csr_arr_w.mstatus;
      CSR_MIE: commit_csr.wdata = csr_arr_w.mie;
      CSR_MTVEC: commit_csr.wdata = csr_arr_w.mtvec;
      CSR_MEPC: commit_csr.wdata = csr_arr_w.mepc;
      CSR_MCAUSE: commit_csr.wdata = csr_arr_w.mcause;
      CSR_MTVAL: commit_csr.wdata = csr_arr_w.mtval;
      CSR_MHARTID: commit_csr.wdata = csr_arr_w.mhartid;
      default: ;
    endcase

    csrs = csr_arr;

  end

  always_ff @(posedge clk) begin
    csr_arr <= csr_arr_w;

    if (rst) begin
      // TODO: Reset CSR values with `rst`. Only programs that explicitly initialize CSRs are supported for now.
    end
  end

endmodule
