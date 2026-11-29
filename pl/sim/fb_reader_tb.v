// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-FileCopyrightText: 2026 Howard M. Harte
//
// Bench for fb_reader: does the picture in memory come out of the pixel port,
// in the right order, at the right addresses?
//
// The geometry is shrunk to 64x4, keeping two bursts per line, the ping-pong
// swap and both pixel-to-AXI crossings. The value at byte offset N is N, so a
// scanout shifted by a pixel, off by a line or reading the wrong buffer gives
// a wrong number, not a plausible one. Then memory stops answering mid-frame:
// the late lines must show in the starvation counter and the next frame start
// must make the picture whole again. The two clocks are deliberately not
// simple multiples of each other.

`timescale 1ns / 1ps

module fb_reader_tb;

  localparam integer H_ACT = 64;
  localparam integer V_ACT = 4;
  localparam integer BEATS = 16;
  localparam [31:0] BASE = 32'h0001_0000;

  integer errors = 0;
  task check;
    input cond;
    input string what;
    begin
      if (!cond) begin
        $display("  FAIL  %0s", what);
        errors = errors + 1;
      end else $display("  ok    %0s", what);
    end
  endtask

  // 100 MHz AXI, 74.4 MHz pixel -- not a ratio, on purpose.
  reg clk = 1'b0;
  always #5 clk = ~clk;
  reg pix_clk = 1'b0;
  always #6.720 pix_clk = ~pix_clk;

  reg rstn = 1'b0, pix_rstn = 1'b0;
  reg enable = 1'b0;
  reg [31:0] stride = 32'd0;
  wire drain_done, drain_failed;

  fb_reader_drain_check drain_check (
      .clk    (clk),
      .pix_clk(pix_clk),
      .done   (drain_done),
      .failed (drain_failed)
  );

  // ------------------------------------------------------------ the AXI
  wire [5:0] arid, rid, awid, wid, bid;
  wire [31:0] araddr, awaddr;
  wire [3:0] arlen, awlen;
  wire [2:0] arsize, awsize, arprot, awprot;
  wire [1:0] arburst, awburst, arlock, awlock, rresp, bresp;
  wire [3:0] arcache, awcache, arqos, awqos;
  wire [63:0] rdata, wdata;
  wire [7:0] wstrb;
  wire arvalid, arready, rvalid, rready, rlast;
  wire awvalid, awready, wvalid, wready, wlast, bvalid, bready;

  // ---------------------------------------------------------- the video
  reg de = 1'b0, frame_start = 1'b0, line_start = 1'b0;
  wire [23:0] pixel;
  wire [31:0] frames, starve_cycles;

  fb_reader #(
      .H_ACT(H_ACT),
      .V_ACT(V_ACT),
      .BEATS(BEATS)
  ) dut (
      .clk          (clk),
      .rstn         (rstn),
      .enable       (enable),
      .base_addr    (BASE),
      .stride       (stride),
      .frames       (frames),
      .starve_cycles(starve_cycles),
      .pix_clk      (pix_clk),
      .pix_rstn     (pix_rstn),
      .de           (de),
      .frame_start  (frame_start),
      .line_start   (line_start),
      .pixel        (pixel),
      .m_awid       (awid),
      .m_awaddr     (awaddr),
      .m_awlen      (awlen),
      .m_awsize     (awsize),
      .m_awburst    (awburst),
      .m_awlock     (awlock),
      .m_awcache    (awcache),
      .m_awprot     (awprot),
      .m_awqos      (awqos),
      .m_awvalid    (awvalid),
      .m_awready    (awready),
      .m_wid        (wid),
      .m_wdata      (wdata),
      .m_wstrb      (wstrb),
      .m_wlast      (wlast),
      .m_wvalid     (wvalid),
      .m_wready     (wready),
      .m_bid        (bid),
      .m_bresp      (bresp),
      .m_bvalid     (bvalid),
      .m_bready     (bready),
      .m_arid       (arid),
      .m_araddr     (araddr),
      .m_arlen      (arlen),
      .m_arsize     (arsize),
      .m_arburst    (arburst),
      .m_arlock     (arlock),
      .m_arcache    (arcache),
      .m_arprot     (arprot),
      .m_arqos      (arqos),
      .m_arvalid    (arvalid),
      .m_arready    (arready),
      .m_rid        (rid),
      .m_rdata      (rdata),
      .m_rresp      (rresp),
      .m_rlast      (rlast),
      .m_rvalid     (rvalid),
      .m_rready     (rready)
  );

  axi_mem_bfm #(
      .DW   (64),
      .IDW  (6),
      .LENW (4),
      .WORDS(8192),
      .STALL(15),
      .RLAT (3)
  ) mem (
      .clk         (clk),
      .rstn        (rstn),
      .dead        (1'b0),
      .corrupt_en  (1'b0),
      .corrupt_addr(32'd0),
      .corrupt_xor (32'd0),
      .s_awid      (awid),
      .s_awaddr    (awaddr),
      .s_awlen     (awlen),
      .s_awsize    (awsize),
      .s_awburst   (awburst),
      .s_awvalid   (awvalid),
      .s_awready   (awready),
      .s_wid       (wid),
      .s_wdata     (wdata),
      .s_wstrb     (wstrb),
      .s_wlast     (wlast),
      .s_wvalid    (wvalid),
      .s_wready    (wready),
      .s_bid       (bid),
      .s_bresp     (bresp),
      .s_bvalid    (bvalid),
      .s_bready    (bready),
      .s_arid      (arid),
      .s_araddr    (araddr),
      .s_arlen     (arlen),
      .s_arsize    (arsize),
      .s_arburst   (arburst),
      .s_arvalid   (arvalid),
      .s_arready   (arready),
      .s_rid       (rid),
      .s_rdata     (rdata),
      .s_rresp     (rresp),
      .s_rlast     (rlast),
      .s_rvalid    (rvalid),
      .s_rready    (rready)
  );

  // ---------------------------------------------- fill memory: value = addr
  integer w;
  reg [23:0] fill_lo, fill_hi;
  initial begin
    // One step in: the memory model clears its array at time 0, and the
    // order of two initial blocks at the same time is not defined.
    #1;
    for (w = 0; w < 4096; w = w + 1) begin
      // Each 64-bit word holds two pixels; each pixel's low 24 bits are
      // its own byte address, so a misplaced pixel names its own offset.
      // Via intermediates: a sum inside a concatenation has no defined
      // width, and iverilog rightly refuses to guess.
      fill_lo    = BASE[23:0] + w * 8;
      fill_hi    = BASE[23:0] + w * 8 + 4;
      mem.mem[w] = {8'h00, fill_hi, 8'h00, fill_lo};
    end
  end

  // --------------------------------------------------- the video generator
  integer line, px;
  reg [23:0] got;
  reg [23:0] want;
  integer mismatches;

  task run_frame;
    input integer expected_stride;
    begin
      mismatches = 0;
      @(negedge pix_clk);
      frame_start = 1'b1;
      @(negedge pix_clk);
      frame_start = 1'b0;
      // a little vertical blanking, so the first line can be fetched
      repeat (200) @(negedge pix_clk);

      for (line = 0; line < V_ACT; line = line + 1) begin
        line_start = 1'b1;
        @(negedge pix_clk);
        line_start = 1'b0;
        @(negedge pix_clk);

        for (px = 0; px < H_ACT; px = px + 1) begin
          de = 1'b1;
          #1;
          got  = pixel;
          want = 24'(BASE + line * expected_stride + px * 4);
          if (got !== want) begin
            if (mismatches < 4)
              $display("        line %0d px %0d: got %06x want %06x", line, px, got, want);
            mismatches = mismatches + 1;
          end
          @(negedge pix_clk);
        end
        de = 1'b0;
        // horizontal blanking: time for the next line to be fetched
        repeat (60) @(negedge pix_clk);
      end
    end
  endtask

  initial begin
    repeat (5) @(negedge clk);
    rstn     = 1'b1;
    pix_rstn = 1'b1;
    repeat (5) @(negedge clk);
    enable = 1'b1;

    $display("[1] one frame, %0dx%0d, every pixel its own address", H_ACT, V_ACT);
    run_frame(H_ACT * 4);
    check(mismatches == 0, $sformatf("every pixel matched (%0d mismatches)", mismatches));
    check(starve_cycles == 32'd0, $sformatf(
          "no line was ever late (%0d starvation cycles)", starve_cycles));

    $display("[2] a second frame, to prove it wraps");
    run_frame(H_ACT * 4);
    check(mismatches == 0, $sformatf("every pixel matched again (%0d mismatches)", mismatches));
    check(frames >= 32'd1, $sformatf("the frame counter advanced (%0d)", frames));
    check(starve_cycles == 32'd0, $sformatf(
          "still no line late (%0d starvation cycles)", starve_cycles));

    // The memory stops answering reads for a while in the middle of a
    // frame. The lines it holds up are late: the pixels are wrong and the
    // starvation counter says why. The next frame must be whole again.
    $display("[3] reads held off mid-frame: late lines are counted");
    fork
      run_frame(H_ACT * 4);
      begin
        repeat (400) @(negedge pix_clk);
        force arready = 1'b0;
        repeat (300) @(negedge pix_clk);
        release arready;
      end
    join
    $display("        %0d mismatches, %0d starvation cycles", mismatches, starve_cycles);
    check(starve_cycles > 32'd0, "the late lines were counted");
    // The late line stays late -- and is counted -- until the next frame
    // start re-aligns the two sides, so the check that the damage is
    // over is on the frame after that.
    run_frame(H_ACT * 4);
    check(mismatches == 0, $sformatf("the next frame is whole again (%0d mismatches)", mismatches));
    begin : recover
      reg [31:0] prior;
      prior = starve_cycles;
      run_frame(H_ACT * 4);
      check(mismatches == 0 && starve_cycles == prior, $sformatf(
            "and the one after is whole with nothing counted (+%0d)", starve_cycles - prior));
    end

    $display("[4] nonzero stride skips padding between lines");
    @(negedge clk);
    stride = 32'd512;
    run_frame(512);
    check(mismatches == 0, "every pixel came from its padded line address");
    wait (drain_done);
    check(!drain_failed, "frame changes and disable drain every old burst");

    $display("");
    if (errors == 0) $display("fb_reader_tb: PASS");
    else $display("fb_reader_tb: FAIL -- %0d check(s)", errors);
    $finish;
  end

  initial begin
    #20_000_000;
    $display("fb_reader_tb: FAIL -- global timeout");
    $finish;
  end

endmodule

// A scripted single-beat AXI responder lets a full line queue even when
// no read data has returned. The generic memory BFM has a much shorter queue.
module fb_reader_drain_check (
    input  wire clk,
    input  wire pix_clk,
    output reg  done = 1'b0,
    output reg  failed = 1'b0
);
  localparam [31:0] OLD_BASE = 32'h0001_0000, NEW_BASE = 32'h0002_0000;
  localparam integer WIDTH = 1024, BURSTS_PER_LINE = WIDTH / 2;
  localparam integer ACCEPTED_BEFORE_STALL = 256;

  reg rstn = 1'b0, enable = 1'b0, frame_start = 1'b0;
  reg arready = 1'b0, rvalid = 1'b0;
  reg [31:0] base = OLD_BASE;
  wire arvalid, rready;
  wire [31:0] araddr;
  integer accepted = 0, returned = 0;

  fb_reader #(
      .H_ACT(WIDTH),
      .V_ACT(2),
      .BEATS(1)
  ) dut (
      .clk        (clk),
      .rstn       (rstn),
      .enable     (enable),
      .base_addr  (base),
      .stride     (32'd0),
      .pix_clk    (pix_clk),
      .pix_rstn   (rstn),
      .de         (1'b0),
      .frame_start(frame_start),
      .line_start (1'b0),
      .m_awready  (1'b0),
      .m_wready   (1'b0),
      .m_bid      (6'd0),
      .m_bresp    (2'd0),
      .m_bvalid   (1'b0),
      .m_araddr   (araddr),
      .m_arvalid  (arvalid),
      .m_arready  (arready),
      .m_rid      (6'd0),
      .m_rdata    (64'hbad0_bad0_bad0_bad0),
      .m_rresp    (2'd0),
      .m_rlast    (rvalid),
      .m_rvalid   (rvalid),
      .m_rready   (rready)
  );

  always @(posedge clk) begin
    if (!rstn) begin
      accepted <= 0;
      returned <= 0;
    end else begin
      if (arvalid && arready) accepted <= accepted + 1;
      if (rvalid && rready) returned <= returned + 1;
    end
  end

  task require(input condition, input string message);
    begin
      if (condition !== 1'b1) begin
        $display("  FAIL  framebuffer drain: %0s", message);
        failed = 1'b1;
      end
    end
  endtask

  task reset_reader;
    begin
      @(negedge clk);
      rstn    = 1'b0;
      enable  = 1'b0;
      base    = OLD_BASE;
      arready = 1'b1;
      repeat (5) @(negedge clk);
      rstn   = 1'b1;
      enable = 1'b1;
    end
  endtask

  task next_frame;
    begin
      @(negedge pix_clk);
      frame_start = 1'b1;
      @(negedge pix_clk);
      frame_start = 1'b0;
    end
  endtask

  task finish_drain(input integer total);
    begin
      rvalid = 1'b1;
      repeat (total - returned - 1) @(negedge clk);
      rvalid = 1'b0;
      repeat (8) @(negedge clk);
      require(returned == total - 1 && !arvalid && accepted == total,
              "even the last outstanding response blocks restart");

      arready = 1'b0;
      rvalid  = 1'b1;
      @(negedge clk);
      rvalid = 1'b0;
      repeat (8) @(negedge clk);
      require(returned == total && arvalid && araddr == NEW_BASE,
              "after the final response the new frame starts at its base");
    end
  endtask

  task exercise(input frame_boundary);
    reg [31:0] held_addr;
    begin
      reset_reader;
      wait (accepted == ACCEPTED_BEFORE_STALL);
      @(negedge clk);
      arready = 1'b0;
      wait (arvalid);
      @(negedge clk);
      held_addr = araddr;
      require(held_addr == OLD_BASE + 8 * ACCEPTED_BEFORE_STALL, "the 257th old burst is pending");

      base = NEW_BASE;
      if (frame_boundary) next_frame;
      else enable = 1'b0;
      repeat (8) @(negedge clk);
      require(arvalid && araddr == held_addr, "flush retains the stalled address");
      enable = 1'b1;
      repeat (3) @(negedge clk);
      require(arvalid && araddr == held_addr, "the same address is offered through re-enable");

      // The held address handshakes on the same edge that one old
      // RLAST arrives. There are still 256 reads to drain.
      arready = 1'b1;
      rvalid  = 1'b1;
      @(negedge clk);
      rvalid = 1'b0;
      require(accepted == 257 && returned == 1,
              "simultaneous AR and RLAST retire only one old response");
      repeat (8) @(negedge clk);
      require(!arvalid && accepted == 257, "no new AR while 256 responses are outstanding");

      finish_drain(ACCEPTED_BEFORE_STALL + 1);
    end
  endtask

  initial begin
    $display("  framebuffer drain: frame boundary with stalled AR");
    exercise(1'b1);
    $display("  framebuffer drain: disable and re-enable with stalled AR");
    exercise(1'b0);

    // The count must also represent the configured maximum when the
    // line length is a power of two and every address was accepted.
    $display("  framebuffer drain: a full line of %0d outstanding bursts", BURSTS_PER_LINE);
    reset_reader;
    wait (accepted == BURSTS_PER_LINE);
    base = NEW_BASE;
    next_frame;
    repeat (16) @(negedge clk);
    require(!arvalid && accepted == BURSTS_PER_LINE,
            "a full line outstanding is distinct from an empty queue");
    finish_drain(BURSTS_PER_LINE);
    done = 1'b1;
  end
endmodule
