// SPDX-License-Identifier: CERN-OHL-P-2.0
// Multiplier unit for RV64M instructions, implemented as a complete combinational logic.
// Note this may have significant impact on Fmax.

module overisc_mul_comb
  import overisc_cfg_pkg::XLEN, overisc_pipe_pkg::*;
(
    input mul_cmd_t mul_cmd,
    input [XLEN-1:0] opa,
    input [XLEN-1:0] opb,
    input is_op32,
    output logic [XLEN-1:0] rslt
);

  // sign extended operands
  logic signed [XLEN:0] opa_s;
  logic signed [XLEN:0] opb_s;

  logic [2*XLEN-1:0] rslt_intermid;

  always_comb begin
    opa_s = {mul_cmd.is_signed[0] && opa[XLEN-1], opa[XLEN-1:0]};
    opb_s = {mul_cmd.is_signed[1] && opb[XLEN-1], opb[XLEN-1:0]};

    rslt_intermid = (2 * XLEN)'(opa_s * opb_s);

    rslt = (mul_cmd.h) ? rslt_intermid[XLEN+:XLEN] : rslt_intermid[XLEN-1:0];
    if (is_op32) begin
      rslt = XLEN'(signed'(rslt_intermid[31:0]));
    end
  end

endmodule
