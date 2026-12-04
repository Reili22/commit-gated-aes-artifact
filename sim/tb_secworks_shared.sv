// Two tenants time-share one secworks aes_core (original or commit-gated)
// through a round-robin scheduler. Each grant loads the tenant's key (init)
// and encrypts one block (next); the engine is released when the block is
// ready. Tenant 0 (attacker) uses AES-128 and requests continuously; tenant 1
// (victim) runs EPOCHS epochs of BLOCKS blocks with a random secret key
// length. The attacker's completion cycles and the victim's epoch boundaries
// are written to shared_events.csv.
module tb_secworks_shared;
  parameter int EPOCHS = 300;
  parameter int BLOCKS = 8;
  reg clk = 0, reset_n = 0;
  always #2 clk = ~clk;
  reg init = 0, next = 0, keylen = 0;
  reg [255:0] key = 0;
  reg [127:0] block = 0;
  wire ready, result_valid;
  wire [127:0] result;
  aes_core dut (.clk(clk), .reset_n(reset_n), .encdec(1'b1), .init(init),
                .next(next), .ready(ready), .key(key), .keylen(keylen),
                .block(block), .result(result), .result_valid(result_valid));

  longint cycle = 0;
  always @(posedge clk) cycle <= cycle + 1;

  task automatic run_op(input reg kl, input reg [255:0] k, input reg [127:0] b);
    @(negedge clk); keylen = kl; key = k; init = 1;
    @(negedge clk); init = 0;
    while (!ready) @(negedge clk);
    block = b; next = 1;
    @(negedge clk); next = 0;
    while (!ready) @(negedge clk);
  endtask

  integer fd, e, i, seed;
  reg vkl;
  reg [255:0] vkey, akey;
  initial begin
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    seed = $urandom(seed);
    fd = $fopen("shared_events.csv", "w");
    $fdisplay(fd, "cycle,event,arg");
    akey = {$urandom, $urandom, $urandom, $urandom, 128'h0};
    repeat (4) @(negedge clk); reset_n = 1; repeat (2) @(negedge clk);
    for (e = 0; e < EPOCHS; e++) begin
      vkl = $urandom % 2;
      vkey = {$urandom, $urandom, $urandom, $urandom, $urandom, $urandom, $urandom, $urandom};
      $fdisplay(fd, "%0d,EPOCH,%0d", cycle, vkl);
      for (i = 0; i < BLOCKS; i++) begin
        // Round-robin: attacker block, then victim block.
        run_op(1'b0, akey, {$urandom, $urandom, $urandom, $urandom});
        $fdisplay(fd, "%0d,ATT,0", cycle);
        run_op(vkl, vkey, {$urandom, $urandom, $urandom, $urandom});
      end
    end
    $fclose(fd);
    $display("DONE epochs=%0d", EPOCHS);
    $finish;
  end
endmodule
