// SPDX-License-Identifier: Apache-2.0
#include "cosim.h"

#include <riscv/cfg.h>
#include <riscv/csrs.h>
#include <riscv/disasm.h>
#include <riscv/encoding.h>
#include <riscv/mmu.h>
#include <riscv/processor.h>
#include <riscv/simif.h>
#include <riscv/trap.h>

#include <cinttypes>
#include <cstdio>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>

namespace {

constexpr uint64_t kCauseInterrupt = uint64_t{1} << 63;

bool is_zicsr(uint32_t insn) { return (insn & 0x7f) == 0x73 && ((insn >> 12) & 7) != 0 && ((insn >> 12) & 7) != 4; }

bool is_fetch_fault(uint64_t cause) {
  return cause == CAUSE_MISALIGNED_FETCH || cause == CAUSE_FETCH_ACCESS || cause == CAUSE_FETCH_PAGE_FAULT;
}

std::string hex(uint64_t v) {
  char buf[24];
  std::snprintf(buf, sizeof buf, "0x%016" PRIx64, v);
  return buf;
}

std::string hex_short(uint64_t v) {
  char buf[24];
  std::snprintf(buf, sizeof buf, "0x%" PRIx64, v);
  return buf;
}

uint8_t lane_mask(uint64_t addr, uint64_t len) {
  return static_cast<uint8_t>(((1u << len) - 1) << (addr & 7));
}

uint64_t byte_mask(uint8_t lanes) {
  uint64_t m = 0;
  for (int i = 0; i < 8; i++) {
    if (lanes & (1u << i)) m |= uint64_t{0xff} << (8 * i);
  }
  return m;
}

// mtvec with MODE fixed to direct: BASE is writable, bits 1:0 read as 0 (D-45). Spike's own
// mtvec also accepts the vectored mode.
class direct_tvec_csr_t : public csr_t {
 public:
  direct_tvec_csr_t(processor_t* const proc, const reg_t addr) : csr_t(proc, addr) {}
  reg_t read() const noexcept override { return val_; }

 protected:
  bool unlogged_write(const reg_t val) noexcept override {
    val_ = val & ~reg_t{3};
    return true;
  }

 private:
  reg_t val_ = 0;
};

}  // namespace

// Spike's processor on its own memory (simif_t is how the processor reaches memory).
class SpikeModel : public simif_t {
 public:
  explicit SpikeModel(const CosimConfig& c) : null_out_(nullptr) {
    cfg_.isa = c.isa.c_str();
    cfg_.priv = c.priv.c_str();
    cfg_.pmpregions = c.pmp_regions;
    cfg_.hartids = {static_cast<size_t>(c.mhartid)};
    cfg_.trigger_count = 0;
    log_ = std::fopen("/dev/null", "w");
    proc_ = std::make_unique<processor_t>(cfg_.isa, cfg_.priv, &cfg_, this, c.mhartid, false, log_, null_out_);
    harts_[c.mhartid] = proc_.get();
    // The commit log (log_reg_write and friends) is only kept while logging is enabled; the
    // printed log goes to /dev/null.
    proc_->enable_log_commits();
    proc_->get_state()->pc = c.reset_pc;
    auto& csrs = proc_->get_state()->csrmap;
    for (const uint16_t addr : c.removed_csrs) csrs.erase(addr);
    csrs[CSR_MARCHID] = std::make_shared<const_csr_t>(proc_.get(), CSR_MARCHID, c.marchid);
    if (!c.mtvec_vectored) {
      // traps read state.mtvec, CSR instructions the table: replace both
      auto mtvec = std::make_shared<direct_tvec_csr_t>(proc_.get(), CSR_MTVEC);
      proc_->get_state()->mtvec = mtvec;
      csrs[CSR_MTVEC] = mtvec;
    }
  }
  ~SpikeModel() override {
    proc_.reset();
    if (log_) std::fclose(log_);
  }

  // ---- simif_t ----
  char* addr_to_mem(reg_t paddr) override {
    if (!mem_.contains(paddr, 1)) return nullptr;
    return reinterpret_cast<char*>(mem_.host_ptr(paddr));
  }
  bool mmio_load(reg_t paddr, size_t len, uint8_t* bytes) override {
    // Only an injected load may read outside memory, and it reads what the core read.
    if (!pending_ || !pending_->inject || !pending_->mem_valid) return false;
    const uint64_t v = pending_->mem_rdata >> (8 * (paddr & 7));
    for (size_t i = 0; i < len; i++) bytes[i] = static_cast<uint8_t>(v >> (8 * i));
    return true;
  }
  bool mmio_store(reg_t, size_t, const uint8_t*) override { return false; }  // no MMIO in M0
  void proc_reset(unsigned) override {}
  const cfg_t& get_cfg() const override { return cfg_; }
  const std::map<size_t, processor_t*>& get_harts() const override { return harts_; }
  const char* get_symbol(uint64_t) override { return nullptr; }

  processor_t& proc() { return *proc_; }
  SimMemory& mem() { return mem_; }
  void set_pending(const CommitRecord* r) { pending_ = r; }

 private:
  cfg_t cfg_;
  SimMemory mem_;
  std::ostream null_out_;
  FILE* log_ = nullptr;
  std::unique_ptr<processor_t> proc_;
  std::map<size_t, processor_t*> harts_;
  const CommitRecord* pending_ = nullptr;
};

Cosim::Cosim(const CosimConfig& cfg) : cfg_(cfg), spike_(std::make_unique<SpikeModel>(cfg_)) {}
Cosim::~Cosim() = default;

SimMemory& Cosim::memory() { return spike_->mem(); }

std::string Cosim::format(const CommitRecord& r) const {
  std::ostringstream s;
  s << "#" << r.order << " " << hex(r.pc) << " ";
  char buf[16];
  std::snprintf(buf, sizeof buf, r.is_rvc ? "(%04x)    " : "(%08x)", r.is_rvc ? r.insn & 0xffff : r.insn);
  s << buf << " ";
  std::string dis = spike_->proc().get_disassembler()->disassemble(insn_t(r.is_rvc ? r.insn & 0xffff : r.insn));
  dis.resize(std::max<size_t>(dis.size(), 24), ' ');
  s << dis;
  if (r.priv != 3) s << " priv=" << int(r.priv);
  if (r.trap_valid) s << " trap cause=" << hex_short(r.trap_cause) << " tval=" << hex_short(r.trap_tval);
  if (r.rd_valid) s << " x" << int(r.rd_addr) << "=" << hex(r.rd_data);
  if (r.mem_valid) {
    s << " mem va=" << hex_short(r.mem_vaddr);
    if (r.mem_paddr != r.mem_vaddr) s << " pa=" << hex_short(r.mem_paddr);
    if (r.mem_rmask) s << " r[" << hex_short(r.mem_rmask) << "]=" << hex(r.mem_rdata);
    if (r.mem_wmask) s << " w[" << hex_short(r.mem_wmask) << "]=" << hex(r.mem_wdata);
  }
  if (r.csr_valid) s << " csr[" << hex_short(r.csr_addr) << "]=" << hex(r.csr_wdata);
  if (r.inject) s << " (inject)";
  return s.str();
}

void Cosim::fail(const CommitRecord& dut, const std::string& what) {
  std::ostringstream s;
  s << "cosim mismatch at commit " << steps_ << ": " << what << "\n";
  s << "  last " << history_.size() << " commits (core):\n";
  for (const auto& h : history_) s << "    " << h << "\n";
  s << "  core:  " << format(dut) << "\n";
  s << "  spike: " << format(last_ref_) << "\n";
  error_ = s.str();
}

CommitRecord Cosim::exec_one(const CommitRecord* dut, bool* ref_rdata_out, std::string* err) {
  processor_t& p = spike_->proc();
  state_t& st = *p.get_state();

  // ---- what Spike is about to execute ----
  CommitRecord ref;
  ref.pc = st.pc;
  ref.priv = static_cast<uint8_t>(st.prv);
  try {
    insn_t insn = p.get_mmu()->load_insn(st.pc).insn;
    ref.insn = static_cast<uint32_t>(insn.bits());
    ref.is_rvc = insn.length() == 2;
  } catch (trap_t&) {
    // fetch fault: Spike raises it again in step()
  }

  // ---- step ----
  st.log_reg_write.clear();
  st.log_mem_read.clear();
  st.log_mem_write.clear();
  spike_->set_pending(dut);
  p.step(1);
  spike_->set_pending(nullptr);

  // ---- what Spike did ----
  const auto& regs = st.log_reg_write;
  const bool own_mcause_write = is_zicsr(ref.insn) && (ref.insn >> 20) == CSR_MCAUSE;
  if (regs.count((uint64_t{CSR_MCAUSE} << 4) | 4) && !own_mcause_write) {
    ref.trap_valid = true;
    ref.trap_cause = st.mcause->read();
    ref.trap_tval = st.mtval->read();
  }
  if (!ref.trap_valid) {
    for (const auto& [key, val] : regs) {
      if ((key & 0xf) == 0 && (key >> 4) != 0) {
        ref.rd_valid = true;
        ref.rd_addr = static_cast<uint8_t>(key >> 4);
        ref.rd_data = static_cast<uint64_t>(val.v[0]);
      }
    }
    if (is_zicsr(ref.insn)) {
      const uint16_t addr = static_cast<uint16_t>(ref.insn >> 20);
      const auto it = regs.find((uint64_t{addr} << 4) | 4);
      if (it != regs.end()) {
        ref.csr_valid = true;
        ref.csr_addr = addr;
        ref.csr_wdata = static_cast<uint64_t>(it->second.v[0]);
      }
    }
    std::string mem_error;
    auto add_access = [&](uint64_t addr, uint64_t len, bool write, uint64_t data) {
      if (ref.mem_valid && (ref.mem_vaddr & ~uint64_t{7}) != (addr & ~uint64_t{7})) {
        mem_error = "Spike's access spans two aligned 8-byte blocks";
      }
      ref.mem_valid = true;
      ref.mem_vaddr = addr;
      ref.mem_paddr = addr;  // M0: no address translation
      const uint8_t lanes = lane_mask(addr, len);
      if (write) {
        ref.mem_wmask |= lanes;
        ref.mem_wdata |= (data << (8 * (addr & 7))) & byte_mask(lanes);
      } else {
        ref.mem_rmask |= lanes;
      }
    };
    for (const auto& [addr, data, len] : st.log_mem_read) add_access(addr, len, false, data);
    for (const auto& [addr, data, len] : st.log_mem_write) add_access(addr, len, true, data);
    // Spike does not log loaded values; for a plain load, memory still holds them
    bool ref_rdata = false;
    if (ref.mem_rmask && !ref.mem_wmask && spike_->mem().contains(ref.mem_vaddr & ~uint64_t{7}, 8)) {
      uint8_t b[8];
      spike_->mem().read(ref.mem_vaddr & ~uint64_t{7}, b, 8);
      for (int i = 0; i < 8; i++) ref.mem_rdata |= uint64_t{b[i]} << (8 * i);
      ref.mem_rdata &= byte_mask(ref.mem_rmask);
      ref_rdata = true;
    }
    *ref_rdata_out = ref_rdata;
    *err = mem_error;
    // injected values replace Spike's (after the comparison of which register is written)
    if (dut && dut->inject && ref.rd_valid && dut->rd_valid && dut->rd_addr == ref.rd_addr) {
      st.XPR.write(ref.rd_addr, dut->rd_data);
      ref.rd_data = dut->rd_data;
      ref.inject = true;
    }
  }
  return ref;
}

CommitRecord Cosim::step_ref() {
  bool ref_rdata = false;
  std::string err;
  CommitRecord r = exec_one(nullptr, &ref_rdata, &err);
  if (!err.empty()) throw std::runtime_error(err);
  r.order = ref_order_++;
  return r;
}

bool Cosim::step(const CommitRecord& dut) {
  if (!error_.empty()) return false;
  if (dut.trap_valid && (dut.trap_cause & kCauseInterrupt)) {
    last_ref_ = CommitRecord{};
    fail(dut, "interrupts are not supported by the co-simulation yet");
    return false;
  }
  bool ref_rdata = false;
  std::string err;
  CommitRecord ref = exec_one(&dut, &ref_rdata, &err);
  ref.order = dut.order;
  last_ref_ = ref;
  if (!err.empty()) {
    fail(dut, err);
    return false;
  }

  // ---- compare the instruction ----
  if (steps_ > 0 && dut.order != prev_order_ + 1) {
    fail(dut, "order is not consecutive (previous " + std::to_string(prev_order_) + ")");
    return false;
  }
  if (dut.pc != ref.pc) {
    fail(dut, "pc differs");
    return false;
  }
  if (dut.priv != ref.priv) {
    fail(dut, "privilege mode differs");
    return false;
  }
  const bool fetch_fault = ref.trap_valid && is_fetch_fault(ref.trap_cause);
  if (!fetch_fault && (dut.is_rvc != ref.is_rvc || (dut.is_rvc ? (dut.insn & 0xffff) != (ref.insn & 0xffff) : dut.insn != ref.insn))) {
    fail(dut, "instruction differs");
    return false;
  }
  if (dut.trap_valid != ref.trap_valid) {
    fail(dut, ref.trap_valid ? "Spike raised an exception, the core did not" : "the core raised an exception, Spike did not");
    return false;
  }
  if (ref.trap_valid && (dut.trap_cause != ref.trap_cause || dut.trap_tval != ref.trap_tval)) {
    fail(dut, "exception cause or tval differs");
    return false;
  }

  // ---- compare the effects ----
  if (!dut.trap_valid) {
    if (dut.rd_valid != ref.rd_valid || (ref.rd_valid && (dut.rd_addr != ref.rd_addr || dut.rd_data != ref.rd_data))) {
      fail(dut, "register write differs");
      return false;
    }
    if (dut.mem_valid != ref.mem_valid ||
        (ref.mem_valid && (dut.mem_vaddr != ref.mem_vaddr || dut.mem_paddr != ref.mem_paddr ||
                           dut.mem_rmask != ref.mem_rmask || dut.mem_wmask != ref.mem_wmask ||
                           (dut.mem_wdata & byte_mask(ref.mem_wmask)) != ref.mem_wdata ||
                           (ref_rdata && (dut.mem_rdata & byte_mask(ref.mem_rmask)) != ref.mem_rdata)))) {
      fail(dut, "memory access differs");
      return false;
    }
    if (dut.csr_valid != ref.csr_valid ||
        (ref.csr_valid && (dut.csr_addr != ref.csr_addr || dut.csr_wdata != ref.csr_wdata))) {
      fail(dut, "CSR write differs");
      return false;
    }
  }

  prev_order_ = dut.order;
  steps_++;
  history_.push_back(format(dut));
  if (history_.size() > cfg_.history) history_.pop_front();
  return true;
}
