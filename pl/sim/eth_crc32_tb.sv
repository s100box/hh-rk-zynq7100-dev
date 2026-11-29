// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-FileCopyrightText: 2026 Howard M. Harte
//
// Bench for eth_crc32, against known answers rather than a second copy of the
// same logic: a CRC checked against another implementation of the same
// convention agrees with itself and is rejected by every real device.
//
//   * CRC-32 of "123456789" is 0xCBF43926, the catalog check value for
//     CRC-32/ISO-HDLC (Ethernet's algorithm).
//   * The FCS run over a frame including its own FCS leaves a fixed residue.
//     The literature gives 0xC704DD7B or its bit-reverse 0xDEBB20E3, depending
//     on whether the register is kept reflected; eth_crc32 is not (it shifts
//     left, bytes in LSB first), so the value here is 0xC704DD7B. The check
//     value above pins the algorithm independently.

`timescale 1ns / 1ps

module eth_crc32_tb;

  int errors = 0;
  task automatic check(input bit cond, input string what);
    if (!cond) begin
      $display("  FAIL  %s", what);
      errors++;
    end else $display("  ok    %s", what);
  endtask

  logic clk = 0;
  always #5 clk = ~clk;

  logic rst = 1, en = 0;
  logic [7:0] data = 8'h00;
  logic [31:0] crc, fcs;

  eth_crc32 dut (
      .clk (clk),
      .rst (rst),
      .en  (en),
      .data(data),
      .crc (crc),
      .fcs (fcs)
  );

  task automatic feed(input byte unsigned b);
    @(negedge clk);
    data = b;
    en   = 1;
    @(negedge clk);
    en = 0;
  endtask

  byte unsigned frame[];
  int i;
  logic [31:0] saved_fcs;

  initial begin
    // ------------------------------------------------ 1. the check value
    $display("[1] the catalog check value for \"123456789\"");
    @(negedge clk);
    rst = 1;
    @(negedge clk);
    rst = 0;
    for (i = 0; i < 9; i++) feed(8'h31 + i);  // "123456789"
    @(negedge clk);
    check(fcs == 32'hCBF4_3926, $sformatf("CRC-32(\"123456789\") = %08x, want CBF43926", fcs));

    // ---------------------------------------------- 2. the frame residue
    $display("[2] the residue over a frame that includes its own FCS");
    // A minimal-looking frame: dst, src, type, some payload.
    frame = new[60];
    for (i = 0; i < 6; i++) frame[i] = 8'hFF;  // broadcast
    for (i = 6; i < 12; i++) frame[i] = 8'h02 + i;  // some source
    frame[12] = 8'h08;
    frame[13] = 8'h00;  // IPv4
    for (i = 14; i < 60; i++) frame[i] = i * 7;

    @(negedge clk);
    rst = 1;
    @(negedge clk);
    rst = 0;
    foreach (frame[i]) feed(frame[i]);
    @(negedge clk);
    saved_fcs = fcs;
    $display("        FCS over the frame = %08x", saved_fcs);

    // Now run the frame AND its FCS through, and require the residue.
    @(negedge clk);
    rst = 1;
    @(negedge clk);
    rst = 0;
    foreach (frame[i]) feed(frame[i]);
    feed(saved_fcs[7:0]);
    feed(saved_fcs[15:8]);
    feed(saved_fcs[23:16]);
    feed(saved_fcs[31:24]);
    @(negedge clk);
    check(crc == 32'hC704_DD7B, $sformatf("residue = %08x, want C704DD7B", crc));

    // ------------------------------------------------ 3. it can go wrong
    $display("[3] one flipped bit destroys the residue");
    @(negedge clk);
    rst = 1;
    @(negedge clk);
    rst       = 0;
    frame[30] = frame[30] ^ 8'h01;
    foreach (frame[i]) feed(frame[i]);
    feed(saved_fcs[7:0]);
    feed(saved_fcs[15:8]);
    feed(saved_fcs[23:16]);
    feed(saved_fcs[31:24]);
    @(negedge clk);
    check(crc != 32'hC704_DD7B, $sformatf("residue = %08x, which must NOT be C704DD7B", crc));

    $display("");
    if (errors == 0) $display("eth_crc32_tb: PASS");
    else $display("eth_crc32_tb: FAIL -- %0d check(s)", errors);
    $finish;
  end

  initial begin
    #1_000_000;
    $display("eth_crc32_tb: FAIL -- global timeout");
    $finish;
  end

endmodule
