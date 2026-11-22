// SPDX-License-Identifier: Apache-2.0
// The co-simulation hook alone (test_cosim_glue.cc drives the commit records from C++).
module tb_cosim
  import overisc_commit_pkg::*;
(
    input logic clk,
    input logic rst,
    input commit_t [NRET-1:0] commit
);

  overisc_sim_cosim u_cosim (
      .clk   (clk),
      .rst   (rst),
      .commit(commit)
  );

endmodule
