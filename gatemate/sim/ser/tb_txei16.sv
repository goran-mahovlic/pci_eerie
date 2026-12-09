// SPDX-License-Identifier: CERN-OHL-P-2.0
// TASK-6395: does the EIOS reach the line before the TX goes electrically idle? W16 (eerie_ccs_phy16, 128 bits,
// PCLK = PLL / 2), also across a Rate change: cycle 0 at 2.5 GT/s asks for 5.0 GT/s together with TxElecIdle (the
// worst a MAC may do), cycle 1 runs at 5.0 GT/s and asks for 2.5 back, cycle 2 at 2.5 GT/s.
// eerie_ccs_phy16 on openSERDES_BFM (CDR FAST); the testbench decodes the TX pins itself (the PHY's own
// RX is not used: a receiver drops its last words when the line idles, so it cannot tell what was sent).
// Per cycle: COM words (COM + 7 data symbols, x2), 3 marker data words (48 D), the EIOS word (COM IDL IDL IDL x4,
// the last word before TxElecIdle, as the W16 TX gives it), then TxElecIdle for IDLE_W words.
// Line decoder: every change of (P, N) closes a run of round(dt / UI) bits of the old P (only while P != N);
// 10-bit symbols aligned on K28.5, classed C (K28.5), I (K28.3) or D (anything else).
// Per cycle: tail = D symbols after the last "C + 7 D" word, eios = "CIIICIII" seen.
// The SerDes idles its pins at once, a word reaches them ~4.5 PCLK after it was given (openCologne-PCIE
// 0919ae0): with TXEI_DLY = 0 the EIOS (and the words before it) never reach the line.
// Output "TXEI_DLY=<n> cycles=<n> eios_full=<n> m3_full=<n> idl_syms=<n>", then RESULT PASS / FAIL:
// PASS = every cycle has the whole EIOS and all 3 marker words (tail = 48 D after the last C+7D) on the line, and out of idle
// the line carries less than a word (head_max < 8 symbols) before the first word given.
`timescale 1ns / 1ps
`ifndef TXEI_DLY
`define TXEI_DLY 0
`endif
module tb16;
    localparam int CYCLES = 3, COM_W = 1500, IDLE_W = 300;
    real ui = 0.4;                                  // ns: 2.5 Gb/s, 0.2 at 5.0 (set while the line is idle)
    localparam logic [7:0] COM = 8'hBC, IDL = 8'h7C;
    logic rst_n = 1'b0, clk_ref = 1'b0, clk_cfg = 1'b0, rate = 1'b0;
    always #5 clk_ref = ~clk_ref;                  // 100 MHz
    always #20 clk_cfg = ~clk_cfg;                 // 25 MHz
    wire txp, txn, pclk, phy_rdy;
    logic [127:0] txdata = '0; logic [15:0] txdatak = '0; logic txei = 1'b1;
    wire [127:0] rxdata; wire [15:0] rxdatak; wire rxvalid, rxei, phystatus; wire [2:0] rxstatus; wire [7:0] dbg;
    eerie_ccs_phy16 #(.TXEI_DLY(`TXEI_DLY)) dut (
        .rst_n(rst_n), .clk_ref(clk_ref), .clk_cfg(clk_cfg), .rate(rate), .ser_rxp(1'b0), .ser_rxn(1'b0), .ser_txp(txp), .ser_txn(txn),
        .pclk(pclk), .phy_rdy(phy_rdy),
        .txdata(txdata), .txdatak(txdatak), .txelecidle(txei), .txcompliance(1'b0), .powerdown(2'b00),
        .txdetectrx(1'b0), .rxpolarity(1'b0),
        .rxdata(rxdata), .rxdatak(rxdatak), .rxvalid(rxvalid), .rxelecidle(rxei), .rxstatus(rxstatus),
        .phystatus(phystatus), .dbg(dbg));

    // ---------------- line decoder ----------------
    string     sym = "";                            // symbol classes of the current cycle
    logic [9:0] sh = '0; int nb = 0, ph = -1;      // shift register (newest bit in [9]), bits seen, symbol phase
    int        pre_bits = 0;                        // UI from out of idle to the first COM
    logic      lp = 1'b0, ln = 1'b0; realtime lt = 0;
    function automatic bit is_c(logic [9:0] s); return s == 10'b0101111100 || s == 10'b1010000011; endfunction
    function automatic bit is_i(logic [9:0] s); return s == 10'b1100111100 || s == 10'b0011000011; endfunction
    task automatic bit_in(logic b);
        sh = {b, sh[9:1]}; nb++;                    // first bit on the line = a = sh[0] after 10 bits
        if (ph < 0 && nb >= 10 && is_c(sh)) begin ph = nb % 10; pre_bits = nb - 10; end
        if (ph >= 0 && nb % 10 == ph) sym = {sym, is_c(sh) ? "C" : is_i(sh) ? "I" : "D"};
    endtask
    always @(txp or txn) begin
        realtime t; t = $realtime;
        #(ui / 2);                                   // P and N do not move together: settle half a UI
        if ({txp, txn} != {lp, ln}) begin
            if (lp != ln) begin                      // the line was active: a run of lp bits ends
                int n; n = int'($floor((t - lt) / ui + 0.5));   // (a static initializer would run once)
                for (int i = 0; i < n; i++) bit_in(lp);
            end else begin
                ph = -1; nb = 0;                     // out of idle: align again
            end
            lp = txp; ln = txn; lt = t;
        end
    end
`ifdef TXEI_DUMP
    string bits = ""; int nev = 0;
    always @(txp or txn) begin nev++; if ($realtime > 20000.0 && nev < 68000 && nev > 67970) $display("rt %f P %b N %b lp %b ln %b lt %f nb %0d ph %0d sh %b", $realtime, txp, txn, lp, ln, lt, nb, ph, sh); end
    initial begin #45us; $display("events %0d nb %0d ph %0d sh %b", nev, nb, ph, sh); end
`endif

    task automatic give(logic [127:0] d, logic [15:0] k, logic ei);
        @(posedge pclk); txdata <= d; txdatak <= k; txei <= ei;
    endtask

    int eios_full = 0, m3_full = 0, idl_syms = 0, head_max = 0;   // head_max: cycles 1.. (out of idle)
    initial begin
        #200 rst_n = 1'b1;
        wait (phy_rdy === 1'b1);
        for (int c = 0; c < CYCLES; c++) begin
            int last_w, tail, head; logic [127:0] d; logic [63:0] cw;
            sym = "";
            for (int w = 0; w < COM_W; w++) begin   // COM in symbols 0 and 8, data after
                cw = {8'(w), 8'(w + 1), 8'(w + 2), 8'(w + 3), 8'(w + 4), 8'(w + 5), 8'h4A, COM};
                give({cw, cw}, 16'h0101, 1'b0);
            end
            for (int w = 1; w <= 3; w++) begin
                for (int i = 0; i < 16; i++) d[8*i +: 8] = 8'(8'h40 + 16 * c + 5 * w + i);
                give(d, 16'h0000, 1'b0);
            end
            give({4{IDL, IDL, IDL, COM}}, 16'hFFFF, 1'b0);   // 4 EIOS: the last word
            if (c < 2) rate <= (c == 0);             // with TxElecIdle: 2.5 -> 5.0, then 5.0 -> 2.5
            for (int w = 0; w < IDLE_W; w++) give('0, 16'h0000, 1'b1);
            if (c < 2) begin                         // the rate change done (PhyStatus), still idle
                wait (dut.cur_rate === rate); @(posedge pclk);
                ui = (c == 0) ? 0.2 : 0.4;
                for (int w = 0; w < 50; w++) give('0, 16'h0000, 1'b1);
            end
            last_w = -1;
            for (int i = 0; i + 8 <= sym.len(); i++) if (sym.substr(i, i + 7) == "CDDDDDDD") last_w = i;
            tail = 0;
            if (last_w >= 0) for (int i = last_w + 8; i < sym.len() && sym[i] == "D"; i++) tail++;
            for (int i = 0; i < sym.len(); i++) if (sym[i] == "I") idl_syms++;
            if (tail == 48) m3_full++;
            for (int i = 0; i + 16 <= sym.len(); i++) if (sym.substr(i, i + 15) == "CIIICIIICIIICIII") begin eios_full++; break; end
            head = pre_bits / 10;                    // symbols the line carried out of idle before the first COM
            if (c > 0 && head > head_max) head_max = head;
            $display("[%0t] cycle %0d: symbols %0d head %0d tail D %0d start '%s' end '%s'", $time, c, sym.len(), head, tail,
                     sym.substr(0, 15), sym.len() > 40 ? sym.substr(sym.len() - 40, sym.len() - 1) : sym);
        end
        $display("TXEI_DLY=%0d cycles=%0d eios_full=%0d m3_full=%0d idl_syms=%0d head_max=%0d", `TXEI_DLY, CYCLES, eios_full, m3_full, idl_syms, head_max);
        $display("RESULT %s", (eios_full == CYCLES && m3_full == CYCLES && head_max < 8) ? "PASS" : "FAIL");
        $finish;
    end
    initial begin #20ms; $display("RESULT FAIL timeout"); $finish; end
endmodule
