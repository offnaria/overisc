// SPDX-License-Identifier: CERN-OHL-P-2.0
// PC generator module of Overisc core.
module overisc_pcgen
  import overisc_cfg_pkg::*, overisc_pipe_pkg::*, overisc_trace_pkg::trace_id_t;
#(
    parameter logic [XLEN-1:0] RESET_VECTOR = '0
) (
    input clk,
    input rst,

    overisc_pipe_if.source pcgen_source,

    // debug
    output logic [XLEN-1:0] pcgen_npc,  // next pc
    output trace_id_t pcgen_nid,  // next id

    // jumps
    input bru_valid,
    input [XLEN-1:0] bru_tpc,

    // traps
    input trap_valid,
    input [XLEN-1:0] trap_vec
);

  logic [XLEN-1:0] pc, pc_w;
  trace_id_t id, id_w;

  pcgen_source_t source_data;

  always_comb begin
    // setup
    pc_w = pc;
    id_w = id;

    // logic
    id_w = id + 'd1;
    if (trap_valid) begin
      pc_w = trap_vec;
    end else if (bru_valid) begin
      pc_w = bru_tpc;
    end else if (pcgen_source.ready) begin
      pc_w = pc + 'd4;
    end else begin
      id_w = id;
    end

    source_data = '{
        pc: pc,
        untaken_pc: '0,  // TODO
        id: id
    };

    // output
    pcgen_source.data = source_data;
    pcgen_source.valid = 1'b1;
    pcgen_npc = pc_w;
    pcgen_nid = id_w;
  end

  always_ff @(posedge clk) begin
    pc <= pc_w;
    id <= id_w;

    if (rst) begin
      pc <= RESET_VECTOR;
      id <= '0;  // to ease debug
    end
  end

endmodule
