// One full AES encryption round: SubBytes, ShiftRows, optional MixColumns,
// AddRoundKey. Byte 0 of the state is bits [127:120].
module aes_round (
  input  wire [127:0] s,
  input  wire [127:0] rk,
  input  wire         final_rnd,
  output wire [127:0] y
);
  wire [7:0] b  [0:15];
  wire [7:0] sb [0:15];
  wire [7:0] sh [0:15];
  wire [127:0] shv, mcv;

  function [7:0] xt;
    input [7:0] a;
    xt = {a[6:0], 1'b0} ^ (a[7] ? 8'h1b : 8'h00);
  endfunction

  genvar i, c;
  generate
    for (i = 0; i < 16; i = i + 1) begin : g_sub
      assign b[i] = s[127-8*i -: 8];
      aes_sbox u_sbox (.a(b[i]), .y(sb[i]));
    end
    for (i = 0; i < 16; i = i + 1) begin : g_shift
      assign sh[i] = sb[(i + 4*(i % 4)) % 16];
      assign shv[127-8*i -: 8] = sh[i];
    end
    for (c = 0; c < 4; c = c + 1) begin : g_mix
      wire [7:0] a0 = sh[4*c], a1 = sh[4*c+1], a2 = sh[4*c+2], a3 = sh[4*c+3];
      assign mcv[127-32*c -: 32] = {
        xt(a0) ^ xt(a1) ^ a1 ^ a2 ^ a3,
        a0 ^ xt(a1) ^ xt(a2) ^ a2 ^ a3,
        a0 ^ a1 ^ xt(a2) ^ xt(a3) ^ a3,
        xt(a0) ^ a0 ^ a1 ^ a2 ^ xt(a3)};
    end
  endgenerate

  assign y = (final_rnd ? shv : mcv) ^ rk;
endmodule
