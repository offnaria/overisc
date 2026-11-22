// SPDX-License-Identifier: Apache-2.0
// Unit test of the co-simulation (B7) without the core: a second Spike stands in for the core
// (Cosim::step_ref() gives its records). Every M0 test must run to a pass with no mismatch,
// and corrupting any compared field of a record must be reported as a mismatch.
//
// RVTESTS_DIR is set by sim/CMakeLists.txt.
#include <catch2/catch_test_macros.hpp>
#include <catch2/generators/catch_generators.hpp>
#include <catch2/generators/catch_generators_range.hpp>
#include <catch2/matchers/catch_matchers_string.hpp>
#include <fstream>
#include <functional>
#include <string>
#include <vector>

#include "cosim.h"
#include "elf_loader.h"

namespace {

constexpr uint64_t kDramBase = 0x80000000;
constexpr uint64_t kDramSize = 0x8000000;

std::vector<std::string> m0_list() {
  std::vector<std::string> v;
  std::ifstream f(std::string(RVTESTS_DIR) + "/m0.list");
  for (std::string line; std::getline(f, line);) {
    if (!line.empty()) v.push_back(line);
  }
  return v;
}

// Loads the program into a Cosim's own memory and returns the tohost address.
uint64_t load(Cosim& c, const std::string& name) {
  c.memory().add_region(kDramBase, kDramSize);
  ElfImage img;
  std::string err;
  const std::string path = std::string(RVTESTS_DIR) + "/" + name;
  INFO(path << ": " << err);
  REQUIRE(load_elf(path, c.memory(), &img, &err));
  REQUIRE(img.symbols.count("tohost"));
  return img.symbols.at("tohost");
}

uint64_t read64(SimMemory& m, uint64_t addr) {
  uint8_t b[8];
  m.read(addr, b, 8);
  uint64_t v = 0;
  for (int i = 0; i < 8; i++) v |= uint64_t{b[i]} << (8 * i);
  return v;
}

// Pair of a reference ("the core") and a checker, both on the same program.
struct Pair {
  Cosim ref{CosimConfig{}};
  Cosim chk{CosimConfig{}};
  uint64_t tohost = 0;
  explicit Pair(const std::string& name) {
    tohost = load(ref, name);
    load(chk, name);
  }
  bool done() { return read64(ref.memory(), tohost) != 0; }
};

}  // namespace

TEST_CASE("every M0 test passes on Spike against Spike", "[cosim]") {
  const auto tests = m0_list();
  REQUIRE_FALSE(tests.empty());
  const auto name = GENERATE_COPY(from_range(tests));
  INFO(name);
  Pair p(name);
  uint64_t n = 0;
  for (; n < 200000 && !p.done(); n++) {
    const CommitRecord r = p.ref.step_ref();
    INFO(p.chk.error());
    REQUIRE(p.chk.step(r));
  }
  REQUIRE(p.done());
  CHECK(read64(p.ref.memory(), p.tohost) == 1);  // pass
  CHECK(p.chk.steps() == n);
}

namespace {

// Runs a pair until `pick` selects a record, applies `corrupt` to it and returns the checker's
// verdict on it (the records before it must all match).
struct Corrupted {
  bool found = false;
  bool accepted = false;
  std::string error;
};

Corrupted run_corrupted(const std::string& name, const std::function<bool(const CommitRecord&)>& pick,
                        const std::function<void(CommitRecord&)>& corrupt) {
  Pair p(name);
  Corrupted out;
  for (uint64_t n = 0; n < 200000 && !p.done(); n++) {
    CommitRecord r = p.ref.step_ref();
    if (pick(r)) {
      corrupt(r);
      out.found = true;
      out.accepted = p.chk.step(r);
      out.error = p.chk.error();
      return out;
    }
    if (!p.chk.step(r)) {
      out.error = p.chk.error();
      return out;
    }
  }
  return out;
}

bool is_store(const CommitRecord& r) { return r.mem_valid && r.mem_wmask && !r.mem_rmask; }
bool is_load(const CommitRecord& r) { return r.mem_valid && r.mem_rmask && !r.mem_wmask; }

}  // namespace

TEST_CASE("corrupted records are reported", "[cosim]") {
  struct Case {
    const char* what;
    const char* test;
    std::function<bool(const CommitRecord&)> pick;
    std::function<void(CommitRecord&)> corrupt;
    const char* message;
  };
  const auto has_rd = [](const CommitRecord& r) { return r.rd_valid && r.order > 40; };
  const auto has_csr = [](const CommitRecord& r) { return r.csr_valid; };
  const auto trapped = [](const CommitRecord& r) { return r.trap_valid; };
  const auto any = [](const CommitRecord& r) { return r.order == 50; };
  const std::vector<Case> cases = {
      {"rd value", "rv64ui-p-add", has_rd, [](CommitRecord& r) { r.rd_data ^= 1; }, "register write differs"},
      {"rd address", "rv64ui-p-add", has_rd, [](CommitRecord& r) { r.rd_addr ^= 1; }, "register write differs"},
      {"missing rd", "rv64ui-p-add", has_rd, [](CommitRecord& r) { r.rd_valid = false; }, "register write differs"},
      {"extra rd", "rv64ui-p-add", is_store, [](CommitRecord& r) { r.rd_valid = true; r.rd_addr = 5; }, "register write differs"},
      {"pc", "rv64ui-p-add", any, [](CommitRecord& r) { r.pc += 4; }, "pc differs"},
      {"insn", "rv64ui-p-add", any, [](CommitRecord& r) { r.insn ^= 1u << 20; }, "instruction differs"},
      {"priv", "rv64ui-p-add", any, [](CommitRecord& r) { r.priv = 0; }, "privilege mode differs"},
      {"order", "rv64ui-p-add", any, [](CommitRecord& r) { r.order++; }, "order is not consecutive"},
      {"store data", "rv64ui-p-sd", is_store, [](CommitRecord& r) { r.mem_wdata ^= uint64_t{1} << (8 * (r.mem_vaddr & 7)); }, "memory access differs"},
      {"store mask", "rv64ui-p-sb", is_store, [](CommitRecord& r) { r.mem_wmask |= r.mem_wmask << 1 | r.mem_wmask >> 1; }, "memory access differs"},
      {"store address", "rv64ui-p-sw", is_store, [](CommitRecord& r) { r.mem_vaddr ^= 0x40; r.mem_paddr ^= 0x40; }, "memory access differs"},
      {"physical address", "rv64ui-p-sw", is_store, [](CommitRecord& r) { r.mem_paddr ^= 0x1000; }, "memory access differs"},
      {"load data", "rv64ui-p-ld", is_load, [](CommitRecord& r) { r.mem_rdata ^= uint64_t{1} << (8 * (r.mem_vaddr & 7)); }, "memory access differs"},
      {"missing access", "rv64ui-p-lw", is_load, [](CommitRecord& r) { r.mem_valid = false; }, "memory access differs"},
      {"csr value", "rv64ui-p-add", has_csr, [](CommitRecord& r) { r.csr_wdata ^= 4; }, "CSR write differs"},
      {"missing csr", "rv64ui-p-add", has_csr, [](CommitRecord& r) { r.csr_valid = false; }, "CSR write differs"},
      {"missing trap", "rv64ui-p-add", trapped, [](CommitRecord& r) { r.trap_valid = false; }, "Spike raised an exception"},
      {"extra trap", "rv64ui-p-add", any, [](CommitRecord& r) { r.trap_valid = true; r.trap_cause = 2; }, "the core raised an exception"},
      {"trap cause", "rv64ui-p-add", trapped, [](CommitRecord& r) { r.trap_cause ^= 1; }, "exception cause or tval differs"},
      {"trap tval", "rv64ui-p-add", trapped, [](CommitRecord& r) { r.trap_tval ^= 4; }, "exception cause or tval differs"},
      {"interrupt", "rv64ui-p-add", any, [](CommitRecord& r) { r.trap_valid = true; r.trap_cause = (uint64_t{1} << 63) | 7; }, "interrupts are not supported"},
  };
  for (const auto& c : cases) {
    SECTION(c.what) {
      const Corrupted out = run_corrupted(c.test, c.pick, c.corrupt);
      INFO(out.error);
      REQUIRE(out.found);
      CHECK_FALSE(out.accepted);
      CHECK_THAT(out.error, Catch::Matchers::ContainsSubstring(c.message));
    }
  }
}

TEST_CASE("an injected value replaces Spike's", "[cosim]") {
  Pair p("rv64ui-p-add");
  for (uint64_t n = 0; n < 200000; n++) {
    CommitRecord r = p.ref.step_ref();
    if (r.rd_valid && r.order > 40) {
      r.rd_data ^= 0x100;
      r.inject = true;
      REQUIRE(p.chk.step(r));
      CHECK(p.chk.last_ref().rd_data == r.rd_data);
      return;
    }
    REQUIRE(p.chk.step(r));
  }
  FAIL("no register write found");
}

TEST_CASE("a mismatch report shows the preceding commits", "[cosim]") {
  const Corrupted out = run_corrupted(
      "rv64ui-p-add", [](const CommitRecord& r) { return r.order == 30; }, [](CommitRecord& r) { r.pc += 4; });
  REQUIRE(out.found);
  INFO(out.error);
  CHECK_THAT(out.error, Catch::Matchers::ContainsSubstring("cosim mismatch at commit 30"));
  CHECK_THAT(out.error, Catch::Matchers::ContainsSubstring("#29 "));
  CHECK_THAT(out.error, Catch::Matchers::ContainsSubstring("core:  #30 "));
  CHECK_THAT(out.error, Catch::Matchers::ContainsSubstring("spike: #30 "));
}
