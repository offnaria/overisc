// SPDX-License-Identifier: Apache-2.0
// Test of the SV side of the co-simulation (overisc_sim_cosim.sv): records made by a second
// Spike are packed into commit_t (in the order of overisc_commit_pkg.sv) and driven into the
// module, which must find no mismatch; a corrupted record must stop the run with an ERROR.
// Checks that every field reaches the comparison unchanged.
//
// RVTESTS_DIR is set by sim/CMakeLists.txt.
#include <catch2/catch_test_macros.hpp>
#include <memory>
#include <string>
#include <vector>

#include "Vtb_cosim.h"
#include "cosim.h"
#include "cosim_dpi.h"
#include "elf_loader.h"
#include "sim_state.h"
#include "verilated.h"

namespace {

constexpr uint64_t kDramBase = 0x80000000;
constexpr uint64_t kDramSize = 0x8000000;

// Packs fields MSB first, as a packed struct is laid out.
class Packer {
 public:
  void field(uint64_t v, unsigned width) { fields_.push_back({v, width}); }
  // Writes the packed bits into a Verilator wide port (32-bit words, LSB first).
  template <class W>
  void store(W& port, unsigned total) const {
    for (unsigned i = 0; i < W::Words; i++) port[i] = 0;
    unsigned pos = total;
    for (const auto& [v, w] : fields_) {
      pos -= w;
      for (unsigned b = 0; b < w; b++) {
        if ((v >> b) & 1) port[(pos + b) / 32] |= uint32_t{1} << ((pos + b) % 32);
      }
    }
    REQUIRE(pos == 0);
  }

 private:
  std::vector<std::pair<uint64_t, unsigned>> fields_;
};

// commit_t in overisc_commit_pkg.sv (XLEN 64, ILEN 32, PADDR_W 56)
constexpr unsigned kCommitBits = 1 + 64 + 64 + 32 + 1 + 2 + (1 + 64 + 64) + (1 + 5 + 64) +
                                 (1 + 64 + 56 + 8 + 8 + 64 + 64) + (1 + 12 + 64) + 1;

void pack(const CommitRecord& r, Packer& p) {
  p.field(1, 1);  // valid
  p.field(r.order, 64);
  p.field(r.pc, 64);
  p.field(r.insn, 32);
  p.field(r.is_rvc, 1);
  p.field(r.priv, 2);
  p.field(r.trap_valid, 1);
  p.field(r.trap_cause, 64);
  p.field(r.trap_tval, 64);
  p.field(r.rd_valid, 1);
  p.field(r.rd_addr, 5);
  p.field(r.rd_data, 64);
  p.field(r.mem_valid, 1);
  p.field(r.mem_vaddr, 64);
  p.field(r.mem_paddr, 56);
  p.field(r.mem_rmask, 8);
  p.field(r.mem_wmask, 8);
  p.field(r.mem_rdata, 64);
  p.field(r.mem_wdata, 64);
  p.field(r.csr_valid, 1);
  p.field(r.csr_addr, 12);
  p.field(r.csr_wdata, 64);
  p.field(r.inject, 1);
}

struct Run {
  uint64_t driven = 0;
  bool finished = false;
};

// Drives up to `limit` records of `elf` (from a reference Spike); `corrupt_at` (if any) flips
// one rd bit of that record.
Run drive(const std::string& elf, uint64_t limit, int64_t corrupt_at) {
  sim_reset_state();
  cosim_reset_run_info();
  auto ctx = std::make_unique<VerilatedContext>();
  const std::string elf_arg = "+elf=" + elf;
  const char* argv[] = {"sim", "+cosim", elf_arg.c_str()};
  ctx->commandArgs(3, argv);
  ctx->quiet(true);
  auto m = std::make_unique<Vtb_cosim>(ctx.get());

  Cosim ref{CosimConfig{}};
  ref.memory().add_region(kDramBase, kDramSize);
  ElfImage img;
  std::string err;
  REQUIRE(load_elf(elf, ref.memory(), &img, &err));

  Run run;
  m->rst = 1;
  for (int i = 0; i < 4; i++) {
    m->clk = 0;
    m->eval();
    m->clk = 1;
    m->eval();
  }
  m->rst = 0;
  for (uint64_t n = 0; n < limit && !ctx->gotFinish(); n++) {
    CommitRecord r = ref.step_ref();
    if (static_cast<int64_t>(n) == corrupt_at) r.rd_data ^= 1;
    Packer p;
    pack(r, p);
    m->clk = 0;
    p.store(m->commit, kCommitBits);
    m->eval();
    m->clk = 1;
    m->eval();
    run.driven++;
  }
  run.finished = ctx->gotFinish();
  m->final();
  return run;
}

}  // namespace

TEST_CASE("records pass through the SV hook unchanged", "[cosim]") {
  // rv64ua-p-amoadd_d has register writes, loads, stores, AMOs, CSR writes and exceptions
  for (const char* t : {"rv64ui-p-add", "rv64ui-p-sb", "rv64ua-p-amoadd_d", "rv64ui-p-fence_i"}) {
    INFO(t);
    const Run run = drive(std::string(RVTESTS_DIR) + "/" + t, 400, -1);
    INFO(cosim_run_info().error);
    REQUIRE(cosim_run_info().enabled);
    CHECK_FALSE(cosim_run_info().mismatch);
    CHECK_FALSE(run.finished);
    CHECK(cosim_run_info().steps == run.driven);
  }
}

TEST_CASE("a mismatch stops the run with an error", "[cosim]") {
  const Run run = drive(std::string(RVTESTS_DIR) + "/rv64ui-p-add", 400, 120);
  CHECK(run.finished);
  CHECK(cosim_run_info().mismatch);
  CHECK(cosim_run_info().steps == 120);
  CHECK(sim_result().kind == SimResultKind::kError);
}
