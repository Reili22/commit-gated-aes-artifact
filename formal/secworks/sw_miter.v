// Self-composition miter for a third-party AES core (secworks/aes aes_core,
// or our commit-gated patch of it). Both copies see the same public control
// inputs (reset, encdec, init, next) in every cycle; key, key length, and
// block are independent secrets. The property is that the core's public
// status outputs (ready, result_valid) are equal in every cycle.
module sw_miter (
  input wire          clk,
  input wire          reset_n,
  input wire          encdec,
  input wire          init,
  input wire          next,
  input wire [255:0]  key_a,    key_b,
  input wire          keylen_a, keylen_b,
  input wire [127:0]  block_a,  block_b
);
  wire rdy_a, rdy_b, rv_a, rv_b;
  wire [127:0] res_a, res_b;

  aes_core a (.clk(clk), .reset_n(reset_n), .encdec(encdec), .init(init),
              .next(next), .ready(rdy_a), .key(key_a), .keylen(keylen_a),
              .block(block_a), .result(res_a), .result_valid(rv_a));
  aes_core b (.clk(clk), .reset_n(reset_n), .encdec(encdec), .init(init),
              .next(next), .ready(rdy_b), .key(key_b), .keylen(keylen_b),
              .block(block_b), .result(res_b), .result_valid(rv_b));

`ifdef FORMAL
  reg init_cyc = 1'b1;
  always @(posedge clk) init_cyc <= 1'b0;
  always @(*) if (init_cyc) assume (!reset_n);

`ifdef COVER
  // Witness: a full block operation completes (next accepted while ready,
  // ready drops, ready and result_valid return) while the two copies use
  // different key lengths throughout.
  reg started = 1'b0, went_busy = 1'b0, done = 1'b0;
  always @(posedge clk) if (reset_n) begin
    if (next && rdy_a && !started) started <= 1'b1;
    if (started && !rdy_a) went_busy <= 1'b1;
    if (went_busy && rdy_a && rv_a) done <= 1'b1;
  end
  reg ed0, kla0, klb0;
  always @(posedge clk) if (next && rdy_a && !started) begin
    ed0 <= encdec; kla0 <= keylen_a; klb0 <= keylen_b;
  end
  // Operation inputs are held stable, as the upstream aes.v register wrapper does.
  always @(*) if (!init_cyc && started) begin
    assume (encdec == ed0 && keylen_a == kla0 && keylen_b == klb0);
    assume (keylen_a != keylen_b);
    assume (reset_n);
  end
  always @(*) if (!init_cyc) cover (done);
`else
  always @(*) if (!init_cyc) begin
    assert (rdy_a == rdy_b);
    assert (rv_a  == rv_b);
  end
`endif
`endif
endmodule
