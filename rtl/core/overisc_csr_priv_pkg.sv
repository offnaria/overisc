// SPDX-License-Identifier: CERN-OHL-P-2.0
// CSR and priviledge definitions and utilities of Overisc core.

package overisc_csr_priv_pkg;
  import overisc_cfg_pkg::*;

  typedef enum logic [1:0] {
    LEVEL_U = 2'd0,  // User/Application
    LEVEL_S = 2'd1,  // Supervisor
    LELEL_M = 2'd3   // Machine
  } priv_level_e;

  typedef enum logic [11:0] {
    CSR_MTVEC = 'h305,
    CSR_MEPC = 'h341,
    CSR_MCAUSE = 'h342,
    CSR_MHARTID = 'hf14
  } csr_addr_e;

  typedef struct packed {
    logic [XLEN-1:0] mtvec;
    logic [XLEN-1:0] mepc;
    logic [XLEN-1:0] mcause;
    logic [XLEN-1:0] mhartid;
  } csr_arr_t;

  /* verilator lint_off UNUSEDSIGNAL */  // Suppress UNUSEDSIGNAL warnings about `addr`.
  function automatic logic is_implemented_csr(csr_addr_e addr);
    return addr inside {CSR_MTVEC, CSR_MEPC, CSR_MCAUSE, CSR_MHARTID};
  endfunction

  function automatic logic is_accessible_csr(csr_addr_e addr, priv_level_e level);
    return (level >= addr[9:8]) && is_implemented_csr(addr);
  endfunction

  function automatic logic is_writable_csr(csr_addr_e addr);
    return addr[11:10] != 2'b11;
  endfunction
  /* verilator lint_on UNUSEDSIGNAL */

endpackage
