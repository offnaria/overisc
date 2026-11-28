// SPDX-License-Identifier: CERN-OHL-P-2.0
// CSR and priviledge definitions and utilities of Overisc core.

package overisc_csr_priv_pkg;
  import overisc_cfg_pkg::*;

  typedef enum logic [11:0] {
    CSR_MSTATUS = 'h300,
    CSR_MISA = 'h301,
    CSR_MIE = 'h304,
    CSR_MTVEC = 'h305,
    CSR_MSCRATCH = 'h340,
    CSR_MEPC = 'h341,
    CSR_MCAUSE = 'h342,
    CSR_MTVAL = 'h343,
    CSR_MIP = 'h344,
    CSR_MCYCLE = 'hb00,
    CSR_MINSTRET = 'hb02,
    CSR_CYCLE = 'hc00,
    CSR_TIME = 'hc01,
    CSR_INSTRET = 'hc02,
    CSR_MVENDORID = 'hf11,
    CSR_MARCHID = 'hf12,
    CSR_MIMPID = 'hf13,
    CSR_MHARTID = 'hf14,
    CSR_MCONFIGPTR = 'hf15
  } csr_addr_e;

  function automatic logic [XLEN-1:0] get_csr_wmask(csr_addr_e waddr);
    unique case (waddr)
      CSR_MSTATUS: return 'h0000_0000_0000_0088;  // TODO
      CSR_MISA: return 'h0000_0000_0000_0000;
      CSR_MIE: return 'h0000_0000_0000_0888;  // TODO
      CSR_MTVEC: return 'hffff_ffff_ffff_fffc;  // Enforce direct mode.
      CSR_MSCRATCH: return 'hffff_ffff_ffff_ffff;
      CSR_MEPC: return 'hffff_ffff_ffff_fffc;  // TODO: Support IALIGN=16. i.e. mepc[1] is writable.
      CSR_MCAUSE: return 'hffff_ffff_ffff_ffff;
      CSR_MTVAL: return 'hffff_ffff_ffff_ffff;
      CSR_MIP: return 'h0000_0000_0000_0000;
      CSR_MCYCLE: return 'hffff_ffff_ffff_ffff;
      CSR_MINSTRET: return 'hffff_ffff_ffff_ffff;
      CSR_CYCLE: return 'h0000_0000_0000_0000;
      CSR_TIME: return 'h0000_0000_0000_0000;
      CSR_INSTRET: return 'h0000_0000_0000_0000;
      CSR_MVENDORID: return 'h0000_0000_0000_0000;
      CSR_MARCHID: return 'h0000_0000_0000_0000;
      CSR_MIMPID: return 'h0000_0000_0000_0000;
      CSR_MHARTID: return 'h0000_0000_0000_0000;
      CSR_MCONFIGPTR: return 'h0000_0000_0000_0000;
      default: return '0;
    endcase
  endfunction

  typedef enum logic [4:0] {
    ECAUSE_INST_MISSALIGNED,
    ECAUSE_INST_ACCESSFAULT,
    ECAUSE_INST_ILLEGAL,
    ECAUSE_BREAK,
    ECAUSE_LOAD_MISSALIGNED,
    ECAUSE_LOAD_ACCESSFAULT,
    ECAUSE_STORE_MISSALIGNED,
    ECAUSE_STORE_ACCESSFAULT,
    ECAUSE_ECALL_U,
    ECAUSE_ECALL_S,
    // 10: Reserved
    ECAUSE_ECALL_M = 'd11,
    ECAUSE_INST_PAGEFAULT,
    ECAUSE_LOAD_PAGEFAULT,
    // 14: Reserved
    ECAUSE_STORE_PAGEFAULT = 'd15,
    ECAUSE_DOUBLE_TRAP,
    // 17: Reserved
    ECAUSE_SOFTWARE_CHECK = 'd18,
    ECAUSE_HARDWARE_ERROR
    // 20-23: Reserved
    // 24-31: Designed for custom use
    // 32-47: Reserved
    // 48-63: Designed for custom use
  } exception_cause_e;

  typedef union packed {exception_cause_e ecause;} trap_cause_u;

  typedef struct packed {
    logic intrpt;  // Interrupt
    logic [XLEN-7:0] rsvd;
    trap_cause_u ecode;  // Exception Code
  } csr_mcause_t;

  typedef struct packed {
    logic [XLEN-1:0] mstatus;
    logic [XLEN-1:0] misa;
    logic [XLEN-1:0] mie;
    logic [XLEN-1:0] mtvec;
    logic [XLEN-1:0] mscratch;
    logic [XLEN-1:0] mepc;
    csr_mcause_t mcause;
    logic [XLEN-1:0] mtval;
    logic [XLEN-1:0] mip;
    logic [XLEN-1:0] mcycle;
    logic [XLEN-1:0] minstret;
    logic [XLEN-1:0] mtime;  // shadow of memory-mapped register
    logic [XLEN-1:0] mvendorid;
    logic [XLEN-1:0] marchid;
    logic [XLEN-1:0] mimpid;
    logic [XLEN-1:0] mhartid;
    logic [XLEN-1:0] mconfigptr;
  } csr_arr_t;

  /* verilator lint_off UNUSEDSIGNAL */  // Suppress UNUSEDSIGNAL warnings about `addr`.
  function automatic logic is_implemented_csr(csr_addr_e addr);
    return addr inside {
      CSR_MSTATUS,
      CSR_MISA,
      CSR_MIE,
      CSR_MTVEC,
      CSR_MSCRATCH,
      CSR_MEPC,
      CSR_MCAUSE,
      CSR_MTVAL,
      CSR_MIP,
      CSR_MCYCLE,
      CSR_MINSTRET,
      CSR_CYCLE,
      CSR_TIME,
      CSR_INSTRET,
      CSR_MVENDORID,
      CSR_MARCHID,
      CSR_MIMPID,
      CSR_MHARTID,
      CSR_MCONFIGPTR
    };
  endfunction

  function automatic logic is_readable_csr(csr_addr_e addr, priv_e level);
    return (level >= addr[9:8]) && is_implemented_csr(addr);
  endfunction

  function automatic logic is_writable_csr(csr_addr_e addr, priv_e level);
    return (addr[11:10] != 2'b11) && is_readable_csr(addr, level);
  endfunction
  /* verilator lint_on UNUSEDSIGNAL */

  typedef enum int {
    CSR_MIE_Z0   = 0,
    CSR_MIE_SSIE = 1,
    CSR_MIE_Z1   = 2,
    CSR_MIE_MSIE = 3,
    CSR_MIE_Z2   = 4,
    CSR_MIE_STIE = 5,
    CSR_MIE_Z3   = 6,
    CSR_MIE_MTIE = 7,
    CSR_MIE_Z4   = 8,
    CSR_MIE_SEIE = 9,
    CSR_MIE_Z5   = 10,
    CSR_MIE_MEIE = 11,
    CSR_MIE_Z6   = 12
  } csr_mie_e;



endpackage
