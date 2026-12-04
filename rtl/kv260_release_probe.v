// Autonomous on-board experiment for observing shared-resource release times.
// Two copies (VAR and HOLD) are intended to run side-by-side.  For each AES
// key length, tenant 1 queues behind tenant 0 first at the key expander and
// then at the round core.  The measured grant-to-grant intervals are retained
// for readout through a VIO core.
module kv260_release_experiment #(
  parameter ARCH = 0
) (
  input  wire        clk,
  input  wire        rst,
  output reg         done,
  output reg [47:0]  key_gaps,
  output reg [47:0]  core_gaps,
  output reg [2:0]   pass
);
  localparam S_RESET = 0, S_KEYS = 1, S_KEYWAIT = 2, S_REQ = 3,
             S_COREWAIT = 4, S_DRAIN = 5, S_NEXT = 6, S_DONE = 7;
  reg [3:0] state;
  reg [1:0] mode;
  reg [15:0] timer;
  reg local_rst;
  reg [1:0] kl_valid, rq_valid;
  wire [1:0] kl_ready, rq_ready, key_ready, rs_valid;
  wire [255:0] rs_data;
  wire ks_busy;
  wire [3:0] modes = {2'd2, mode}; // tenant 1 is always AES-256
  wire [511:0] keys = {256'h603deb1015ca71be2b73aef0857d7781_1f352c073b6108d72d9810a30914dff4,
                       256'h000102030405060708090a0b0c0d0e0f_101112131415161718191a1b1c1d1e1f};
  wire [255:0] ctrs = {128'hf0f1f2f3f4f5f6f7f8f9fafbfcfdfeff,
                       128'h00112233445566778899aabbccddeeff};

  aes_mt_engine #(.ARCH(ARCH), .NT(2)) dut (
    .clk(clk), .rst(local_rst), .kl_valid(kl_valid), .kl_ready(kl_ready),
    .kl_mode(modes), .kl_key(keys), .key_ready(key_ready),
    .rq_valid(rq_valid), .rq_ready(rq_ready), .rq_ctr(ctrs),
    .rs_valid(rs_valid), .rs_ready(2'b11), .rs_data(rs_data), .ks_busy(ks_busy));

  task save_key_gap;
    input [15:0] value;
    begin
      case (mode)
        0: key_gaps[15:0]  <= value;
        1: key_gaps[31:16] <= value;
        default: key_gaps[47:32] <= value;
      endcase
    end
  endtask
  task save_core_gap;
    input [15:0] value;
    begin
      case (mode)
        0: core_gaps[15:0]  <= value;
        1: core_gaps[31:16] <= value;
        default: core_gaps[47:32] <= value;
      endcase
    end
  endtask

  always @(posedge clk) begin
    if (rst) begin
      state <= S_RESET; mode <= 0; timer <= 0; local_rst <= 1;
      kl_valid <= 0; rq_valid <= 0; done <= 0;
      key_gaps <= 0; core_gaps <= 0; pass <= 0;
    end else begin
      case (state)
        S_RESET: begin
          local_rst <= 0; kl_valid <= 2'b11; timer <= 0; state <= S_KEYS;
        end
        S_KEYS: if (kl_ready[0]) begin
          kl_valid[0] <= 0; timer <= 0; state <= S_KEYWAIT;
        end
        S_KEYWAIT: begin
          timer <= timer + 1;
          if (kl_ready[1]) begin
            kl_valid[1] <= 0; save_key_gap(timer + 1); state <= S_REQ;
          end
        end
        S_REQ: if (&key_ready) begin
          rq_valid <= 2'b11; timer <= 0; state <= S_COREWAIT;
        end
        S_COREWAIT: begin
          if (rq_ready[0]) begin rq_valid[0] <= 0; timer <= 0; state <= S_DRAIN; end
        end
        S_DRAIN: begin
          timer <= timer + 1;
          if (rq_ready[1]) begin
            rq_valid[1] <= 0; save_core_gap(timer + 1); state <= S_NEXT;
          end
        end
        // Tenant 0 completes before tenant 1 and rs_ready is permanently high,
        // so its valid pulse is intentionally gone by this point.  Tenant 1's
        // completion proves both queued blocks drained.
        S_NEXT: if (rs_valid[1]) begin
          pass[mode] <= 1'b1;
          if (mode == 2) begin done <= 1; state <= S_DONE; end
          else begin mode <= mode + 1; local_rst <= 1; state <= S_RESET; end
        end
        S_DONE: done <= 1;
      endcase
    end
  end
endmodule

module kv260_release_probe (
  input wire clk,
  input wire resetn,
  output wire [223:0] probe_out
);
  wire done_var, done_hold;
  wire [47:0] key_var, key_hold, core_var, core_hold;
  wire [2:0] pass_var, pass_hold;
  kv260_release_experiment #(.ARCH(0)) u_var (
    .clk(clk), .rst(!resetn), .done(done_var), .key_gaps(key_var),
    .core_gaps(core_var), .pass(pass_var));
  kv260_release_experiment #(.ARCH(3)) u_hold (
    .clk(clk), .rst(!resetn), .done(done_hold), .key_gaps(key_hold),
    .core_gaps(core_hold), .pass(pass_hold));
  assign probe_out = {24'd0, pass_hold, pass_var, done_hold, done_var,
                      core_hold, core_var, key_hold, key_var};
endmodule
