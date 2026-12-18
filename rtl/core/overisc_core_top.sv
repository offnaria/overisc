// SPDX-License-Identifier: CERN-OHL-P-2.0
// Top module of Overisc core.

/* verilator lint_off UNUSEDSIGNAL */
module overisc_core_top
  import overisc_cfg_pkg::*, overisc_axi_pkg::*, overisc_commit_pkg::*, overisc_pipe_pkg::*, overisc_trace_pkg::*, overisc_csr_priv_pkg::*;
#(
    parameter logic [XLEN-1:0] RESET_VECTOR = '0,
    parameter logic [XLEN-1:0] MHARTID = '0
) (
    input clk,
    input rst,

    // Instruction bus
    output axi_req_t  ibus_req,
    input  axi_resp_t ibus_resp,

    // Data bus (cached)
    output axi_req_t  dbus_req,
    input  axi_resp_t dbus_resp,

    // IO bus (uncached)
    output axil_req_t  io_req,
    input  axil_resp_t io_resp,

    // Interrupt related signals
    input [MTIME_W-1:0] mtime,

    // Commit record
    output commit_t [NRET-1:0] commit
);

  // internal interface
  csr_arr_t csrs;

  overisc_pipe_if #(.DATA_W($bits(pcgen_source_t))) pcgen_source ();
  overisc_pipe_if #(.DATA_W($bits(ifu_source_t))) ifu_source ();
  overisc_pipe_if #(.DATA_W($bits(ifu_source_t))) predec_sink ();
  overisc_pipe_if #(.DATA_W($bits(predec_source_t))) predec_source ();
  overisc_pipe_if #(.DATA_W($bits(predec_source_t))) fb_source ();
  overisc_pipe_if #(.DATA_W($bits(dec_source_t))) dec_source ();
  overisc_pipe_if #(.DATA_W($bits(dec_source_t))) ex_sink ();
  overisc_pipe_if #(.DATA_W($bits(exec_source_t))) ex_source ();
  overisc_pipe_if #(.DATA_W($bits(lsu_source_t))) lsu_source ();
  overisc_pipe_if #(.DATA_W($bits(lsu_source_t))) wb ();  // write back

  // PC update
  logic bru_valid;
  logic [XLEN-1:0] bru_tpc;
  logic trap_valid;
  logic [XLEN-1:0] trap_vec;

  // debug
  trace_t trace;
  logic [63:0] commit_order, commit_order_w;
  logic [XLEN-1:0] wb_value;
  logic [XLEN-1:0] pcgen_npc;
  trace_id_t pcgen_nid;
  pcgen_source_t pcgen_data;
  ifu_source_t ifu_data;
  predec_source_t prdec_data, fb_data;
  trace_id_t fb_trace_id;
  logic fb_trace_valid;
  dec_source_t dec_data;
  exec_source_t ex_data;
  lsu_source_t lsu_data, wb_data;
  commit_csr_t commit_csr;
  logic inject;

  // instances
  overisc_pcgen #(.RESET_VECTOR(RESET_VECTOR)) i_pcgen (.*);

  overisc_ifu #() i_ifu (
      .ifu_sink(pcgen_source),
      .kill(bru_valid || trap_valid),
      .*
  );

  overisc_skid_buffer #(  // This would be merged into IFU in the future.
      .DATA_W($bits(ifu_source_t))
  ) i_skbuf_ifpd (
      .sink  (ifu_source),
      .source(predec_sink),
      .kill  (bru_valid || trap_valid),
      .*
  );

  overisc_predec #() i_predec (.*);

  overisc_fetch_buffer #(
      .DATA_T (predec_source_t),
      .DEPTH_W(4)
  ) i_fb (
      .sink  (predec_source),
      .source(fb_source),
      .kill  (bru_valid || trap_valid),
      .*
  );

  overisc_dec #() i_dec (
      .dec_sink(fb_source),
      .kill(bru_valid || trap_valid),
      .*
  );

  overisc_reg_slice #(  // TODO: Just for initial testing.
      .DATA_W($bits(dec_source_t))
  ) i_slice_idex (
      .sink  (dec_source),
      .source(ex_sink),
      .kill  (bru_valid || trap_valid),
      .*
  );

  overisc_exec #(.MHARTID(MHARTID)) i_exec (.*);

  overisc_lsu #() i_lsu (
      .lsu_sink(ex_source),
      .kill(trap_valid),
      .*
  );

  overisc_reg_slice #(  // TODO: Just for initial testing.
      .DATA_W($bits(lsu_source_t))
  ) i_slice_mawb (
      .sink  (lsu_source),
      .source(wb),
      .kill  (trap_valid),
      .*
  );

  always_comb begin
    // setup
    commit_order_w = commit_order;

    // logic
    pcgen_data = pcgen_source_t'(pcgen_source.data);
    ifu_data = ifu_source_t'(ifu_source.data);
    prdec_data = predec_source_t'(predec_source.data);
    fb_data = predec_source_t'(fb_source.data);
    dec_data = dec_source_t'(dec_source.data);
    ex_data = exec_source_t'(ex_source.data);
    lsu_data = lsu_source_t'(lsu_source.data);
    wb_data = lsu_source_t'(wb.data);

    trap_valid = wb.valid && wb_data.trap_valid;
    trap_vec = csrs.mtvec;

    trace = '0;
    trace.stage[TRACE_F0] = '{valid: 1'b1, id: pcgen_nid};  // Keep asserting valid is allowed.
    trace.stage[TRACE_F1] = '{valid: pcgen_source.hs(), id: pcgen_data.id};
    trace.stage[TRACE_F2] = '{valid: ifu_source.hs(), id: ifu_data.id};
    trace.stage[TRACE_FB] = '{valid: predec_source.hs(), id: prdec_data.id};
    trace.stage[TRACE_D] = '{valid: fb_trace_valid, id: fb_trace_id};
    trace.stage[TRACE_X] = '{valid: dec_source.hs(), id: dec_data.id};
    trace.stage[TRACE_M] = '{valid: ex_source.hs(), id: ex_data.id};
    trace.stage[TRACE_W] = '{valid: lsu_source.hs(), id: lsu_data.id};
    trace.f0_pc = pcgen_npc;
    trace.f2_inst = ifu_data.inst;
    trace.retire[0] = '{valid: lsu_source.hs(), id: lsu_data.id};  // TODO
    trace.redirect = bru_valid || trap_valid;  // TODO: Add other causes.
    trace.redirect_id = (trap_valid) ? wb_data.id : ex_data.id;  // TODO

    if (wb.hs()) begin
      commit_order_w = commit_order + 'd1;
    end
    wb_value = (|wb_data.csr_cmd) ? wb_data.csr_rdata : (wb_data.lsu_cmd.load) ? wb_data.load_value : (wb_data.mul_valid) ? wb_data.mul_rslt : (wb_data.div_valid) ? wb_data.div_rslt : wb_data.alu_rslt;

    inject = commit_csr.valid && (commit_csr.addr inside {CSR_MCYCLE, CSR_MINSTRET, CSR_CYCLE, CSR_TIME, CSR_INSTRET});

    // output
    commit[0] = '{
        valid: wb.hs(),
        order: commit_order,
        pc: wb_data.pc,
        insn: wb_data.inst,
        is_rvc: wb_data.is_rvc,
        priv: PRIV_M,  // TODO
        trap: '{
            valid: wb_data.trap_valid,
            cause: {1'b0, (XLEN - 6)'(0), wb_data.trap_cause},
            tval: wb_data.trap_value
        },
        rd: '{valid: wb_data.wb_en, addr: wb_data.rd, data: wb_value},
        mem: wb_data.commit_mem,
        csr: commit_csr,
        inject: inject
    };

  end

  always_ff @(posedge clk) begin
    commit_order <= commit_order_w;

    if (rst) begin
      commit_order <= '0;
    end
  end

  // TODO: Remove this block once implementation completed.
  always_comb begin
    if (0) begin
      $write("data=%d valid=%d ready=%d\n", wb.data, wb.valid, wb.ready);
    end
  end

endmodule
