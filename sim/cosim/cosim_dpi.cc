// SPDX-License-Identifier: Apache-2.0
#include "cosim_dpi.h"

#include <cstdio>
#include <memory>

#include "cosim.h"
#include "elf_loader.h"

namespace {

std::unique_ptr<Cosim> g_cosim;
CosimRunInfo g_info;

}  // namespace

void cosim_reset_run_info() {
  g_cosim.reset();
  g_info = CosimRunInfo{};
}

const CosimRunInfo& cosim_run_info() { return g_info; }

extern "C" {

// Sets up Spike with its own copy of the program. Returns 0 on success.
int overisc_cosim_init(const char* elf, long long reset_pc, long long dram_base, long long dram_size,
                       long long mhartid) {
  CosimConfig cfg;
  cfg.reset_pc = static_cast<uint64_t>(reset_pc);
  cfg.mhartid = static_cast<uint64_t>(mhartid);
  g_cosim = std::make_unique<Cosim>(cfg);
  g_cosim->memory().add_region(static_cast<uint64_t>(dram_base), static_cast<uint64_t>(dram_size));
  ElfImage image;
  std::string err;
  if (!load_elf(elf, g_cosim->memory(), &image, &err)) {
    std::fprintf(stderr, "overisc_cosim_init: %s\n", err.c_str());
    g_cosim.reset();
    return -1;
  }
  g_info = CosimRunInfo{};
  g_info.enabled = true;
  return 0;
}

// One commit record (overisc_commit_pkg::commit_t). Returns 0 if it matches Spike; on a
// mismatch prints the report to stderr and returns 1.
int overisc_cosim_step(long long order, long long pc, int insn, int is_rvc, int priv, int trap_valid,
                       long long trap_cause, long long trap_tval, int rd_valid, int rd_addr,
                       long long rd_data, int mem_valid, long long mem_vaddr, long long mem_paddr,
                       int mem_rmask, int mem_wmask, long long mem_rdata, long long mem_wdata,
                       int csr_valid, int csr_addr, long long csr_wdata, int inject) {
  if (!g_cosim) return 1;
  CommitRecord r;
  r.order = static_cast<uint64_t>(order);
  r.pc = static_cast<uint64_t>(pc);
  r.insn = static_cast<uint32_t>(insn);
  r.is_rvc = is_rvc != 0;
  r.priv = static_cast<uint8_t>(priv);
  r.trap_valid = trap_valid != 0;
  r.trap_cause = static_cast<uint64_t>(trap_cause);
  r.trap_tval = static_cast<uint64_t>(trap_tval);
  r.rd_valid = rd_valid != 0;
  r.rd_addr = static_cast<uint8_t>(rd_addr);
  r.rd_data = static_cast<uint64_t>(rd_data);
  r.mem_valid = mem_valid != 0;
  r.mem_vaddr = static_cast<uint64_t>(mem_vaddr);
  r.mem_paddr = static_cast<uint64_t>(mem_paddr);
  r.mem_rmask = static_cast<uint8_t>(mem_rmask);
  r.mem_wmask = static_cast<uint8_t>(mem_wmask);
  r.mem_rdata = static_cast<uint64_t>(mem_rdata);
  r.mem_wdata = static_cast<uint64_t>(mem_wdata);
  r.csr_valid = csr_valid != 0;
  r.csr_addr = static_cast<uint16_t>(csr_addr);
  r.csr_wdata = static_cast<uint64_t>(csr_wdata);
  r.inject = inject != 0;
  if (g_cosim->step(r)) {
    g_info.steps = g_cosim->steps();
    return 0;
  }
  g_info.mismatch = true;
  g_info.error = g_cosim->error();
  std::fputs(g_info.error.c_str(), stderr);
  return 1;
}

}  // extern "C"
