// SPDX-License-Identifier: CERN-OHL-P-2.0
// コア本体（合成可能なソース、+incdir+、合成でも必要な define のみ）
// パスはこのファイルからの相対パス（Verilator の -F で読む）
// SystemVerilog のパッケージを先頭に置く
-F ../common/common.f

// package
overisc_cfg_pkg.sv
overisc_mem_pkg.sv
overisc_commit_pkg.sv
overisc_trace_pkg.sv
overisc_csr_priv_pkg.sv
overisc_pipe_pkg.sv

// interface
overisc_pipe_if.sv

// module
overisc_pcgen.sv
overisc_ifu.sv
overisc_predec.sv
overisc_fetch_buffer.sv
overisc_dec.sv
overisc_exec.sv
overisc_alu.sv
overisc_bru.sv
overisc_csr.sv
overisc_mul_comb.sv
overisc_div_comb.sv
overisc_lsu.sv
overisc_core_top.sv
