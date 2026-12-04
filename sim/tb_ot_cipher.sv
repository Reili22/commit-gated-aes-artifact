// Latency/functional testbench for OpenTitan aes_cipher_core.
// Encrypts the FIPS-197 C.1-C.3 plaintext under 128/192/256-bit keys
// (several blocks each) and reports the cycles between the accepted input
// handshake and the accepted output handshake.
module tb_ot_cipher import aes_pkg::*; #(
  parameter bit SecMasking = 1
);
  localparam sbox_impl_e Impl = SecMasking ? SBoxImplDom : SBoxImplLut;
  localparam int NS = SecMasking ? 2 : 1;

  logic clk = 0, rst_n = 0;
  always #2 clk = ~clk;

  sp2v_e in_valid, in_ready, out_valid, out_ready, crypt, crypt_o, dkg, dkg_o;
  key_len_e key_len;
  logic entropy_req, entropy_ack;
  logic [edn_pkg::ENDPOINT_BUS_WIDTH-1:0] entropy;
  logic [3:0][3:0][7:0] state_init [NS];
  logic [7:0][31:0]     key_init [NS];
  logic [3:0][3:0][7:0] state_out [NS];
  logic [3:0][3:0][7:0] prd_state [NS];
  logic [7:0][31:0]     prd_key [NS];
  logic [3:0][3:0][7:0] din_mask;
  logic prng_reseed_o, key_clear_o, dout_clear_o, alert;

  aes_cipher_core #(
    .AES192Enable(1), .SecMasking(SecMasking), .SecSBoxImpl(Impl)
  ) dut (
    .clk_i(clk), .rst_ni(rst_n),
    .in_valid_i(in_valid), .in_ready_o(in_ready),
    .out_valid_o(out_valid), .out_ready_i(out_ready),
    .cfg_valid_i(1'b1), .op_i(CIPH_FWD), .key_len_i(key_len),
    .crypt_i(crypt), .crypt_o(crypt_o), .dec_key_gen_i(dkg), .dec_key_gen_o(dkg_o),
    .prng_reseed_i(1'b0), .prng_reseed_o(prng_reseed_o),
    .key_clear_i(1'b0), .key_clear_o(key_clear_o),
    .data_out_clear_i(1'b0), .data_out_clear_o(dout_clear_o),
    .alert_fatal_i(1'b0), .alert_o(alert),
    .prd_clearing_state_i(prd_state), .prd_clearing_key_i(prd_key),
    .force_masks_i(1'b0), .data_in_mask_o(din_mask),
    .entropy_req_o(entropy_req), .entropy_ack_i(entropy_ack), .entropy_i(entropy),
    .state_init_i(state_init), .key_init_i(key_init), .state_o(state_out));

  // Entropy source: acknowledge every request on the next cycle.
  always @(posedge clk) begin
    entropy_ack <= entropy_req && !entropy_ack;
    entropy     <= {$urandom, $urandom};
  end

  // OpenTitan layout: state[row][col]; FIPS byte 4c+r is row r, column c.
  // Key words are little-endian (byte 4w in bits [7:0] of word w).
  function automatic logic [3:0][3:0][7:0] to_state(input logic [127:0] b);
    for (int c = 0; c < 4; c++) for (int r = 0; r < 4; r++)
      to_state[r][c] = b[127 - 8*(4*c+r) -: 8];
  endfunction
  function automatic logic [127:0] from_state(input logic [3:0][3:0][7:0] s);
    for (int c = 0; c < 4; c++) for (int r = 0; r < 4; r++)
      from_state[127 - 8*(4*c+r) -: 8] = s[r][c];
  endfunction

  integer errors = 0;
  integer lat [3];
  logic [127:0] pt = 128'h00112233445566778899aabbccddeeff;
  logic [255:0] fkey = 256'h000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f;
  logic [127:0] exp_ct [3] = '{128'h69c4e0d86a7b0430d8cdb78070b4c55a,
                               128'hdda97ca4864cdfe06eaf70a0ec0d7191,
                               128'h8ea2b7ca516745bfeafc49904b496089};

  task automatic run_block(input int m, output int cycles);
    logic [127:0] res, mask;
    logic [255:0] key;
    // key words: key_init[share][i] is word i; top-aligned key container.
    key = (m == 0) ? {fkey[255:128], 128'h0} : (m == 1) ? {fkey[255:64], 64'h0} : fkey;
    mask = SecMasking ? {$urandom, $urandom, $urandom, $urandom} : '0;
    key_len = (m == 0) ? AES_128 : (m == 1) ? AES_192 : AES_256;
    for (int s = 0; s < NS; s++) begin
      state_init[s] = to_state(s == 0 ? (pt ^ mask) : mask);
      for (int w = 0; w < 8; w++)
        key_init[s][w] = (s == 0) ? {key[255-32*w-24 -: 8], key[255-32*w-16 -: 8],
                                     key[255-32*w-8 -: 8], key[255-32*w -: 8]} : '0;
    end
    @(negedge clk);
    in_valid = SP2V_HIGH; crypt = SP2V_HIGH; dkg = SP2V_LOW;
    do @(posedge clk); while (in_ready != SP2V_HIGH);
    @(negedge clk);
    in_valid = SP2V_LOW; crypt = SP2V_LOW;
    cycles = 1;
    while (out_valid != SP2V_HIGH) begin @(negedge clk); cycles++; end
    res = '0;
    for (int s = 0; s < NS; s++) res ^= from_state(state_out[s]);
    if (res !== exp_ct[m]) begin
      errors++;
      $display("ERROR mode %0d got %h exp %h", m, res, exp_ct[m]);
    end
    @(posedge clk);
    @(negedge clk);
  endtask

  initial begin
    int c;
    in_valid = SP2V_LOW; out_ready = SP2V_HIGH; crypt = SP2V_LOW; dkg = SP2V_LOW;
    key_len = AES_128;
    for (int s = 0; s < NS; s++) begin prd_state[s] = '0; prd_key[s] = '0; end
    repeat (5) @(negedge clk);
    rst_n = 1;
    repeat (50) @(negedge clk);
    for (int rep = 0; rep < 3; rep++)
      for (int m = 0; m < 3; m++) begin
        run_block(m, c);
        if (rep == 2) lat[m] = c;
      end
    $display("LATENCY SecMasking=%0d AES-128/192/256 = %0d/%0d/%0d cycles (in handshake to out_valid)",
             SecMasking, lat[0], lat[1], lat[2]);
    $display("RESULT errors=%0d %s", errors, errors == 0 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
