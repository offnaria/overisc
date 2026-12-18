// SPDX-License-Identifier: CERN-OHL-P-2.0
// Divider unit for RV64M instructions, implemented as a complete combinational logic.
// Note this may have significant impact on Fmax.

module overisc_div_comb
  import overisc_cfg_pkg::XLEN, overisc_pipe_pkg::*;
(
    input div_valid,
    input div_cmd_t div_cmd,
    input [XLEN-1:0] opa,
    input [XLEN-1:0] opb,
    input is_op32,
    output logic [XLEN-1:0] rslt
);

  function automatic logic [XLEN-1:0] calc();
    logic [XLEN-1:0] r1, r2, r3, rsltx;
    logic is_signed = !div_cmd.is_unsigned;
    logic neg_a, neg_b;
    logic cry = 1'b0;
    neg_a = is_signed && ((is_op32) ? opa[31] : opa[XLEN-1]);
    neg_b = is_signed && ((is_op32) ? opb[31] : opb[XLEN-1]);
    $write("opa=%x opb=%x neg_a=%x neg_b=%x\n", opa, opb, neg_a, neg_b);
    if (is_op32) begin
      {r1, r2} = {{(2 * XLEN - 32) {neg_a}}, opa[31:0]};
      r3 = {{{XLEN - 32} {neg_b}}, opb[31:0]};
    end else begin
      {r1, r2} = {{(XLEN) {neg_a}}, opa};
      r3 = opb;
    end
    if (neg_a) {r1, r2} = -{r1, r2};
    if (neg_b) r3 = -r3;
    if (r1 >= r3) begin
      r1 -= r3;
      cry = 1'b1;
    end else begin
      cry = 1'b0;
    end
    for (int c = XLEN; c > 0; --c) begin
      // $write("c=%2d r1=%x r2=%x r3=%x cry=%x\n", c, r1, r2, r3, cry);
      {r1, r2} = {r1[XLEN-2:0], r2, cry};
      if (r1 >= r3) begin
        r1 -= r3;
        cry = 1'b1;
      end else begin
        cry = 1'b0;
      end
    end
    // $write("     r1=%x r2=%x r3=%x cry=%x\n", r1, r2, r3, cry);
    r2 = {r2[XLEN-2:0], cry};
    if (div_cmd.rem) begin
      rsltx = (neg_a) ? -r1 : r1;
    end else begin
      rsltx = (neg_a ^ neg_b) ? -r2 : r2;
    end
    return (is_op32) ? XLEN'(signed'(rsltx[31:0])) : rsltx;
  endfunction

  always_comb begin
    rslt = '0;
    if (is_op32 && (opb[31:0] == '0)) begin
      rslt = (div_cmd.rem) ? {{(XLEN - 32) {opa[31]}}, opa[31:0]} : '1;
    end else if (opb == '0) begin
      rslt = (div_cmd.rem) ? opa : '1;
    end else if (!is_op32 && !div_cmd.is_unsigned&& (opa == ('d1 << (XLEN - 1))) && (opb == '1)) begin
      rslt = (div_cmd.rem) ? '0 : ~('1 >> 'd1);
    end else if (div_valid) begin
      rslt = calc();
    end
  end

endmodule
