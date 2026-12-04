// AXI4-Lite front end for a PS-timed, two-tenant contention experiment.
// Tenant 0 is the victim; tenant 1 is a fixed AES-256 attacker queued behind
// it. Completion means that the attacker's own request retired. No PL cycle
// counter is exposed.
// 0x00: bit0 start, bits2:1 victim mode, bit3 controller (0 VAR, 1 HOLD)
// 0x04: bit0 busy, bit1 attacker done; 0x08: attacker-result checksum.
module kv260_ps_aes_axi (
  input wire s_axi_aclk, input wire s_axi_aresetn,
  input wire [5:0] s_axi_awaddr, input wire s_axi_awvalid,
  output reg s_axi_awready, input wire [31:0] s_axi_wdata,
  input wire [3:0] s_axi_wstrb, input wire s_axi_wvalid,
  output reg s_axi_wready, output reg [1:0] s_axi_bresp,
  output reg s_axi_bvalid, input wire s_axi_bready,
  input wire [5:0] s_axi_araddr, input wire s_axi_arvalid,
  output reg s_axi_arready, output reg [31:0] s_axi_rdata,
  output reg [1:0] s_axi_rresp, output reg s_axi_rvalid,
  input wire s_axi_rready
);
  localparam IDLE=0, VLOAD=1, ALOAD=2, KEYWAIT=3,
             VREQ=4, AREQ=5, RESULT=6;
  reg [2:0] state;
  reg [1:0] victim_mode;
  reg use_hold;
  reg [1:0] kl_valid, rq_valid;
  reg done;
  reg [31:0] checksum;

  wire [3:0] modes = {2'd2, victim_mode};
  wire [511:0] keys = {
    256'h603deb1015ca71be2b73aef0857d7781_1f352c073b6108d72d9810a30914dff4,
    256'h000102030405060708090a0b0c0d0e0f_101112131415161718191a1b1c1d1e1f};
  wire [255:0] ctrs = {
    128'hf0f1f2f3f4f5f6f7f8f9fafbfcfdfeff,
    128'h00112233445566778899aabbccddeeff};

  wire [1:0] kl_ready_var, key_ready_var, rq_ready_var, rs_valid_var;
  wire [255:0] rs_data_var;
  wire [1:0] kl_ready_hold, key_ready_hold, rq_ready_hold, rs_valid_hold;
  wire [255:0] rs_data_hold;

  aes_mt_engine #(.ARCH(0),.NT(2)) u_var (
    .clk(s_axi_aclk), .rst(!s_axi_aresetn),
    .kl_valid(use_hold ? 2'b00 : kl_valid), .kl_ready(kl_ready_var),
    .kl_mode(modes), .kl_key(keys), .key_ready(key_ready_var),
    .rq_valid(use_hold ? 2'b00 : rq_valid), .rq_ready(rq_ready_var),
    .rq_ctr(ctrs), .rs_valid(rs_valid_var), .rs_ready(2'b11),
    .rs_data(rs_data_var), .ks_busy());
  aes_mt_engine #(.ARCH(3),.NT(2)) u_hold (
    .clk(s_axi_aclk), .rst(!s_axi_aresetn),
    .kl_valid(use_hold ? kl_valid : 2'b00), .kl_ready(kl_ready_hold),
    .kl_mode(modes), .kl_key(keys), .key_ready(key_ready_hold),
    .rq_valid(use_hold ? rq_valid : 2'b00), .rq_ready(rq_ready_hold),
    .rq_ctr(ctrs), .rs_valid(rs_valid_hold), .rs_ready(2'b11),
    .rs_data(rs_data_hold), .ks_busy());

  wire [1:0] kl_ready  = use_hold ? kl_ready_hold  : kl_ready_var;
  wire [1:0] key_ready = use_hold ? key_ready_hold : key_ready_var;
  wire [1:0] rq_ready  = use_hold ? rq_ready_hold  : rq_ready_var;
  wire [1:0] rs_valid  = use_hold ? rs_valid_hold  : rs_valid_var;
  wire [255:0] rs_data = use_hold ? rs_data_hold   : rs_data_var;

  wire wr = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
  wire start = wr && (s_axi_awaddr[5:2] == 0) &&
               s_axi_wstrb[0] && s_axi_wdata[0];

  always @(posedge s_axi_aclk) begin
    if (!s_axi_aresetn) begin
      s_axi_awready<=0; s_axi_wready<=0; s_axi_bvalid<=0; s_axi_bresp<=0;
      s_axi_arready<=0; s_axi_rvalid<=0; s_axi_rresp<=0; s_axi_rdata<=0;
      state<=IDLE; victim_mode<=0; use_hold<=0; kl_valid<=0; rq_valid<=0;
      done<=0; checksum<=0;
    end else begin
      s_axi_awready <= wr; s_axi_wready <= wr;
      if (wr) begin s_axi_bvalid<=1; s_axi_bresp<=0; end
      else if (s_axi_bvalid && s_axi_bready) s_axi_bvalid<=0;
      s_axi_arready <= s_axi_arvalid && !s_axi_rvalid;
      if (s_axi_arvalid && !s_axi_rvalid) begin
        s_axi_rvalid<=1; s_axi_rresp<=0;
        case (s_axi_araddr[5:2])
          1: s_axi_rdata <= {30'd0,done,(state!=IDLE)};
          2: s_axi_rdata <= checksum;
          default: s_axi_rdata <= {28'd0,use_hold,victim_mode,1'b0};
        endcase
      end else if (s_axi_rvalid && s_axi_rready) s_axi_rvalid<=0;

      if (start && state==IDLE) begin
        victim_mode<=s_axi_wdata[2:1]; use_hold<=s_axi_wdata[3];
        done<=0; kl_valid<=2'b01; rq_valid<=2'b00; state<=VLOAD;
      end
      case (state)
        VLOAD: if (kl_ready[0]) begin kl_valid<=2'b10; state<=ALOAD; end
        ALOAD: if (kl_ready[1]) begin kl_valid<=2'b00; state<=KEYWAIT; end
        KEYWAIT: if (&key_ready) begin rq_valid<=2'b01; state<=VREQ; end
        VREQ: if (rq_ready[0]) begin rq_valid<=2'b10; state<=AREQ; end
        AREQ: if (rq_ready[1]) begin rq_valid<=2'b00; state<=RESULT; end
        RESULT: if (rs_valid[1]) begin
          checksum<=rs_data[159:128]^rs_data[191:160]^
                    rs_data[223:192]^rs_data[255:224];
          done<=1; state<=IDLE;
        end
      endcase
    end
  end
endmodule
