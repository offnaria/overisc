// SPDX-License-Identifier: CERN-OHL-P-2.0
// Pipeline structure definition of Overisc core.
//
// Macros are used to improve reusability, while core can access their flattened member
// without deep diving into the structure.

package overisc_pipe_pkg;
  import overisc_cfg_pkg::*, overisc_trace_pkg::trace_id_t, overisc_commit_pkg::commit_mem_t;

  // Actual structures
  `define PCGEN_SOURCE_T \
    logic [XLEN-1:0] pc; \
    logic [XLEN-1:0] untaken_pc; \
    trace_id_t id

  `define IFU_SOURCE_T \
    logic [ILEN-1:0] inst; \
    logic trap_valid; \
    logic [4:0] trap_cause; \
    logic [XLEN-1:0] trap_value

  `define PREDEC_SOURCE_T \
    logic is_rvc

  `define DEC_SOURCE_T \
    logic [4:0] rs1; \
    logic [4:0] rs2; \
    logic [4:0] rd; \
    logic [XLEN-1:0] x1; \
    logic [XLEN-1:0] x2; \
    logic [XLEN-1:0] imm; \
    logic wb_en; // write back enabled; This instruction will update gpr[rd]. \
    alu_cmd_t alu_cmd; \
    logic [XLEN-1:0] alu_opa; \
    logic [XLEN-1:0] alu_opb; \
    bru_cmd_t bru_cmd; \
    lsu_cmd_t lsu_cmd; \
    csr_cmd_t csr_cmd; \
    logic [11:0] csr_id; \
    logic [XLEN-1:0] csr_wdata; \
    logic csr_wvalid; \
    logic mul_valid; \
    mul_cmd_t mul_cmd; \
    logic div_valid; \
    div_cmd_t div_cmd; \
    logic is_op32; \
    logic is_mret

  `define EXEC_SOURCE_T \
    logic [XLEN-1:0] alu_rslt; \
    logic [XLEN-1:0] csr_rdata; \
    logic [XLEN-1:0] mul_rslt; \
    logic [XLEN-1:0] div_rslt

  `define LSU_SOURCE_T \
    logic [XLEN-1:0] load_value; \
    logic is_misaligned; \
    commit_mem_t commit_mem

  // Typedefs
  typedef enum int {
    ALU_ADD,
    ALU_SUB,
    ALU_SLL,
    ALU_SLT,
    ALU_SLTU,
    ALU_XOR,
    ALU_SRL,
    ALU_SRA,
    ALU_OR,
    ALU_AND
  } alu_cmd_e;
  typedef logic [ALU_AND:ALU_ADD] alu_cmd_t;

  typedef enum int {
    BRU_JAL,
    BRU_JALR,
    BRU_BEQ,
    BRU_BNE,
    BRU_BLT,
    BRU_BGE,
    BRU_BLTU,
    BRU_BGEU
  } bru_cmd_e;
  typedef logic [BRU_BGEU:BRU_JAL] bru_cmd_t;

  typedef enum logic [1:0] {
    LSU_BW_B,  // 1 Byte
    LSU_BW_H,  // 2 Byte
    LSU_BW_W,  // 4 Byte
    LSU_BW_D   // 8 Byte
  } lsu_bw_e;

  typedef struct packed {
    logic load;
    logic store;
    logic us;  // "unsigned", which is reserved word.
    lsu_bw_e bw;
  } lsu_cmd_t;

  typedef enum int {
    CSR_RW,
    CSR_RS,
    CSR_RC
  } csr_cmd_e;
  typedef logic [CSR_RC:CSR_RW] csr_cmd_t;

  typedef struct packed {
    logic h;  // If 1, return higher XLEN bits for mulh, mulhsu, and mulhu, otherwise lower for mul.
    logic [1:0] is_signed;  // [0]: `opa` is signed (mulh, mulhsu). [1]: `opb` is signed (mulh).
  } mul_cmd_t;

  typedef struct packed {
    logic rem;  // If 0, return quotient (div[u]), otherwise remainder (rem[u]).
    logic is_unsigned;
  } div_cmd_t;

  typedef struct packed {`PCGEN_SOURCE_T;} pcgen_source_t;

  typedef struct packed {
    `IFU_SOURCE_T;
    `PCGEN_SOURCE_T;
  } ifu_source_t;

  typedef struct packed {
    `PREDEC_SOURCE_T;
    `IFU_SOURCE_T;
    `PCGEN_SOURCE_T;
  } predec_source_t;

  typedef struct packed {
    `DEC_SOURCE_T;
    `PREDEC_SOURCE_T;
    `IFU_SOURCE_T;
    `PCGEN_SOURCE_T;
  } dec_source_t;

  typedef struct packed {
    `EXEC_SOURCE_T;
    `DEC_SOURCE_T;
    `PREDEC_SOURCE_T;
    `IFU_SOURCE_T;
    `PCGEN_SOURCE_T;
  } exec_source_t;

  typedef struct packed {
    `EXEC_SOURCE_T;
    `DEC_SOURCE_T;
    `PREDEC_SOURCE_T;
    `IFU_SOURCE_T;
    `PCGEN_SOURCE_T;
  } mem_source_t;

  typedef struct packed {
    `LSU_SOURCE_T;
    `EXEC_SOURCE_T;
    `DEC_SOURCE_T;
    `PREDEC_SOURCE_T;
    `IFU_SOURCE_T;
    `PCGEN_SOURCE_T;
  } lsu_source_t;

  typedef struct packed {
    `LSU_SOURCE_T;
    `EXEC_SOURCE_T;
    `DEC_SOURCE_T;
    `PREDEC_SOURCE_T;
    `IFU_SOURCE_T;
    `PCGEN_SOURCE_T;
  } wb_source_t;

endpackage
