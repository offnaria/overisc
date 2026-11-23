// SPDX-License-Identifier: Apache-2.0
// Co-simulation against Spike (B7, design.md 9.1, D-25).
//
// Spike runs as a library on its own copy of memory. For each commit record from the core,
// Cosim::step() steps Spike by one instruction and compares what Spike did with the record.
// Records are compared as they are; mismatches are never waived to make a test pass
// (CLAUDE.md, invariant 9).
//
// What is compared (see CommitRecord for the meaning of each field):
//   - order is consecutive, pc, insn (low 16 bits for RVC), is_rvc, priv
//   - trap: whether the instruction raised an exception, cause, tval. For a trapped instruction
//     rd/mem/csr are not compared (the core reports them invalid)
//   - rd: the integer register written (x0 is never reported) and its value
//   - mem: the access address and byte masks (Spike's lanes in the aligned 8 bytes), the
//     stored bytes under wmask and, for plain loads, the loaded bytes under rmask. In M0 the
//     physical address must equal the virtual address
//   - csr: the CSR written by a Zicsr instruction (CSRRS/CSRRC with rs1 = x0 and the
//     immediate forms with uimm = 0 do not write) and its value after the write
//   - inject: rd.data is copied into Spike instead of being compared (MMIO loads, counters)
#pragma once

#include <cstdint>
#include <deque>
#include <memory>
#include <string>
#include <vector>

#include "sim_memory.h"

// Mirror of overisc_commit_pkg::commit_t (rtl/core/overisc_commit_pkg.sv).
struct CommitRecord {
  uint64_t order = 0;
  uint64_t pc = 0;
  uint32_t insn = 0;
  bool is_rvc = false;
  uint8_t priv = 3;  // 0 U, 1 S, 3 M

  bool trap_valid = false;
  uint64_t trap_cause = 0;  // mcause format
  uint64_t trap_tval = 0;

  bool rd_valid = false;
  uint8_t rd_addr = 0;
  uint64_t rd_data = 0;

  bool mem_valid = false;
  uint64_t mem_vaddr = 0;
  uint64_t mem_paddr = 0;
  uint8_t mem_rmask = 0;  // byte lanes of the aligned 8 bytes, by vaddr[2:0]
  uint8_t mem_wmask = 0;
  uint64_t mem_rdata = 0;  // aligned 8 bytes
  uint64_t mem_wdata = 0;

  bool csr_valid = false;
  uint16_t csr_addr = 0;
  uint64_t csr_wdata = 0;

  bool inject = false;
};

struct CosimConfig {
  std::string isa = "rv64ima_zicsr_zifencei_zicntr";
  std::string priv = "m";    // M0: machine mode only (open issue 1 in docs/m0-tasks.md)
  unsigned pmp_regions = 0;  // M0: no PMP
  uint64_t reset_pc = 0x80000000;
  uint64_t mhartid = 0;
  size_t history = 16;  // records shown before a mismatch
  // Spike's CSRs that the core does not implement (accesses raise an illegal-instruction
  // exception on both). Default: the debug triggers (Sdtrig) and mcountinhibit (D-45).
  // Spike's sources are not modified; its CSR table is adjusted after construction.
  std::vector<uint16_t> removed_csrs = {0x320, 0x7a0, 0x7a1, 0x7a2, 0x7a3, 0x7a4, 0x7a8};
  uint64_t marchid = 0;         // Spike's own is 5
  bool mtvec_vectored = false;  // false: mtvec MODE is fixed to direct (bits 1:0 read as 0)
};

class SpikeModel;  // Spike behind a pimpl, so that users do not need Spike's headers

class Cosim {
 public:
  explicit Cosim(const CosimConfig& cfg);
  ~Cosim();

  // Spike's memory. Load the same program as the core's memory before the first step().
  SimMemory& memory();

  // Steps Spike by one instruction and compares it with `dut`. Returns false on a mismatch,
  // after which error() describes it and further steps are refused.
  bool step(const CommitRecord& dut);

  // Steps Spike by one instruction without a comparison and returns what it did as a record
  // (Spike standing in for the core; for testing the comparison itself).
  CommitRecord step_ref();

  // What Spike did in the last step(), in the core's record format (for tests and reports).
  const CommitRecord& last_ref() const { return last_ref_; }

  const std::string& error() const { return error_; }
  uint64_t steps() const { return steps_; }

  // Formats a record on one line, with Spike's disassembly.
  std::string format(const CommitRecord& r) const;

 private:
  CommitRecord exec_one(const CommitRecord* dut, bool* ref_rdata, std::string* err);
  void fail(const CommitRecord& dut, const std::string& what);

  CosimConfig cfg_;
  std::unique_ptr<SpikeModel> spike_;
  CommitRecord last_ref_;
  std::deque<std::string> history_;
  std::string error_;
  uint64_t steps_ = 0;
  uint64_t prev_order_ = 0;
  uint64_t ref_order_ = 0;
};
