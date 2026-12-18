// SPDX-License-Identifier: CERN-OHL-P-2.0
// Load Store Unit of Overisc core.

module overisc_lsu
  import overisc_cfg_pkg::*, overisc_axi_pkg::*, overisc_pipe_pkg::*, overisc_csr_priv_pkg::*;
  import overisc_commit_pkg::commit_mem_t;
#(

) (
    input clk,
    input rst,

    // Data bus (cached)
    output axi_req_t  dbus_req,
    input  axi_resp_t dbus_resp,

    // IO bus (uncached)
    output axil_req_t  io_req,
    input  axil_resp_t io_resp,

    overisc_pipe_if.sink   lsu_sink,
    overisc_pipe_if.source lsu_source,

    input kill
);

  typedef enum logic [1:0] {
    IDLE,
    READ,
    WRITE,
    WAIT
  } state_e;

  state_e state, state_w;
  logic killed, killed_w;
  logic is_ma, is_ma_w;
  logic trapped, trapped_w;
  exception_cause_e ecause, ecause_w;
  commit_mem_t commit_mem, commit_mem_w;

  // dbus
  logic dbus_awvalid, dbus_awvalid_w;
  axi_addr_t dbus_awaddr, dbus_awaddr_w;
  axi_size_t dbus_awsize, dbus_awsize_w;
  logic dbus_wvalid, dbus_wvalid_w;
  axi_data_t dbus_wdata, dbus_wdata_w;
  axi_strb_t dbus_wstrb, dbus_wstrb_w;
  logic dbus_bready, dbus_bready_w;

  logic dbus_arvalid, dbus_arvalid_w;
  axi_addr_t dbus_araddr, dbus_araddr_w;
  axi_size_t dbus_arsize, dbus_arsize_w;
  logic dbus_rready, dbus_rready_w;
  axi_data_t dbus_rdata, dbus_rdata_w;

  // TODO: io

  logic [  XLEN-1:0] load_value;
  logic [XLEN/8-1:0] rmask;
  logic [XLEN/8-1:0] wmask;

  // pipe
  logic sink_ready, sink_ready_w;
  exec_source_t sink_data, sink_data_w;

  lsu_source_t source_data;
  logic source_valid;

  // Misaligned access is not supported yet, even if the access fits in the bus/cache line.
  /* verilator lint_off UNUSEDSIGNAL */  // Suppress UNUSEDSIGNAL warnings about addr[MSB:4].
  function automatic logic is_misaligned(lsu_bw_e bw, axi_addr_t addr);
    unique case (bw)
      LSU_BW_B: return '0;  // Always aligned.
      LSU_BW_H: return addr[0] != '0;
      LSU_BW_W: return addr[1:0] != '0;
      LSU_BW_D: return addr[2:0] != '0;
    endcase
  endfunction

  function automatic axi_data_t calc_wdata(lsu_bw_e bw, logic [XLEN-1:0] data);
    unique case (bw)
      LSU_BW_B: return {(AXI_STRB_W / 1) {data[7:0]}};
      LSU_BW_H: return {(AXI_STRB_W / 2) {data[15:0]}};
      LSU_BW_W: return {(AXI_STRB_W / 4) {data[31:0]}};
      LSU_BW_D: return {(AXI_STRB_W / 8) {data[63:0]}};
    endcase
  endfunction

  function automatic axi_strb_t calc_wstrb(lsu_bw_e bw, axi_addr_t addr);
    unique case (bw)
      LSU_BW_B: return 'h01 << (addr[$clog2(AXI_STRB_W)-1:0] * 1);
      LSU_BW_H: return 'h03 << (addr[$clog2(AXI_STRB_W)-1:1] * 2);
      LSU_BW_W: return 'h0f << (addr[$clog2(AXI_STRB_W)-1:2] * 4);
      LSU_BW_D: return 'hff << (addr[$clog2(AXI_STRB_W)-1:3] * 8);
    endcase
  endfunction

  function automatic logic [XLEN-1:0] adjust_rdata(lsu_bw_e bw, axi_addr_t addr, axi_data_t data,
                                                   logic us);
    unique case (bw)
      LSU_BW_B: begin
        logic [7:0] tmp = 8'(data >> (addr[$clog2(AXI_STRB_W)-1:0] * 8));
        return (us) ? (XLEN)'(tmp) : (XLEN)'(signed'(tmp));
      end
      LSU_BW_H: begin
        logic [15:0] tmp = 16'(data >> (addr[$clog2(AXI_STRB_W)-1:1] * 16));
        return (us) ? (XLEN)'(tmp) : (XLEN)'(signed'(tmp));
      end
      LSU_BW_W: begin
        logic [31:0] tmp = 32'(data >> (addr[$clog2(AXI_STRB_W)-1:2] * 32));
        return (us) ? (XLEN)'(tmp) : (XLEN)'(signed'(tmp));
      end
      LSU_BW_D: begin
        logic [63:0] tmp = 64'(data >> (addr[$clog2(AXI_STRB_W)-1:3] * 64));
        return (us) ? (XLEN)'(tmp) : (XLEN)'(signed'(tmp));
      end
    endcase
  endfunction
  /* verilator lint_on UNUSEDSIGNAL */

  always_comb begin
    // setup
    state_w = state;
    killed_w = killed;
    is_ma_w = is_ma;
    trapped_w = trapped;
    ecause_w = ecause;
    commit_mem_w = commit_mem;
    dbus_awvalid_w = dbus_awvalid;
    dbus_awaddr_w = dbus_awaddr;
    dbus_awsize_w = dbus_awsize;
    dbus_wvalid_w = dbus_wvalid;
    dbus_wdata_w = dbus_wdata;
    dbus_wstrb_w = dbus_wstrb;
    dbus_bready_w = dbus_bready;
    dbus_arvalid_w = dbus_arvalid;
    dbus_araddr_w = dbus_araddr;
    dbus_arsize_w = dbus_arsize;
    dbus_rready_w = dbus_rready;
    dbus_rdata_w = dbus_rdata;
    sink_ready_w = sink_ready;
    sink_data_w = sink_data;

    // logic
    source_valid = '0;
    if (kill) begin
      killed_w = 1'b1;
    end

    case (state)
      IDLE: begin
        sink_data_w = exec_source_t'(lsu_sink.data);
        dbus_awaddr_w = axi_addr_t'(sink_data_w.alu_rslt);  // Expecting ALU calculated x[rs1]+imm.
        dbus_awsize_w = axi_size_t'(sink_data_w.lsu_cmd.bw);
        dbus_wdata_w = calc_wdata(sink_data_w.lsu_cmd.bw, sink_data_w.x2);
        dbus_wstrb_w = calc_wstrb(sink_data_w.lsu_cmd.bw, dbus_awaddr_w);
        dbus_araddr_w = axi_addr_t'(sink_data_w.alu_rslt);
        dbus_arsize_w = axi_size_t'(sink_data_w.lsu_cmd.bw);
        is_ma_w = is_misaligned(sink_data_w.lsu_cmd.bw, axi_addr_t'(sink_data_w.alu_rslt));
        trapped_w = sink_data_w.trap_valid || ((sink_data_w.lsu_cmd.load || sink_data_w.lsu_cmd.store) && is_ma_w);
        ecause_w = (sink_data_w.trap_valid) ? exception_cause_e'(sink_data_w.trap_cause) : (sink_data_w.lsu_cmd.load) ? ECAUSE_LOAD_MISSALIGNED : ECAUSE_STORE_MISSALIGNED; // TODO: Add page/access faults.
        if (sink_ready && lsu_sink.valid && !kill) begin
          // TODO: Support AMO. To ease implementation, do LOAD first.
          if (trapped_w) begin
            state_w = WAIT;
          end else if (sink_data_w.lsu_cmd.load) begin  // LOAD
            dbus_arvalid_w = 1'b1;
            dbus_rready_w = 1'b1;
            state_w = READ;
          end else if (sink_data_w.lsu_cmd.store) begin  // STORE
            dbus_awvalid_w = 1'b1;
            dbus_wvalid_w = 1'b1;
            dbus_bready_w = 1'b1;
            state_w = WRITE;
          end else begin  // non-memory operations
            state_w = WAIT;
          end
        end
      end
      READ: begin
        if (dbus_resp.ar_ready) begin
          dbus_arvalid_w = '0;
        end
        if (dbus_resp.r_valid) begin
          dbus_rready_w = '0;
          dbus_rdata_w  = dbus_resp.r.data;
        end
        if (!dbus_rready_w) begin
          source_valid = 1'b1;
          if (lsu_source.ready) begin
            state_w = IDLE;
          end
        end
      end
      WRITE: begin
        if (dbus_resp.aw_ready) begin
          dbus_awvalid_w = '0;
        end
        if (dbus_resp.w_ready) begin
          dbus_wvalid_w = '0;
        end
        if (dbus_resp.b_valid) begin
          dbus_bready_w = '0;
        end
        if (!dbus_bready_w) begin
          source_valid = 1'b1;
          if (lsu_source.ready) begin
            state_w = IDLE;
          end
        end
      end
      WAIT: begin
        source_valid = 1'b1;
        if (lsu_source.ready) begin
          state_w = IDLE;
        end
      end
      default: ;
    endcase

    rmask = (sink_data.lsu_cmd.load) ? (XLEN / 8)'(((1 << (1 << sink_data.lsu_cmd.bw)) - 1) << sink_data.alu_rslt[2:0]) : '0;
    wmask = (sink_data.lsu_cmd.store) ? (XLEN / 8)'(((1 << (1 << sink_data.lsu_cmd.bw)) - 1) << sink_data.alu_rslt[2:0]) : '0;
    commit_mem_w = '{
        valid: sink_data.lsu_cmd.load || sink_data.lsu_cmd.store,
        vaddr: sink_data.alu_rslt,
        paddr: axi_addr_t'(sink_data.alu_rslt),
        rmask: rmask,
        wmask: wmask,
        rdata: dbus_rdata_w[64*sink_data.alu_rslt[3]+:64],
        wdata: (XLEN)'(sink_data.x2 << (8 * sink_data.alu_rslt[2:0]))
    };

    load_value = adjust_rdata(sink_data.lsu_cmd.bw, dbus_araddr, dbus_rdata_w,
                              sink_data.lsu_cmd.us);  // TODO

    source_data = '{
        load_value: load_value,
        is_misaligned: is_ma,
        commit_mem: commit_mem_w,
        alu_rslt: sink_data.alu_rslt,
        csr_rdata: sink_data.csr_rdata,
        mul_rslt: sink_data.mul_rslt,
        div_rslt: sink_data.div_rslt,
        rs1: sink_data.rs1,
        rs2: sink_data.rs2,
        rd: sink_data.rd,
        x1: sink_data.x1,
        x2: sink_data.x2,
        imm: sink_data.imm,
        wb_en: sink_data.wb_en,
        alu_cmd: sink_data.alu_cmd,
        alu_opa: sink_data.alu_opa,
        alu_opb: sink_data.alu_opb,
        bru_cmd: sink_data.bru_cmd,
        lsu_cmd: sink_data.lsu_cmd,
        csr_cmd: sink_data.csr_cmd,
        csr_id: sink_data.csr_id,
        csr_wdata: sink_data.csr_wdata,
        csr_wvalid: sink_data.csr_wvalid,
        mul_valid: sink_data.mul_valid,
        mul_cmd: sink_data.mul_cmd,
        div_valid: sink_data.div_valid,
        div_cmd: sink_data.div_cmd,
        is_op32: sink_data.is_op32,
        is_mret: sink_data.is_mret,
        is_rvc: sink_data.is_rvc,
        inst: sink_data.inst,
        trap_valid: trapped,
        trap_cause: ecause,
        trap_value: sink_data.trap_value,
        pc: sink_data.pc,
        untaken_pc: sink_data.untaken_pc,
        id: sink_data.id
    };

    sink_ready_w = (state_w == IDLE);
    if (sink_ready_w) begin
      killed_w = '0;
    end

    // output
    lsu_sink.ready = sink_ready;
    lsu_source.data = source_data;
    lsu_source.valid = source_valid;

    dbus_req = '{
        default: '0,
        aw: '{
            default: '0,
            addr: dbus_awaddr,
            burst: AXI_BURST_INCR,  // correct?
            size: dbus_awsize
        },
        aw_valid: dbus_awvalid,
        w: '{
            default: '0,
            data: dbus_wdata,
            strb: dbus_wstrb,
            last: 1'b1  // correct?
        },
        w_valid: dbus_wvalid,
        b_ready: dbus_bready,
        ar: '{
            default: '0,
            addr: dbus_araddr,
            burst: AXI_BURST_INCR,  // correct?
            size: dbus_arsize
        },
        ar_valid: dbus_arvalid,
        r_ready: dbus_rready
    };
    io_req = '0;  // TODO

  end

  always_ff @(posedge clk) begin
    state <= state_w;
    killed <= killed_w;
    is_ma <= is_ma_w;
    trapped <= trapped_w;
    ecause <= ecause_w;
    commit_mem <= commit_mem_w;
    dbus_awvalid <= dbus_awvalid_w;
    dbus_awaddr <= dbus_awaddr_w;
    dbus_awsize <= dbus_awsize_w;
    dbus_wvalid <= dbus_wvalid_w;
    dbus_wdata <= dbus_wdata_w;
    dbus_wstrb <= dbus_wstrb_w;
    dbus_bready <= dbus_bready_w;
    dbus_arvalid <= dbus_arvalid_w;
    dbus_araddr <= dbus_araddr_w;
    dbus_arsize <= dbus_arsize_w;
    dbus_rready <= dbus_rready_w;
    dbus_rdata <= dbus_rdata_w;
    sink_ready <= sink_ready_w;
    sink_data <= sink_data_w;

    if (rst) begin
      state <= IDLE;
      killed <= '0;
      dbus_awvalid <= '0;
      dbus_wvalid <= '0;
      dbus_bready <= '0;
      dbus_arvalid <= '0;
      dbus_rready <= '0;
      sink_ready <= '0;
    end

    if (0) begin
      $write("dbus_req=0x%x dbus_resp=0x%x\n", dbus_req, dbus_resp);
      $write("io_req=0x%x io_resp=0x%x\n", io_req, io_resp);
    end
  end


endmodule
