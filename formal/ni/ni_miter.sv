// 2-safety miter for interface-timing noninterference.
//
// Two copies of aes_mt_engine share the public inputs (reset, kl_valid,
// rq_valid, rs_ready of every tenant) and have independent secrets (mode, key,
// counter of every tenant). After reset, kl_ready, key_ready, rq_ready and
// rs_valid must be equal in every cycle.
module ni_miter #(
  parameter ARCH = 3,
  parameter NT   = 2,
  parameter ARB  = 0,
  parameter OBS  = NT - 1   // observer tenant for the DATA_ISO property
) (
  input wire              clk,
  input wire              rst,
  input wire [NT-1:0]     kl_valid,
  input wire [NT-1:0]     rq_valid,
  input wire [NT-1:0]     rs_ready,
  input wire [NT*2-1:0]   mode_a,   mode_b,
  input wire [NT*256-1:0] key_a,    key_b,
  input wire [NT*128-1:0] ctr_a,    ctr_b
);
  wire [NT-1:0] klr_a, klr_b, kr_a, kr_b, rqr_a, rqr_b, rsv_a, rsv_b;
  wire [NT*128-1:0] rsd_a, rsd_b;
  wire ksb_a, ksb_b;

  aes_mt_engine #(.ARCH(ARCH), .NT(NT), .ARB(ARB)) a (
    .clk(clk), .rst(rst), .kl_valid(kl_valid), .kl_ready(klr_a),
    .kl_mode(mode_a), .kl_key(key_a), .key_ready(kr_a),
    .rq_valid(rq_valid), .rq_ready(rqr_a), .rq_ctr(ctr_a),
    .rs_valid(rsv_a), .rs_ready(rs_ready), .rs_data(rsd_a), .ks_busy(ksb_a));

  aes_mt_engine #(.ARCH(ARCH), .NT(NT), .ARB(ARB)) b (
    .clk(clk), .rst(rst), .kl_valid(kl_valid), .kl_ready(klr_b),
    .kl_mode(mode_b), .kl_key(key_b), .key_ready(kr_b),
    .rq_valid(rq_valid), .rq_ready(rqr_b), .rq_ctr(ctr_b),
    .rs_valid(rsv_b), .rs_ready(rs_ready), .rs_data(rsd_b), .ks_busy(ksb_b));

`ifdef FORMAL
  reg init = 1'b1;
  always @(posedge clk) init <= 1'b0;
  always @(*) if (init) assume (rst);

`ifdef SERIAL_KEYS
  // Environment restriction: a key load is requested only while no key
  // expansion (including its padded deadline) is in flight. Isolates the
  // round-unit channel from the key-expander channel.
  always @(*) if (!init && ksb_a) assume (kl_valid == 0);
`endif

`ifdef COVER_LONG
  // Reachability witness: each tenant loads a key and retires a block.
  reg [NT-1:0] seen_rs = 0;
  always @(posedge clk) if (!rst) seen_rs <= seen_rs | (rsv_a & rs_ready);
  // Each tenant can load a key and retire a block, and one trace runs
  // different key lengths in the two copies.
  always @(*) if (!init) cover (seen_rs[0]);
  always @(*) if (!init) cover (seen_rs[NT-1]);
  always @(*) if (!init) cover (seen_rs[0] && mode_a[1:0] == 2'd0 && mode_b[1:0] == 2'd2);
`endif

`ifdef DATA_ISO
  // Data isolation: the observer's own secrets are equal in both copies and
  // all other secrets are independent. The observer's results must be equal.
  always @(*) begin
    assume (mode_a[OBS*2 +: 2]     == mode_b[OBS*2 +: 2]);
    assume (key_a[OBS*256 +: 256]  == key_b[OBS*256 +: 256]);
    assume (ctr_a[OBS*128 +: 128]  == ctr_b[OBS*128 +: 128]);
  end
  always @(*) if (!init && rsv_a[OBS])
    assert (rsd_a[OBS*128 +: 128] == rsd_b[OBS*128 +: 128]);
`endif

`ifndef COVER_LONG
  always @(*) if (!init) begin
    assert (klr_a == klr_b);
    assert (kr_a  == kr_b);
    assert (rqr_a == rqr_b);
    assert (rsv_a == rsv_b);
  end
`endif
`endif
endmodule
