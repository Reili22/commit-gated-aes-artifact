// Functional and latency testbench for secworks/aes aes_core (original or
// commit-gated patch). Reads vec.txt lines "<keylen> <key256> <pt> <ct>",
// runs key init, encryption and decryption for each, checks results, and
// prints the cycles from init/next to ready for every operation.
module tb_secworks;
  reg clk = 0, reset_n = 0;
  always #2 clk = ~clk;
  reg encdec = 1, init = 0, next = 0, keylen = 0;
  reg [255:0] key = 0;
  reg [127:0] block = 0;
  wire ready, result_valid;
  wire [127:0] result;

  aes_core dut (.clk(clk), .reset_n(reset_n), .encdec(encdec), .init(init),
                .next(next), .ready(ready), .key(key), .keylen(keylen),
                .block(block), .result(result), .result_valid(result_valid));

  integer fd, r, kl, errors = 0, n = 0, lat;
  reg [255:0] k;
  reg [127:0] pt, ct;
  integer lat_init [0:1], lat_enc [0:1], lat_dec [0:1];

  task automatic op(input integer which, output integer cycles);
    // which: 0 = init, 1 = next
    @(negedge clk);
    if (which == 0) init = 1; else next = 1;
    @(negedge clk);
    init = 0; next = 0;
    cycles = 1;
    while (!ready) begin @(negedge clk); cycles = cycles + 1; end
  endtask

  initial begin
    for (int i = 0; i < 2; i++) begin lat_init[i] = -1; lat_enc[i] = -1; lat_dec[i] = -1; end
    repeat (4) @(negedge clk);
    reset_n = 1;
    repeat (2) @(negedge clk);
    fd = $fopen("vec.txt", "r");
    while (!$feof(fd)) begin
      r = $fscanf(fd, "%d %h %h %h", kl, k, pt, ct);
      if (r != 4) break;
      n++;
      keylen = kl; key = k;
      op(0, lat);
      if (lat_init[kl] < 0) lat_init[kl] = lat;
      else if (lat_init[kl] != lat) $display("NOTE init latency varies: %0d", lat);
      encdec = 1; block = pt;
      op(1, lat);
      if (lat_enc[kl] < 0) lat_enc[kl] = lat;
      if (result !== ct) begin errors++; $display("ERROR enc kl=%0d got %h exp %h", kl, result, ct); end
      encdec = 0; block = ct;
      op(1, lat);
      if (lat_dec[kl] < 0) lat_dec[kl] = lat;
      if (result !== pt) begin errors++; $display("ERROR dec kl=%0d got %h exp %h", kl, result, pt); end
    end
    $display("LATENCY init 128/256 = %0d/%0d  enc = %0d/%0d  dec = %0d/%0d",
             lat_init[0], lat_init[1], lat_enc[0], lat_enc[1], lat_dec[0], lat_dec[1]);
    $display("RESULT vectors=%0d errors=%0d %s", n, errors, (errors == 0 && n > 0) ? "PASS" : "FAIL");
    $finish;
  end
endmodule
