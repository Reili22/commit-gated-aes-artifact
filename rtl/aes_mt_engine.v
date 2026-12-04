// Multi-tenant folded AES-128/192/256 keystream engine.
//
// One 128-bit round unit and one word-serial key expander are time-shared by
// NT tenants. Each tenant loads a mode and key, then issues counter blocks and
// receives keystream blocks. ARCH selects the retirement controller:
//
//   0 VAR   : variable work. Round unit retires after Nr rounds; the key
//             expander after 4(Nr+1) words.
//   1 DLYWC : work-conserving delayed release. Both shared resources are freed
//             at functional completion, but tenant-visible completion
//             (rs_valid, key_ready) is padded to the common horizon by
//             per-tenant timers.
//   2 CAP   : fixed work with result capture. 14 round iterations; the round-Nr
//             state is copied into a capture register.
//   3 HOLD  : commit-gated fixed work (proposed). 14 round iterations with the
//             state write enabled only while j <= Nr; 60 key-expansion steps
//             with round-key writes enabled only for words < 4(Nr+1).
//   4 DLYHD : deadline-held delayed release. Variable-work core and expander
//             plus result buffer and cycle-counter deadline (as DLYWC), but
//             each shared resource stays reserved until its deadline.
//
// ARB selects the arbitration policy of BOTH shared resources:
//   0 RR     : round robin, work conserving (default).
//   1 FP     : fixed priority, lowest tenant index first, work conserving.
//   2 TDM-WC : time-division slots (14 cycles for the round unit, 61 for the
//              key expander); the slot owner has priority and idle slots are
//              reclaimed by the other tenants, so the policy is work conserving.
//   3 TDM    : strict TDM; a resource is granted only at the start of a slot
//              and only to its owner (not work conserving).
// The slot counters depend only on the cycles elapsed since reset (public).
//
// Tenant-visible events: kl_ready, key_ready, rq_ready, rs_valid.
// Mode encoding: 0 = AES-128, 1 = AES-192, 2/3 = AES-256.
module aes_mt_engine #(
  parameter ARCH = 3,
  parameter NT   = 2,
  parameter ARB  = 0
) (
  input  wire              clk,
  input  wire              rst,
  input  wire [NT-1:0]     kl_valid,
  output wire [NT-1:0]     kl_ready,
  input  wire [NT*2-1:0]   kl_mode,
  input  wire [NT*256-1:0] kl_key,
  output reg  [NT-1:0]     key_ready,
  input  wire [NT-1:0]     rq_valid,
  output wire [NT-1:0]     rq_ready,
  input  wire [NT*128-1:0] rq_ctr,
  output reg  [NT-1:0]     rs_valid,
  input  wire [NT-1:0]     rs_ready,
  output reg  [NT*128-1:0] rs_data,
  // Key-expander occupancy, exported only so that a formal environment can
  // restrict key loads to non-overlapping epochs (see formal/ni).
  output wire              ks_busy
);
  localparam H  = 14;          // public round horizon
  localparam KW = 60;          // public key-expansion horizon (words)
  localparam TW = (NT > 1) ? $clog2(NT) : 1;
  localparam FIXED_CORE = (ARCH == 2) || (ARCH == 3);
  localparam EARLY_FREE = (ARCH == 0) || (ARCH == 1) || (ARCH == 4);
  localparam DLY = (ARCH == 1) || (ARCH == 4);          // deadline timers


  // ---------------------------------------------------------------- tenants
  reg [3:0]   nr_t   [0:NT-1];
  reg [127:0] rk0_t  [0:NT-1];
  reg [NT-1:0] tbusy;              // block granted, not yet retired
  // DLYWC bookkeeping
  reg [3:0]   ttimer [0:NT-1];
  reg [NT-1:0] pend_valid;
  reg [127:0] pend_data [0:NT-1];
  reg [NT-1:0] kpend;
  reg [5:0]   ktimer [0:NT-1];

  // ------------------------------------------------------ round-key storage
  // Word i of tenant t lives in bank (i mod 4) at address t*16 + i/4.
  reg [31:0] rkb0 [0:NT*16-1];
  reg [31:0] rkb1 [0:NT*16-1];
  reg [31:0] rkb2 [0:NT*16-1];
  reg [31:0] rkb3 [0:NT*16-1];

  // ------------------------------------------------------------ round core
  reg          core_busy;
  reg [TW-1:0] core_t;
  reg [3:0]    j, cnr;
  reg [127:0]  state, cap;

  wire [TW+3:0] rd_addr = {core_t, j};
  wire [127:0]  rk_j = {rkb0[rd_addr], rkb1[rd_addr], rkb2[rd_addr], rkb3[rd_addr]};
  wire [127:0]  cand;
  aes_round u_round (.s(state), .rk(rk_j), .final_rnd(j == cnr), .y(cand));

  wire core_last = FIXED_CORE ? (j == H) : (j == cnr);
  wire [127:0] hold_next = (j <= cnr) ? cand : state;
  wire [127:0] result = (ARCH == 3) ? hold_next :
                        (ARCH == 2) ? ((j == cnr) ? cand : cap) : cand;

  wire core_slot_free = !rs_valid[core_t] || rs_ready[core_t];
  // DLYWC writes into its pending buffer, which is always free for the
  // tenant owning the core; the other controllers retire into rs_data.
  wire advance  = DLY ? 1'b1 : !(core_busy && core_last && !core_slot_free);
  wire core_fin = core_busy && core_last && advance;
  wire core_can0 = !core_busy || core_fin;

  // Tenant retirement events (completion becomes tenant-visible next cycle).
  reg [NT-1:0] tret;
  always @(*) begin : c_tret
    integer t;
    for (t = 0; t < NT; t = t + 1) begin
      if (DLY)
        tret[t] = tbusy[t] && (ttimer[t] == H) &&
                  (pend_valid[t] || (core_fin && core_t == t)) &&
                  (!rs_valid[t] || rs_ready[t]);
      else
        tret[t] = core_fin && (core_t == t);
    end
  end

  // Public TDM slot counters (used only by ARB 2/3).
  localparam SC = H;           // round-unit slot: one fixed-work block
  localparam SK = KW + 1;      // key-expander slot: one 60-word expansion
  reg [3:0]    tc_core;
  reg [5:0]    tc_key;
  reg [TW-1:0] own_core, own_key;
  always @(posedge clk) begin
    if (rst || ARB < 2) begin
      tc_core <= 4'd0; tc_key <= 6'd0;
      own_core <= {TW{1'b0}}; own_key <= {TW{1'b0}};
    end else begin
      if (tc_core == SC - 1) begin
        tc_core <= 4'd0;
        own_core <= (own_core == NT - 1) ? {TW{1'b0}} : own_core + 1'b1;
      end else tc_core <= tc_core + 4'd1;
      if (tc_key == SK - 1) begin
        tc_key <= 6'd0;
        own_key <= (own_key == NT - 1) ? {TW{1'b0}} : own_key + 1'b1;
      end else tc_key <= tc_key + 6'd1;
    end
  end

  // Grant of the round unit (policy selected by ARB).
  reg [TW-1:0] rr;
  reg [NT-1:0] elig;
  reg          g_any;
  reg [TW-1:0] g_t;
  always @(*) begin : c_grant
    integer t, k, idx;
    for (t = 0; t < NT; t = t + 1)
      elig[t] = rq_valid[t] && key_ready[t] && !kl_valid[t] &&
                (!tbusy[t] || tret[t]);
    g_any = 1'b0;
    g_t   = {TW{1'b0}};
    for (k = NT - 1; k >= 0; k = k - 1) begin
      idx = (ARB == 1) ? k : (ARB >= 2) ? (own_core + k) % NT : (rr + k) % NT;
      if (elig[idx] && (ARB != 3 || (k == 0 && tc_core == 4'd0))) begin
        g_any = 1'b1;
        g_t   = idx[TW-1:0];
      end
    end
  end
  // DLYHD keeps the round unit reserved until the owning tenant's deadline.
  wire core_can = (ARCH == 4) ? (core_can0 && (!(|tbusy) || (|tret))) : core_can0;
  wire grant = core_can && g_any;
  genvar gt;
  generate
    for (gt = 0; gt < NT; gt = gt + 1) begin : g_rq
      assign rq_ready[gt] = grant && (g_t == gt);
    end
  endgenerate

  // ----------------------------------------------------------- key expander
  reg          exp_busy;
  reg [TW-1:0] exp_t;
  reg [5:0]    ei;
  reg [3:0]    enr;
  reg [3:0]    enk;
  reg [2:0]    kcnt;
  reg [7:0]    rcon;
  reg [255:0]  kreg;
  reg [31:0]   win [0:7];            // win[k] = w[ei-1-k]

  wire [31:0] w1   = win[0];
  wire [31:0] wnk  = (enk == 4) ? win[3] : (enk == 6) ? win[5] : win[7];
  wire [31:0] sin  = (kcnt == 0) ? {w1[23:0], w1[31:24]} : w1;
  wire [31:0] sout;
  aes_sbox u_ks0 (.a(sin[31:24]), .y(sout[31:24]));
  aes_sbox u_ks1 (.a(sin[23:16]), .y(sout[23:16]));
  aes_sbox u_ks2 (.a(sin[15:8]),  .y(sout[15:8]));
  aes_sbox u_ks3 (.a(sin[7:0]),   .y(sout[7:0]));
  wire [31:0] temp = (kcnt == 0) ? (sout ^ {rcon, 24'h0}) :
                     (enk == 8 && kcnt == 4) ? sout : w1;
  wire [31:0] wnew = ({2'b0, ei} < {2'b0, enk}) ? kreg[255:224] : (wnk ^ temp);
  wire [7:0]  nwords = {enr, 2'b00} + 8'd4;              // 4(Nr+1)
  wire        kw_en  = exp_busy && ({2'b0, ei} < nwords);
  wire        exp_last = EARLY_FREE ? ({2'b0, ei} == nwords - 8'd1) : (ei == KW - 1);
  wire [TW+3:0] kw_addr = {exp_t, ei[5:2]};

  always @(posedge clk) begin
    if (kw_en && ei[1:0] == 2'd0) rkb0[kw_addr] <= wnew;
    if (kw_en && ei[1:0] == 2'd1) rkb1[kw_addr] <= wnew;
    if (kw_en && ei[1:0] == 2'd2) rkb2[kw_addr] <= wnew;
    if (kw_en && ei[1:0] == 2'd3) rkb3[kw_addr] <= wnew;
  end

`ifdef FORMAL_ZINIT
  // Formal-only: configuration-time zero initialization of the round-key
  // LUTRAM and the datapath registers, as provided by FPGA configuration.
  integer zi;
  initial begin
    for (zi = 0; zi < NT*16; zi = zi + 1) begin
      rkb0[zi] = 32'd0; rkb1[zi] = 32'd0; rkb2[zi] = 32'd0; rkb3[zi] = 32'd0;
    end
    for (zi = 0; zi < NT; zi = zi + 1) begin
      rk0_t[zi] = 128'd0; pend_data[zi] = 128'd0;
    end
    for (zi = 0; zi < 8; zi = zi + 1) win[zi] = 32'd0;
    state = 128'd0; cap = 128'd0; kreg = 256'd0; rs_data = {NT*128{1'b0}};
  end
`endif

  // Round-robin acceptance of key loads.
  reg [TW-1:0] krr;
  reg [NT-1:0] kel;
  reg          ka_any;
  reg [TW-1:0] ka_t;
  always @(*) begin : c_kgrant
    integer t, k, idx;
    for (t = 0; t < NT; t = t + 1)
      kel[t] = kl_valid[t] && !tbusy[t] && !kpend[t] &&
               !(exp_busy && exp_t == t);
    ka_any = 1'b0;
    ka_t   = {TW{1'b0}};
    for (k = NT - 1; k >= 0; k = k - 1) begin
      idx = (ARB == 1) ? k : (ARB >= 2) ? (own_key + k) % NT : (krr + k) % NT;
      if (kel[idx] && (ARB != 3 || (k == 0 && tc_key == 6'd0))) begin
        ka_any = 1'b1;
        ka_t   = idx[TW-1:0];
      end
    end
  end
  assign ks_busy = exp_busy || (|kpend);
  wire kaccept = !exp_busy && !((ARCH == 4) && (|kpend)) && ka_any;
  generate
    for (gt = 0; gt < NT; gt = gt + 1) begin : g_kl
      assign kl_ready[gt] = kaccept && (ka_t == gt);
    end
  endgenerate

  function [3:0] mode_nr;
    input [1:0] m;
    mode_nr = (m == 2'd0) ? 4'd10 : (m == 2'd1) ? 4'd12 : 4'd14;
  endfunction

  // ------------------------------------------------------------ sequential
  always @(posedge clk) begin : s_main
    integer t;
    if (rst) begin
      core_busy <= 1'b0;
      core_t <= {TW{1'b0}};
      j <= 4'd0; cnr <= 4'd14;
      rr <= {TW{1'b0}};
      krr <= {TW{1'b0}};
      exp_busy <= 1'b0;
      exp_t <= {TW{1'b0}};
      ei <= 6'd0; enr <= 4'd14; enk <= 4'd8; kcnt <= 3'd0; rcon <= 8'h01;
      tbusy <= {NT{1'b0}};
      pend_valid <= {NT{1'b0}};
      kpend <= {NT{1'b0}};
      key_ready <= {NT{1'b0}};
      rs_valid <= {NT{1'b0}};
      for (t = 0; t < NT; t = t + 1) begin
        ttimer[t] <= 4'd0;
        ktimer[t] <= 6'd0;
        nr_t[t] <= 4'd14;
      end
    end else begin
      // ---- response slots: pop, then retire
      for (t = 0; t < NT; t = t + 1)
        if (rs_valid[t] && rs_ready[t]) rs_valid[t] <= 1'b0;

      if (DLY) begin
        for (t = 0; t < NT; t = t + 1) begin
          if (tret[t]) begin
            rs_valid[t] <= 1'b1;
            rs_data[t*128 +: 128] <= pend_valid[t] ? pend_data[t] : cand;
            pend_valid[t] <= 1'b0;
            tbusy[t] <= 1'b0;
          end else if (core_fin && core_t == t) begin
            pend_valid[t] <= 1'b1;
            pend_data[t]  <= cand;
          end
          if (tbusy[t] && ttimer[t] != H) ttimer[t] <= ttimer[t] + 4'd1;
        end
      end else if (core_fin) begin
        rs_valid[core_t] <= 1'b1;
        rs_data[core_t*128 +: 128] <= result;
        tbusy[core_t] <= 1'b0;
      end

      // ---- round core
      if (grant) begin
        core_busy <= 1'b1;
        core_t <= g_t;
        j <= 4'd1;
        cnr <= nr_t[g_t];
        state <= rq_ctr[g_t*128 +: 128] ^ rk0_t[g_t];
        tbusy[g_t] <= 1'b1;
        ttimer[g_t] <= 4'd1;
        rr <= (g_t == NT - 1) ? {TW{1'b0}} : g_t + 1'b1;
      end else if (core_fin) begin
        core_busy <= 1'b0;
      end else if (core_busy && advance) begin
        j <= j + 4'd1;
        // HOLD: the commit gate is a clock enable on the state register.
        if (ARCH != 3 || j <= cnr)
          state <= cand;
        if (ARCH == 2 && j == cnr) cap <= cand;
      end
      // With FIXED_CORE and Nr = 14, the capture happens on the final cycle
      // and is consumed directly through `result`.

      // ---- key expander
      if (kaccept) begin
        exp_busy <= 1'b1;
        exp_t <= ka_t;
        ei <= 6'd0;
        enr <= mode_nr(kl_mode[ka_t*2 +: 2]);
        enk <= mode_nr(kl_mode[ka_t*2 +: 2]) - 4'd6;
        kcnt <= 3'd0;
        rcon <= 8'h01;
        kreg <= kl_key[ka_t*256 +: 256];
        nr_t[ka_t] <= mode_nr(kl_mode[ka_t*2 +: 2]);
        rk0_t[ka_t] <= kl_key[ka_t*256 + 128 +: 128];
        key_ready[ka_t] <= 1'b0;
        krr <= (ka_t == NT - 1) ? {TW{1'b0}} : ka_t + 1'b1;
        if (DLY) begin
          kpend[ka_t] <= 1'b1;
          ktimer[ka_t] <= 6'd0;
        end
      end else if (exp_busy) begin
        ei <= ei + 6'd1;
        kreg <= {kreg[223:0], 32'h0};
        win[0] <= wnew;
        win[1] <= win[0]; win[2] <= win[1]; win[3] <= win[2];
        win[4] <= win[3]; win[5] <= win[4]; win[6] <= win[5]; win[7] <= win[6];
        if ({1'b0, kcnt} == enk - 4'd1) kcnt <= 3'd0; else kcnt <= kcnt + 3'd1;
        if ({2'b0, ei} >= {2'b0, enk} && kcnt == 3'd0)
          rcon <= {rcon[6:0], 1'b0} ^ (rcon[7] ? 8'h1b : 8'h00);
        if (exp_last) begin
          exp_busy <= 1'b0;
          if (!DLY) key_ready[exp_t] <= 1'b1;
        end
      end

      if (DLY) begin
        for (t = 0; t < NT; t = t + 1)
          if (kpend[t] && !(kaccept && ka_t == t)) begin
            if (ktimer[t] == KW - 1) begin
              kpend[t] <= 1'b0;
              key_ready[t] <= 1'b1;
            end else begin
              ktimer[t] <= ktimer[t] + 6'd1;
            end
          end
      end
    end
  end
endmodule
