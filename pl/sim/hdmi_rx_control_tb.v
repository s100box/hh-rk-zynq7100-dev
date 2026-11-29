// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-FileCopyrightText: 2026 Howard M. Harte

`timescale 1ns / 1ps

module hdmi_rx_control_tb;
  localparam integer WIDTH = 8, HEIGHT = 4;
  reg pclk = 1'b0, ref_clk = 1'b0, ref_rstn = 1'b0;
  always #5 pclk = ~pclk;
  always #7 ref_clk = ~ref_clk;

  reg de = 1'b0, ready = 1'b1, enable = 1'b1;
  reg hs = 1'b0, vs = 1'b0;
  reg [23:0] pixel = 24'd0;
  wire valid, sof, eol;
  wire [23:0] data;
  wire [31:0] stat1, stat2, stat3;
  hdmi_rx_capture dut (
      .pclk    (pclk),
      .de      (de),
      .hs      (hs),
      .vs      (vs),
      .d       (pixel),
      .m_tdata (data),
      .m_tvalid(valid),
      .m_tready(ready),
      .m_tuser (sof),
      .m_tlast (eol),
      .ref_clk (ref_clk),
      .ref_rstn(ref_rstn),
      .enable  (enable),
      .stat0   (),
      .stat1   (stat1),
      .stat2   (stat2),
      .stat3   (stat3)
  );

  integer errors = 0;
  task check(input condition, input [8*72-1:0] message);
    begin
      if (condition !== 1'b1) begin
        if (errors < 12) $display("  FAIL  %0s", message);
        errors = errors + 1;
      end
    end
  endtask

  // The frame number and position identify each beat independently of the
  // DUT. Partial frames must be exact prefixes, and omitted frames emit
  // nothing. The short lines still teach the ordinary DE-gap detector.
  function integer prefix(input integer frame);
    case (frame)
      1, 2, 4, 7, 10, 13: prefix = WIDTH * HEIGHT;
      3:                  prefix = 4;
      5:                  prefix = 1;
      8:                  prefix = 5;
      11, 12:             prefix = WIDTH;
      default:            prefix = 0;
    endcase
  endfunction

  integer expected_frame = 1, expected_beat = 0;
  integer expected_row, expected_col;
  reg was_stalled = 1'b0;
  reg [25:0] offered;
  always @(posedge pclk) begin
    if (was_stalled)
      check(valid && {sof, eol, data} === offered,
            "TVALID, TUSER, TLAST and data hold through the handshake");
    was_stalled = valid && !ready;
    offered     = {sof, eol, data};

    if (valid && ready) begin
      expected_row = expected_beat / WIDTH;
      expected_col = expected_beat % WIDTH;
      check(
          expected_frame <= 13 &&
                  data === {expected_frame[7:0], expected_row[7:0], expected_col[7:0]},
          "accepted pixels are the expected frame prefixes in order");
      check(sof === (expected_beat == 0) && eol === (expected_col == WIDTH - 1),
            "SOF and EOL accompany their original pixels");
      expected_beat = expected_beat + 1;
      if (expected_beat == prefix(expected_frame)) begin
        expected_beat  = 0;
        expected_frame = expected_frame + 1;
        while (expected_frame <= 13 && prefix(
            expected_frame
        ) == 0)
        expected_frame = expected_frame + 1;
      end
    end
  end

  integer frame = 0, row, col;
  reg stimulus_done = 1'b0;
  initial begin
    repeat (17000) @(negedge pclk);
    for (frame = 1; frame <= 13; frame = frame + 1) begin
      repeat (64) @(negedge pclk);
      if (frame == 11 || frame == 12) begin
        // Skip to the end of a long blank. Let real clocks reach and
        // hold saturation before this one-line signal interruption.
        dut.gap     = 24'hfffffc;
        dut.since_r = 24'hfffffc;
        repeat (8) @(negedge pclk);
        check(dut.gap == 24'hffffff && dut.since_r == 24'hffffff,
              "a long gap and interval hold at saturation");
        // Accelerate the diagnostic counters independently of DE.
        // The real transitions and clocks must saturate their values.
        dut.hs_edges = 17'h1fffe;
        hs           = ~hs;
        repeat (4) @(negedge pclk);
        hs = ~hs;
        vs = (frame == 12);
        hs = (frame == 12);
        repeat (4) @(negedge pclk);
        if (frame == 11) begin
          dut.hs_lo = 24'hfffffc;
          dut.vs_lo = 24'hfffffc;
        end else begin
          dut.hs_hi = 24'hfffffc;
          dut.vs_hi = 24'hfffffc;
        end
        repeat (8) @(negedge pclk);
        if (frame == 11)
          check(dut.hs_lo == 24'hffffff && dut.vs_lo == 24'hffffff,
                "low sync durations hold at saturation");
        else
          check(dut.hs_hi == 24'hffffff && dut.vs_hi == 24'hffffff,
                "high sync durations hold at saturation");
      end
      for (row = 0; row < ((frame == 11 || frame == 12) ? 1 : HEIGHT); row = row + 1) begin
        for (col = 0; col < WIDTH; col = col + 1) begin
          de    = 1'b1;
          pixel = {frame[7:0], row[7:0], col[7:0]};
          @(negedge pclk);
        end
        de = 1'b0;
        repeat (8) @(negedge pclk);
      end
    end
    stimulus_done = 1'b1;
  end

  initial begin
    repeat (5) @(negedge ref_clk);
    ref_rstn = 1'b1;

    $display("  hold EOL during horizontal blank without losing a pixel");
    wait (valid && data == 24'h020007);
    @(negedge pclk);
    ready = 1'b0;
    repeat (3) @(negedge pclk);
    ready = 1'b1;

    $display("  hold a mid-line beat, then discard only the unqueued tail");
    wait (valid && data == 24'h030003);
    @(negedge pclk);
    ready = 1'b0;
    repeat (3) @(negedge pclk);
    ready = 1'b1;

    $display("  assert SOF with READY low and hold it across another frame");
    wait (frame == 5);
    @(negedge pclk);
    ready = 1'b0;
    wait (de && pixel == 24'h050004);
    @(negedge pclk);
    check(valid && sof && data == 24'h050000, "SOF is offered before READY");
    wait (de && pixel == 24'h060102);
    @(negedge pclk);
    check(stat2[31:16] === 16'd1, "only the mid-line abandonment counted so far");
    ready = 1'b1;
    wait (de && pixel == 24'h070102);
    @(negedge pclk);
    check(stat2[31:16] === 16'd2 && stat3[6] === 1'b1,
          "the truncated SOF counted when accepted, the skipped frame did not");

    $display("  disable during a pending beat and re-enable mid-frame");
    wait (valid && data == 24'h080004);
    @(negedge pclk);
    ready  = 1'b0;
    enable = 1'b0;
    repeat (8) @(negedge pclk);
    ready = 1'b1;
    wait (de && pixel == 24'h090102);
    @(negedge pclk);
    enable = 1'b1;
    wait (de && pixel == 24'h0a0102);
    @(negedge pclk);
    check(stat2[31:16] === 16'd0 && stat3[7:6] === 2'b10,
          "disable clears abandonment status while measurements stay live");

    // Each frame publishes the timing measurements completed at the
    // preceding boundary. Check both polarity decisions at the PS pins.
    wait (de && pixel == 24'h0c0007);
    @(negedge pclk);
    check(stat1[31:16] === 16'hffff && stat3[4:3] === 2'b11,
          "long low sync yields active-high polarity and saturated v_total");
    wait (de && pixel == 24'h0d0007);
    @(negedge pclk);
    check(stat1[31:16] === 16'hffff && stat3[4:3] === 2'b00,
          "long high sync yields active-low polarity and saturated v_total");

    wait (stimulus_done);
    repeat (4) @(negedge pclk);
    check(expected_frame == 14 && expected_beat == 0,
          "two saturated intervals cannot prevent capture of the recovered frame");
    if (errors == 0) $display("hdmi_rx_control_tb: PASS");
    else $display("hdmi_rx_control_tb: FAIL (%0d)", errors);
    $finish;
  end

  initial begin
    #1_000_000;
    $display("hdmi_rx_control_tb: FAIL -- timeout");
    $finish;
  end
endmodule
