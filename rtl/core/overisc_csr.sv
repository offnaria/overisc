// SPDX-License-Identifier: CERN-OHL-P-2.0
// Control and Status Register module of Overisc core.

// Parameter `WRITE_MODE` selects how CSR is written. `we` is write-enable by `if`, while `mask` is obviously mask.
// In early experiments, synthesis results were the same regardless of the method...

module overisc_csr
  import overisc_cfg_pkg::*, overisc_csr_priv_pkg::*;
  import overisc_commit_pkg::commit_csr_t;
#(
    parameter logic [XLEN-1:0] MHARTID = '0,
    parameter WRITE_MODE = 0  // 0: we, 1: mask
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

    // Interrupt related signals
    input [MTIME_W-1:0] mtime,

    input ret,  // retire

    output commit_csr_t commit_csr,

    output csr_arr_t csrs
);

  function automatic logic [XLEN-1:0] write_csr_we(
      logic [XLEN-1:0] csr_r, logic [XLEN-1:0] csr_wmask, logic [XLEN-1:0] csr_wdata);
    write_csr_we = csr_r;
    for (int i = 0; i < XLEN; ++i) begin
      if (csr_wmask[i]) begin
        write_csr_we[i] = csr_wdata[i];
      end
    end
  endfunction

  function automatic logic [XLEN-1:0] write_csr_mask(
      logic [XLEN-1:0] csr_r, logic [XLEN-1:0] csr_wmask, logic [XLEN-1:0] csr_wdata);
    write_csr_mask = (csr_r & ~csr_wmask) | (csr_wdata & csr_wmask);
  endfunction

  function automatic logic [XLEN-1:0] write_csr(logic [XLEN-1:0] csr_r, logic [XLEN-1:0] csr_wmask,
                                                logic [XLEN-1:0] csr_wdata);
    if (WRITE_MODE) return write_csr_we(csr_r, csr_wmask, csr_wdata);
    else return write_csr_mask(csr_r, csr_wmask, csr_wdata);
  endfunction

  csr_arr_t csr_arr, csr_arr_w;

  logic [XLEN-1:0] commit_wdata;

  always_comb begin
    // setup
    csr_arr_w = csr_arr;

    // logic
    // Zicntr
    csr_arr_w.mtime = mtime;
    csr_arr_w.mcycle = csr_arr.mcycle + 'd1;
    if (ret) begin
      csr_arr_w.minstret = csr_arr.minstret + 'd1;
    end
    commit_wdata = '0;
    if (tvalid) begin
      csr_arr_w.mepc = pc;
      csr_arr_w.mcause.intrpt = '0;  // TODO
      csr_arr_w.mcause.ecode = cause;
      csr_arr_w.mtval = trap_value;
    end else if (wvalid) begin
      unique case (waddr) inside
        CSR_MSTATUS: begin
          csr_arr_w.mstatus = write_csr(csr_arr.mstatus, get_csr_wmask(CSR_MSTATUS), wdata);
          commit_wdata = csr_arr_w.mstatus;
        end
        CSR_MIE: begin
          csr_arr_w.mie = write_csr(csr_arr.mie, get_csr_wmask(CSR_MIE), wdata);
          commit_wdata  = csr_arr_w.mie;
        end
        CSR_MTVEC: begin
          csr_arr_w.mtvec = write_csr(csr_arr.mtvec, get_csr_wmask(CSR_MTVEC), wdata);
          commit_wdata = csr_arr_w.mtvec;
        end
        CSR_MSCRATCH: begin
          csr_arr_w.mscratch = write_csr(csr_arr.mscratch, get_csr_wmask(CSR_MSCRATCH), wdata);
          commit_wdata = csr_arr_w.mscratch;
        end
        CSR_MEPC: begin
          csr_arr_w.mepc = write_csr(csr_arr.mepc, get_csr_wmask(CSR_MEPC), wdata);
          commit_wdata   = csr_arr_w.mepc;
        end
        CSR_MCAUSE: begin
          csr_arr_w.mcause = write_csr(csr_arr.mcause, get_csr_wmask(CSR_MCAUSE), wdata);
          commit_wdata = csr_arr_w.mcause;
        end
        CSR_MTVAL: begin
          csr_arr_w.mtval = write_csr(csr_arr.mtval, get_csr_wmask(CSR_MTVAL), wdata);
          commit_wdata = csr_arr_w.mtval;
        end
        CSR_MCYCLE: begin
          csr_arr_w.mcycle = write_csr(csr_arr.mcycle, get_csr_wmask(CSR_MCYCLE), wdata);
          commit_wdata = csr_arr_w.mcycle;
        end
        CSR_MINSTRET: begin
          csr_arr_w.minstret = write_csr(csr_arr.minstret, get_csr_wmask(CSR_MINSTRET), wdata);
          commit_wdata = csr_arr_w.minstret;
        end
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
      CSR_MCYCLE, CSR_CYCLE: rdata = csr_arr.mcycle;
      CSR_TIME: rdata = csr_arr.mtime;
      CSR_MINSTRET, CSR_INSTRET: rdata = csr_arr.minstret;
      CSR_MVENDORID: rdata = csr_arr.mvendorid;
      CSR_MARCHID: rdata = csr_arr.marchid;
      CSR_MIMPID: rdata = csr_arr.mimpid;
      CSR_MHARTID: rdata = csr_arr.mhartid;
      CSR_MCONFIGPTR: rdata = csr_arr.mconfigptr;
      default: rdata = '0;
    endcase

    commit_csr.valid = wvalid;
    commit_csr.addr = waddr;
    commit_csr.wdata = commit_wdata;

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
