// SPDX-License-Identifier: CERN-OHL-P-2.0
// Executor module of Overisc core.

module overisc_exec
  import overisc_cfg_pkg::*, overisc_pipe_pkg::*, overisc_csr_priv_pkg::csr_arr_t;
  import overisc_commit_pkg::commit_csr_t;
#(
    parameter logic [XLEN-1:0] MHARTID = '0
) (
    input clk,
    input rst,

    overisc_pipe_if.sink   ex_sink,
    overisc_pipe_if.source ex_source,

    output logic bru_valid,
    output logic [XLEN-1:0] bru_tpc,

    overisc_pipe_if.monitor wb,

    // Interrupt related signals
    input [MTIME_W-1:0] mtime,

    output commit_csr_t commit_csr,

    output csr_arr_t csrs
);

  dec_source_t sink_data;
  exec_source_t source_data;
  /* verilator lint_off UNUSEDSIGNAL */
  wb_source_t wb_data;
  /* verilator lint_on UNUSEDSIGNAL */

  logic [XLEN-1:0] alu_rslt;
  logic bru_valid_tmp;
  logic [XLEN-1:0] csr_rdata;
  logic [XLEN-1:0] mul_rslt;
  logic [XLEN-1:0] div_rslt = '0;

  always_comb begin
    // setup


    // logic
    sink_data = dec_source_t'(ex_sink.data);
    wb_data = wb_source_t'(wb.data);

    source_data = '{
        alu_rslt: alu_rslt,
        csr_rdata: csr_rdata,
        mul_rslt: mul_rslt,
        div_rslt: div_rslt,
        rs1: sink_data.rs1,
        rs2: sink_data.rs2,
        rd: sink_data.rd,
        x1: sink_data.x1,
        x2: sink_data.x2,  // TODO: Set forward value for LSU.
        imm: sink_data.imm,
        wb_en: sink_data.wb_en,
        alu_cmd: sink_data.alu_cmd,
        alu_opa: sink_data.alu_opa,
        alu_opb: sink_data.alu_opb,
        bru_cmd: sink_data.bru_cmd,
        lsu_cmd: sink_data.lsu_cmd,
        csr_cmd: sink_data.csr_cmd,
        csr_id: sink_data.csr_id,
        csr_wdata: sink_data.csr_wdata,  // TODO: Implement forwarding logic.
        csr_wvalid: sink_data.csr_wvalid,
        mul_valid: sink_data.mul_valid,
        mul_cmd: sink_data.mul_cmd,
        div_valid: sink_data.div_valid,
        div_cmd: sink_data.div_cmd,
        is_op32: sink_data.is_op32,
        is_mret: sink_data.is_mret,
        is_rvc: sink_data.is_rvc,
        inst: sink_data.inst,
        trap_valid: sink_data.trap_valid,
        trap_cause: sink_data.trap_cause,
        trap_value: sink_data.trap_value,
        pc: sink_data.pc,
        untaken_pc: sink_data.untaken_pc,
        id: sink_data.id
    };

    // output
    ex_source.valid = ex_sink.valid;
    ex_source.data = source_data;
    ex_sink.ready = ex_source.ready;

    // TODO: Don't wait `ex_source.ready`, because it makes 
    // Currently this is required to prevent the branch instruction here from being retired by itself.
    bru_valid = bru_valid_tmp && ex_source.valid && ex_source.ready;

  end

  overisc_alu i_alu (
      .alu_cmd(sink_data.alu_cmd),
      .opa(sink_data.alu_opa),  // TODO: Implement forwarding logic.
      .opb(sink_data.alu_opb),  // TODO: Implement forwarding logic.
      .is_op32(sink_data.is_op32),
      .rslt(alu_rslt)
  );

  overisc_bru i_bru (
      .bru_cmd(sink_data.bru_cmd),
      .pc(sink_data.pc),
      .x1(sink_data.x1),  // TODO: Implement forwarding logic.
      .x2(sink_data.x2),  // TODO: Implement forwarding logic.
      .imm(sink_data.imm),
      .valid(bru_valid_tmp),
      .tpc(bru_tpc)
  );

  overisc_csr #(
      .MHARTID(MHARTID)
  ) i_csr (
      .raddr(sink_data.csr_id),
      .rdata(csr_rdata),
      .waddr(wb_data.csr_id),
      .wvalid(wb.valid && wb_data.csr_wvalid),
      .wdata(wb_data.csr_wdata),
      .tvalid(wb.valid && wb_data.trap_valid),
      .pc(wb_data.pc),
      .cause(wb_data.trap_cause),
      .trap_value(wb_data.trap_value),
      .ret(wb.valid && !wb_data.trap_valid),
      .*
  );

  overisc_mul_comb i_mul (
      .mul_cmd(sink_data.mul_cmd),
      .opa(sink_data.alu_opa),  // TODO: Implement forwarding logic.
      .opb(sink_data.alu_opb),  // TODO: Implement forwarding logic.
      .is_op32(sink_data.is_op32),
      .rslt(mul_rslt)
  );

  overisc_div_comb i_div (
      .div_valid(sink_data.div_valid),
      .div_cmd(sink_data.div_cmd),
      .opa(sink_data.alu_opa),  // TODO: Implement forwarding logic.
      .opb(sink_data.alu_opb),  // TODO: Implement forwarding logic.
      .is_op32(sink_data.is_op32),
      .rslt(div_rslt)
  );

endmodule
