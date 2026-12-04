// Stimulus-driven testbench for aes_mt_engine.
//
// Per tenant t, reads <dir>/stim_t<t>.txt:
//   K <mode> <key256hex>     load key, wait for key_ready
//   B <n> <ctr128hex>        issue n counter blocks ctr, ctr+1, ...
//   W <cycles>               idle
// and checks responses in order against <dir>/exp_t<t>.txt (one hex per line).
// Request-valid and response-ready are randomized with per-tenant percentages
// (+PREQ0=, +PREQ1=, +PRDY0=, +PRDY1=, 100 = always). Every tenant-visible
// handshake event is appended to <dir>/events_arch<ARCH>.csv.
module tb_mt_engine;
  parameter ARCH = 3;
  parameter NT   = 2;
  parameter ARB  = 0;

  reg clk = 0, rst = 1;
  always #2 clk = ~clk;

  reg  [NT-1:0]     kl_valid = 0;
  wire [NT-1:0]     kl_ready;
  reg  [NT*2-1:0]   kl_mode = 0;
  reg  [NT*256-1:0] kl_key = 0;
  wire [NT-1:0]     key_ready;
  reg  [NT-1:0]     rq_valid = 0;
  wire [NT-1:0]     rq_ready;
  reg  [NT*128-1:0] rq_ctr = 0;
  wire [NT-1:0]     rs_valid;
  reg  [NT-1:0]     rs_ready = 0;
  wire [NT*128-1:0] rs_data;

  aes_mt_engine #(.ARCH(ARCH), .NT(NT), .ARB(ARB)) dut (
    .clk(clk), .rst(rst),
    .kl_valid(kl_valid), .kl_ready(kl_ready), .kl_mode(kl_mode), .kl_key(kl_key),
    .key_ready(key_ready),
    .rq_valid(rq_valid), .rq_ready(rq_ready), .rq_ctr(rq_ctr),
    .rs_valid(rs_valid), .rs_ready(rs_ready), .rs_data(rs_data));

  string dir;
  integer preq [0:NT-1];
  integer prdy [0:NT-1];
  integer ev_fd;
  longint cycle = 0;
  integer errors = 0, checked = 0;
  bit     done [0:NT-1];
  reg [127:0] expq [0:NT-1][$];
  reg [NT-1:0] key_ready_q = 0;

  // Randomized response readiness, fixed per cycle.
  always @(posedge clk) begin
    cycle <= cycle + 1;
    for (int t = 0; t < NT; t++)
      rs_ready[t] <= (prdy[t] >= 100) ? 1'b1 : (($urandom % 100) < prdy[t]);
  end

  // Event logging and response checking.
  always @(posedge clk) if (!rst) begin
    key_ready_q <= key_ready;
    for (int t = 0; t < NT; t++) begin
      if (kl_valid[t] && kl_ready[t]) $fdisplay(ev_fd, "%0d,%0d,KL,%0d", cycle, t, kl_mode[t*2 +: 2]);
      if (key_ready[t] && !key_ready_q[t]) $fdisplay(ev_fd, "%0d,%0d,KR,0", cycle, t);
      if (rq_valid[t] && rq_ready[t]) $fdisplay(ev_fd, "%0d,%0d,RQ,0", cycle, t);
      if (rs_valid[t] && rs_ready[t]) begin
        $fdisplay(ev_fd, "%0d,%0d,RS,0", cycle, t);
        if (expq[t].size() == 0) begin
          $display("ERROR t%0d unexpected response %h", t, rs_data[t*128 +: 128]);
          errors++;
        end else begin
          reg [127:0] e;
          e = expq[t].pop_front();
          checked++;
          if (e !== rs_data[t*128 +: 128]) begin
            errors++;
            if (errors < 10)
              $display("ERROR t%0d cycle %0d got %h exp %h", t, cycle, rs_data[t*128 +: 128], e);
          end
        end
      end
    end
  end

  task automatic drive(input int t);
    integer fd, n, r, c, i, m;
    string op;
    reg [255:0] key;
    reg [127:0] ctr;
    fd = $fopen({dir, "/stim_t", $sformatf("%0d", t), ".txt"}, "r");
    if (fd == 0) begin done[t] = 1; return; end
    while (!$feof(fd)) begin
      r = $fscanf(fd, "%s", op);
      if (r != 1) break;
      if (op == "K") begin
        r = $fscanf(fd, "%d %h", m, key);
        @(negedge clk);
        kl_mode[t*2 +: 2] = m;
        kl_key[t*256 +: 256] = key;
        kl_valid[t] = 1;
        do @(posedge clk); while (!kl_ready[t]);
        @(negedge clk); kl_valid[t] = 0;
        do @(posedge clk); while (!key_ready[t]);
      end else if (op == "B") begin
        r = $fscanf(fd, "%d %h", n, ctr);
        for (i = 0; i < n; i++) begin
          @(negedge clk);
          rq_ctr[t*128 +: 128] = ctr + i;
          rq_valid[t] = (preq[t] >= 100) ? 1'b1 : (($urandom % 100) < preq[t]);
          forever begin
            @(posedge clk);
            if (rq_valid[t] && rq_ready[t]) break;
            @(negedge clk);
            if (!rq_valid[t]) rq_valid[t] = (($urandom % 100) < preq[t]);
          end
        end
        @(negedge clk); rq_valid[t] = 0;
      end else if (op == "W") begin
        r = $fscanf(fd, "%d", c);
        repeat (c) @(posedge clk);
      end
    end
    $fclose(fd);
    done[t] = 1;
  endtask

  // Global watchdog (+MAXCYC=, default 3,000,000 cycles).
  initial begin
    longint maxcyc;
    if (!$value$plusargs("MAXCYC=%d", maxcyc)) maxcyc = 3000000;
    wait (cycle > maxcyc);
    $display("ERROR watchdog at cycle %0d; pending t0=%0d t1=%0d", cycle,
             expq[0].size(), (NT > 1) ? expq[NT-1].size() : 0);
    $display("RESULT ARCH=%0d checked=%0d errors=%0d cycles=%0d FAIL", ARCH, checked, errors + 1, cycle);
    $fclose(ev_fd);
    $finish;
  end

  initial begin
    integer fd, r;
    reg [127:0] e;
    if (!$value$plusargs("DIR=%s", dir)) dir = ".";
    for (int t = 0; t < NT; t++) begin
      if (!$value$plusargs($sformatf("PREQ%0d=%%d", t), preq[t])) preq[t] = 100;
      if (!$value$plusargs($sformatf("PRDY%0d=%%d", t), prdy[t])) prdy[t] = 100;
      done[t] = 0;
      fd = $fopen({dir, "/exp_t", $sformatf("%0d", t), ".txt"}, "r");
      if (fd != 0) begin
        while (!$feof(fd)) begin
          r = $fscanf(fd, "%h", e);
          if (r == 1) expq[t].push_back(e);
        end
        $fclose(fd);
      end
    end
    ev_fd = $fopen({dir, "/events_arch", $sformatf("%0d", ARCH), ".csv"}, "w");
    $fdisplay(ev_fd, "cycle,tenant,event,arg");
    repeat (4) @(posedge clk);
    @(negedge clk) rst = 0;
    for (int t = 0; t < NT; t++)
      fork
        automatic int tt = t;
        drive(tt);
      join_none
    for (int t = 0; t < NT; t++) wait (done[t]);
    // Drain outstanding responses.
    fork
      begin
        for (int t = 0; t < NT; t++) wait (expq[t].size() == 0);
      end
      begin
        repeat (200000) @(posedge clk);
        $display("ERROR timeout draining responses");
        errors++;
      end
    join_any
    repeat (20) @(posedge clk);
    $fclose(ev_fd);
    $display("RESULT ARCH=%0d checked=%0d errors=%0d cycles=%0d %s",
             ARCH, checked, errors, cycle, (errors == 0 && checked > 0) ? "PASS" : "FAIL");
    $finish;
  end
endmodule
