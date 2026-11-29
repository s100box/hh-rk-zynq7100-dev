// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-FileCopyrightText: 2026 Howard M. Harte
//
// A small AXI3 slave holding the PL's registers, written out rather than built
// from AXI GPIO and an interconnect so the whole register side is one readable
// file. It takes one read and one write burst at a time (FIXED, INCR and WRAP;
// byte, halfword and word): bursts on GP1 in the ddr design, single beats from
// an AXI4-Lite crossbar port in the board design. Nothing above decodes the low
// address bits, so the 512-byte file aliases through whatever window it is
// given.
//
// addr[8:6] picks a block (0 = core, 1..5 = blk_rdata0..4, 6..7 read zero) and
// addr[5:2] a register in it. The core writes decode through the same three-bit
// block number as the reads; decoding them from [7:6] alone would make every
// block 3 write land in the core as well (0x11C, the GTX CH1_CTRL, on FAN_CTL).
// Address map and registers: doc/hh-rk-zynq7100-design.md section 13.2.

`default_nettype none

module axi4_regs #(
    parameter ID_W = 12,
    // Which BIST engines exist here, so software can tell a missing engine
    // from a broken one without knowing which bitstream it is talking to.
    parameter [2:0] BIST_CAPS = 3'b000
) (
    input wire clk,
    input wire rstn,

    // write address
    input  wire [ID_W-1:0] s_awid,
    input  wire [    31:0] s_awaddr,
    input  wire [     3:0] s_awlen,
    input  wire [     2:0] s_awsize,
    input  wire [     1:0] s_awburst,
    input  wire            s_awvalid,
    output wire            s_awready,

    // write data
    input  wire [31:0] s_wdata,
    input  wire [ 3:0] s_wstrb,
    input  wire        s_wlast,
    input  wire        s_wvalid,
    output wire        s_wready,

    // write response
    output wire [ID_W-1:0] s_bid,
    output wire [     1:0] s_bresp,
    output wire            s_bvalid,
    input  wire            s_bready,

    // read address
    input  wire [ID_W-1:0] s_arid,
    input  wire [    31:0] s_araddr,
    input  wire [     3:0] s_arlen,
    input  wire [     2:0] s_arsize,
    input  wire [     1:0] s_arburst,
    input  wire            s_arvalid,
    output wire            s_arready,

    // read data
    output wire [ID_W-1:0] s_rid,
    output wire [    31:0] s_rdata,
    output wire [     1:0] s_rresp,
    output wire            s_rlast,
    output wire            s_rvalid,
    input  wire            s_rready,

    // board. Only the bicolor LED8 is driven from here; LED1-4 and the keys
    // are plain EMIO GPIOs so that Linux can use gpio-leds and gpio-keys on
    // them (see the top level). The keys are still readable at 0x0C -- an
    // input costs nothing to fan out, and it keeps the register file useful
    // with no operating system at all.
    output wire [1:0] led8,
    input  wire [3:0] key_n,

    // design status, readable at 0x14. Bit 0 also drives LED8 (see above).
    // Anything crossing from another clock domain must be synchronized by
    // the caller -- this module just samples it.
    input wire [31:0] status,

    // the fan, in fan_ctrl.v: its status readable at 0x18, its control word
    // written at 0x1C. Both designs wire these through; a design with no
    // fan_ctrl ties fan_status low and leaves fan_ctrl unconnected.
    input  wire [31:0] fan_status,
    output wire [31:0] fan_ctrl,

    // frequency counters, already in this clock domain (see freq_ctr.v)
    input wire [31:0] freq0,
    input wire [31:0] freq1,
    input wire [31:0] freq2,
    input wire [31:0] freq3,
    input wire [31:0] freq_updates,

    // A general-purpose control/status pair at 0x3C whose bits each design
    // defines: both use it for the MIG ownership switch (axi_owner.v), and
    // the board design also for the cam_guard bypass (AUX[15]).
    output wire [15:0] aux_ctrl,
    input  wire [15:0] aux_status,

    // Sub-blocks, one register window each, so a BIST engine owns its own
    // registers instead of adding thirty ports to this module. Separate read
    // and write indexes: AW and AR are accepted independently, so a write
    // beat and a read beat can land on the same cycle, and a shared index
    // would hand the reader the writer's address.
    output wire [ 3:0] blk_waddr,
    output wire [ 3:0] blk_raddr,
    output wire [ 4:0] blk_we,
    output wire [31:0] blk_wdata,
    input  wire [31:0] blk_rdata0,
    input  wire [31:0] blk_rdata1,
    input  wire [31:0] blk_rdata2,
    input  wire [31:0] blk_rdata3,
    input  wire [31:0] blk_rdata4,
    input  wire [ 2:0] blk_irq
);

  localparam [31:0] ID_MAGIC = 32'h5A71_0002;

  // ---------------------------------------------------------------------
  // Board I/O
  // ---------------------------------------------------------------------
  reg [1:0] key_sync[3:0];
  wire [3:0] key_pressed;
  integer k;
  always @(posedge clk) begin
    for (k = 0; k < 4; k = k + 1)
    key_sync[k] <= {key_sync[k][0], ~key_n[k]};  // active low on the board
  end
  assign key_pressed = {key_sync[3][1], key_sync[2][1], key_sync[1][1], key_sync[0][1]};

  reg [31:0] count;
  always @(posedge clk) begin
    if (!rstn) count <= 32'd0;
    else count <= count + 32'd1;
  end

  reg [31:0] scratch;
  reg [ 8:0] ledreg;
  reg [31:0] fanreg;
  reg [15:0] auxreg;

  assign fan_ctrl = fanreg;
  assign aux_ctrl = auxreg;

  // The bicolor LED8 shows, without anything running on the CPU: solid when
  // status[0] says the design is up, otherwise a ~1.5 Hz alternating
  // heartbeat meaning "configured and clocked, but not up". LED[8] takes it
  // over for software. This one stays in the fabric on purpose -- it is the
  // board's answer when there is no software to ask.
  assign led8[0]  = ledreg[8] ? ledreg[4] : (status[0] ? 1'b1 : count[25]);
  assign led8[1]  = ledreg[8] ? ledreg[5] : (status[0] ? 1'b0 : ~count[25]);

  localparam [1:0] BURST_FIXED = 2'b00, BURST_INCR = 2'b01, BURST_WRAP = 2'b10;

  function valid_burst;
    input [1:0] kind;
    input [2:0] size;
    input [3:0] len;
    input [1:0] byte_offset;
    reg wrap_aligned;
    begin
      wrap_aligned = ({1'b0, byte_offset} & ((3'd1 << size) - 3'd1)) == 3'd0;
      valid_burst = size <= 3'd2 &&
                          (kind == BURST_FIXED || kind == BURST_INCR ||
                           (kind == BURST_WRAP && wrap_aligned &&
                            (len == 4'd1 || len == 4'd3 || len == 4'd7 || len == 4'd15)));
    end
  endfunction

  // A WRAP span is a power of two. Its low address bits advance inside the
  // span while the upper bits retain the aligned base. FIXED advances no bits.
  function [8:0] burst_mask;
    input [1:0] kind;
    input [2:0] size;
    input [3:0] len;
    begin
      case (kind)
        BURST_FIXED: burst_mask = 9'd0;
        BURST_WRAP:  burst_mask = (({5'd0, len} + 9'd1) << size) - 9'd1;
        default:     burst_mask = 9'h1FF;
      endcase
    end
  endfunction

  function [8:0] next_address;
    input [8:0] addr;
    input [2:0] bytes_per_beat;
    input [8:0] mask;
    reg [8:0] step;
    reg [8:0] incremented;
    begin
      step         = {6'd0, bytes_per_beat};
      // After an unaligned first beat, advance from the aligned address.
      incremented  = (addr & ~(step - 9'd1)) + step;
      next_address = (addr & ~mask) | (incremented & mask);
    end
  endfunction

  // ---------------------------------------------------------------------
  // Write channel: AW -> W through WLAST -> B
  // ---------------------------------------------------------------------
  localparam W_IDLE = 2'd0, W_DATA = 2'd1, W_RESP = 2'd2;

  reg [     1:0] wstate;
  reg [ID_W-1:0] awid_q;
  reg [8:0] waddr_q, wmask_q;
  reg [2:0] wstep_q;
  reg       write_rejected;
  reg       write_error;

  assign s_awready = (wstate == W_IDLE);
  assign s_wready  = (wstate == W_DATA);
  assign s_bvalid  = (wstate == W_RESP);
  assign s_bid     = awid_q;
  assign s_bresp   = (write_rejected || write_error) ? 2'b10 : 2'b00;  // SLVERR or OKAY

  wire [2:0] wblk = waddr_q[8:6];
  wire       wfire = (wstate == W_DATA) && s_wvalid && !write_rejected;
  wire       sub_block = (wblk >= 3'd1) && (wblk <= 3'd5);
  wire       full_word = &s_wstrb;
  wire       sub_wfire = wfire && full_word;

  // A sub-block receives an atomic register word. All-zero strobes are
  // a no-op. Other incomplete words are rejected without a write strobe.
  assign blk_waddr = waddr_q[5:2];
  assign blk_wdata = s_wdata;
  assign blk_we[0] = sub_wfire && (wblk == 3'd1);
  assign blk_we[1] = sub_wfire && (wblk == 3'd2);
  assign blk_we[2] = sub_wfire && (wblk == 3'd3);
  assign blk_we[3] = sub_wfire && (wblk == 3'd4);
  assign blk_we[4] = sub_wfire && (wblk == 3'd5);

  always @(posedge clk) begin
    if (!rstn) begin
      wstate         <= W_IDLE;
      awid_q         <= {ID_W{1'b0}};
      waddr_q        <= 9'd0;
      wmask_q        <= 9'd0;
      wstep_q        <= 3'd0;
      write_rejected <= 1'b0;
      write_error    <= 1'b0;
      scratch        <= 32'd0;
      ledreg         <= 9'd0;
      fanreg         <= 32'd0;
      auxreg         <= 16'd0;
    end else begin
      case (wstate)
        W_IDLE:
        if (s_awvalid) begin
          awid_q         <= s_awid;
          waddr_q        <= s_awaddr[8:0];
          wmask_q        <= burst_mask(s_awburst, s_awsize, s_awlen);
          wstep_q        <= 3'd1 << s_awsize;
          write_rejected <= !valid_burst(s_awburst, s_awsize, s_awlen, s_awaddr[1:0]);
          write_error    <= 1'b0;
          wstate         <= W_DATA;
        end
        W_DATA:
        if (s_wvalid) begin
          // wblk, not a second decode of the address (see the
          // header): 0x11C must not also land in FAN_CTL.
          if (wfire && wblk == 3'd0) begin
            case (waddr_q[5:2])
              4'd1: begin
                if (s_wstrb[0]) scratch[7:0] <= s_wdata[7:0];
                if (s_wstrb[1]) scratch[15:8] <= s_wdata[15:8];
                if (s_wstrb[2]) scratch[23:16] <= s_wdata[23:16];
                if (s_wstrb[3]) scratch[31:24] <= s_wdata[31:24];
              end
              4'd2: begin
                if (s_wstrb[0]) ledreg[7:0] <= s_wdata[7:0];
                if (s_wstrb[1]) ledreg[8] <= s_wdata[8];
              end
              4'd7: begin
                if (s_wstrb[0]) fanreg[7:0] <= s_wdata[7:0];
                if (s_wstrb[1]) fanreg[15:8] <= s_wdata[15:8];
                if (s_wstrb[2]) fanreg[23:16] <= s_wdata[23:16];
                if (s_wstrb[3]) fanreg[31:24] <= s_wdata[31:24];
              end
              4'd15: begin
                if (s_wstrb[0]) auxreg[7:0] <= s_wdata[7:0];
                if (s_wstrb[1]) auxreg[15:8] <= s_wdata[15:8];
              end
              default: ;  // read-only or unmapped: dropped
            endcase
          end
          // Keep the first error until B is accepted. Every beat
          // still advances the burst, and full-word beats commit.
          if (wfire && sub_block && !full_word && (|s_wstrb)) write_error <= 1'b1;
          waddr_q <= next_address(waddr_q, wstep_q, wmask_q);
          if (s_wlast) wstate <= W_RESP;
        end
        W_RESP:  if (s_bready) wstate <= W_IDLE;
        default: wstate <= W_IDLE;
      endcase
    end
  end

  // ---------------------------------------------------------------------
  // Read channel: AR -> R (s_arlen+1 beats)
  // ---------------------------------------------------------------------
  localparam R_IDLE = 1'b0, R_DATA = 1'b1;

  reg            rstate;
  reg [ID_W-1:0] arid_q;
  reg [8:0] raddr_q, rmask_q;
  reg [ 2:0] rstep_q;
  reg        read_rejected;
  reg [ 3:0] rcount;

  // ⚠ An `always @(*)` block, NOT a function called from a continuous
  // assign. A simulator re-evaluates `assign s_rdata = core_read(addr)`
  // only when `addr` changes, not when a register the function reads does,
  // so simulation returns stale data that synthesis does not.
  reg [31:0] core_rdata;
  always @(*) begin
    case (raddr_q[5:2])
      4'd0: core_rdata = ID_MAGIC;
      4'd1: core_rdata = scratch;
      4'd2: core_rdata = {23'd0, ledreg};
      4'd3: core_rdata = {28'd0, key_pressed};
      4'd4: core_rdata = count;
      4'd5: core_rdata = status;
      4'd6: core_rdata = fan_status;
      4'd7: core_rdata = fanreg;
      4'd8: core_rdata = freq0;
      4'd9: core_rdata = freq1;
      4'd10: core_rdata = freq2;
      4'd11: core_rdata = freq3;
      4'd12: core_rdata = freq_updates;
      4'd13: core_rdata = {29'd0, blk_irq};
      4'd14: core_rdata = {29'd0, BIST_CAPS};
      4'd15: core_rdata = {aux_status, auxreg};
      default: core_rdata = 32'd0;
    endcase
  end

  assign s_arready = (rstate == R_IDLE);
  assign s_rvalid  = (rstate == R_DATA);
  assign s_rid     = arid_q;
  assign s_rresp   = read_rejected ? 2'b10 : 2'b00;
  assign s_rlast   = (rcount == 4'd0);

  // A block's read data is combinational from blk_raddr, which is this
  // side's own address register -- never the write side's.
  assign blk_raddr = raddr_q[5:2];
  wire [2:0] rblk = raddr_q[8:6];
  wire [31:0] live_rdata = (rblk == 3'd0) ? core_rdata :
                     (rblk == 3'd1) ? blk_rdata0 :
                     (rblk == 3'd2) ? blk_rdata1 :
                     (rblk == 3'd3) ? blk_rdata2 :
                     (rblk == 3'd4) ? blk_rdata3 :
                     (rblk == 3'd5) ? blk_rdata4 :
                                      32'd0;

  // Counter/status registers and sub-blocks can change while the master
  // stalls. Capture the offered beat at the first stalled edge, then hold
  // it through acceptance. A following burst beat samples its own address.
  reg [31:0] held_rdata;
  reg read_stalled;
  assign s_rdata = read_rejected ? 32'd0 : (read_stalled ? held_rdata : live_rdata);
  always @(posedge clk) begin
    if (!rstn) begin
      held_rdata   <= 32'd0;
      read_stalled <= 1'b0;
    end else if (s_rvalid && !s_rready) begin
      if (!read_stalled) held_rdata <= live_rdata;
      read_stalled <= 1'b1;
    end else begin
      read_stalled <= 1'b0;
    end
  end

  always @(posedge clk) begin
    if (!rstn) begin
      rstate        <= R_IDLE;
      arid_q        <= {ID_W{1'b0}};
      raddr_q       <= 9'd0;
      rmask_q       <= 9'd0;
      rstep_q       <= 3'd0;
      read_rejected <= 1'b0;
      rcount        <= 4'd0;
    end else begin
      case (rstate)
        R_IDLE:
        if (s_arvalid) begin
          arid_q        <= s_arid;
          raddr_q       <= s_araddr[8:0];
          rmask_q       <= burst_mask(s_arburst, s_arsize, s_arlen);
          rstep_q       <= 3'd1 << s_arsize;
          read_rejected <= !valid_burst(s_arburst, s_arsize, s_arlen, s_araddr[1:0]);
          rcount        <= s_arlen;
          rstate        <= R_DATA;
        end
        R_DATA:
        if (s_rready) begin
          if (rcount == 4'd0) begin
            rstate <= R_IDLE;
          end else begin
            rcount  <= rcount - 4'd1;
            raddr_q <= next_address(raddr_q, rstep_q, rmask_q);
          end
        end
        default: ;  // Hold the current state for an unknown selector.
      endcase
    end
  end

endmodule

`default_nettype wire
