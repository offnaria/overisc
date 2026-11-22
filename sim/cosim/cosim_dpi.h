// SPDX-License-Identifier: Apache-2.0
// DPI side of the co-simulation (overisc_sim_cosim.sv). The harness resets the run info before
// a run and reads it afterwards (like konata_dpi.h).
#pragma once

#include <cstdint>
#include <string>

struct CosimRunInfo {
  bool enabled = false;  // +cosim was given and Spike was set up
  uint64_t steps = 0;    // records compared without a mismatch
  bool mismatch = false;
  std::string error;  // the mismatch report
};

void cosim_reset_run_info();
const CosimRunInfo& cosim_run_info();
