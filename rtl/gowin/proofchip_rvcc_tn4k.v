// proofchip_rvcc_tn4k: runs the programs written by rvcc, the Rattle-proven
// compiler of M4 (docs/m4.md), on proofchip_core in a Sipeed Tang Nano 4K, and
// shows the result on the user LED with led_report (lamp test, then steady lit
// = PASS, n pulses = FAIL n).
//
// A batch of rvcc images is packed in ROM, after a table of 5 words per image
// (base, ln << 16 | c, expected a0, halt pc, retired), which the sequencer
// reads while the core is held in reset (see sim/gowin/rvcc/mkbatches.py).
// The sequencer runs each image from reset, unchanged, and checks what
// sim/m4/tb_m4.v checks, with the values of sim/m4/images/expected.txt:
//   1  RESULT (0x10000010) written once, equal to the expected a0
//   2  DONE (0x1000000C) written once, equal to 1
//   3  no store other than full-word RESULT and DONE, no access at or above
//      64 KiB other than those two
//   4  the core halts within MAX_CYCLES
//   5  the last instruction fetched (the EBREAK) is at the expected halt pc
//   6  the number of instructions fetched equals the expected retired count
// The first failing check of the first failing image is the FAIL code.
//
// Image memory as the core sees it (docs/m4.md section 5): words 0 and 1 are
// the prologue, words 256..511 the inputs, words 512.. the code; any other
// word inside the image is 0, and words past it read as a5a5a5a5, as in
// tb_m4.v. Nothing can write the image. Verilog-2005.

`default_nettype none

module proofchip_rvcc_tn4k #(
    parameter         ROM            = "",   // $readmemh, image words of the batch
    parameter integer N_IMAGES       = 1,
    parameter integer ROM_LOG2       = 12,
    parameter integer UNIT_LOG2      = 22,   // LED time unit, 2^22 cycles
    parameter         LED_ACTIVE_LOW = 0,    // confirmed active high on the board
    parameter integer MAX_CYCLES     = 200000
) (
    input  wire CLK,                     // 27 MHz, pin 45
    input  wire KEY1_N,                  // reset key, pin 14
    output wire LED,                     // result, pin 10
    output wire UART_TX,                 // unused here, held idle high
    output reg  LED_PASS = 1'b0,
    output reg  LED_FAIL = 1'b0,
    output reg  LED_RUN  = 1'b1
);
    assign UART_TX = 1'b1;

    // Reset: as proofchip_tangnano4k.
    reg [8:0] por_count = 9'd0;
    wire      por_done  = por_count[8];
    always @(posedge CLK) if (!por_done) por_count <= por_count + 9'd1;
    reg [1:0] key_n_sync = 2'b00;
    always @(posedge CLK) key_n_sync <= {key_n_sync[0], KEY1_N};
    reg rst = 1'b1;
    always @(posedge CLK) rst <= !por_done || !key_n_sync[1];

    reg [31:0] rom [0:(1<<ROM_LOG2)-1];
    initial $readmemh(ROM, rom);

    localparam [2:0] S_LOAD = 3'd0, S_RUN = 3'd1, S_WAIT = 3'd2, S_CHECK = 3'd3, S_END = 3'd4;
    reg [2:0]  state;
    reg [7:0]  idx;
    reg [3:0]  hold;
    reg        core_rst;
    reg [2:0]  code;
    reg        finished;

    reg [15:0] t_base, t_ln, t_c;
    reg [31:0] t_a0, t_pc, t_ret;

    // Bus, as proofchip_soc: one request at a time, answered the next cycle.
    wire        imem_valid, dmem_valid, halted;
    wire [31:0] imem_addr, dmem_addr, dmem_wdata;
    wire [3:0]  dmem_wmask;
    wire [31:0] rdata;
    reg         ack;
    wire        req   = imem_valid || dmem_valid;
    wire        start = req && !ack;
    wire [31:0] addr  = imem_valid ? imem_addr : dmem_addr;
    wire [3:0]  wmask = dmem_valid ? dmem_wmask : 4'b0000;
    wire        imem_ready = ack && imem_valid;
    wire        dmem_ready = ack && dmem_valid;

    always @(posedge CLK) ack <= core_rst ? 1'b0 : start;

    proofchip_core core (
        .clk        (CLK),
        .rst        (core_rst),
        .imem_valid (imem_valid),
        .imem_ready (imem_ready),
        .imem_addr  (imem_addr),
        .imem_rdata (rdata),
        .dmem_valid (dmem_valid),
        .dmem_ready (dmem_ready),
        .dmem_addr  (dmem_addr),
        .dmem_wmask (dmem_wmask),
        .dmem_wdata (dmem_wdata),
        .dmem_rdata (rdata),
        .halted     (halted)
    );

    // Where a word address falls in the image.
    wire [15:0] w       = addr[17:2];
    wire        in64k   = (addr[31:18] == 14'd0);
    wire        in_pro  = (w < 16'd2);
    wire        in_inp  = (w >= 16'd256) && (w < 16'd256 + t_ln);
    wire        in_code = (w >= 16'd512) && (w < 16'd512 + t_c);
    wire        in_img  = (w < 16'd512 + t_c);
    wire [15:0] off     = in_pro ? w :
                          in_inp ? 16'd2 + (w - 16'd256) :
                                   16'd2 + t_ln + (w - 16'd512);
    wire [15:0] rom_a   = t_base + off;
    wire        is_res  = (addr == 32'h10000010);
    wire        is_done = (addr == 32'h1000000C);

    // The one ROM port: the table while loading, the image while running.
    wire        loading = (state == S_LOAD);
    wire [15:0] tab_a   = 16'd5 * idx + hold;
    wire [15:0] rd_a    = loading ? tab_a : rom_a;
    reg [31:0] rom_q;
    reg [1:0]  kind;                     // 0 rom, 1 zero, 2 fill
    // One read port, so that the ROM maps to block RAM.
    always @(posedge CLK)
        if (loading || start) rom_q <= rom[rd_a[ROM_LOG2-1:0]];
    always @(posedge CLK) begin
        if (loading)
            kind <= 2'd0;
        else if (start)
            kind <= (in64k && (in_pro || in_inp || in_code)) ? 2'd0 :
                    (in64k && in_img) ? 2'd1 : 2'd2;
    end
    assign rdata = (kind == 2'd0) ? rom_q : (kind == 2'd1) ? 32'd0 : 32'ha5a5a5a5;

    // What the image did.
    reg [31:0] cycles, fetches, last_fetch, result, done_val;
    reg [1:0]  results, dones;
    reg        bad;

    always @(posedge CLK) begin
        if (rst) begin
            state <= S_LOAD; idx <= 8'd0; hold <= 4'd0; core_rst <= 1'b1;
            code <= 3'd0; finished <= 1'b0;
        end else begin
            case (state)
                S_LOAD: begin
                    core_rst   <= 1'b1;
                    // hold k reads table word k; it arrives at hold k + 1.
                    case (hold)
                        4'd1: t_base <= rom_q[15:0];
                        4'd2: begin t_ln <= rom_q[31:16]; t_c <= rom_q[15:0]; end
                        4'd3: t_a0  <= rom_q;
                        4'd4: t_pc  <= rom_q;
                        4'd5: t_ret <= rom_q;
                        default: ;
                    endcase
                    cycles     <= 32'd0; fetches <= 32'd0; last_fetch <= 32'hffffffff;
                    result     <= 32'd0; done_val <= 32'd0; results <= 2'd0; dones <= 2'd0;
                    bad        <= 1'b0;
                    hold       <= hold + 4'd1;
                    if (hold == 4'd7) begin
                        hold     <= 4'd0;
                        core_rst <= 1'b0;
                        state    <= S_RUN;
                    end
                end
                S_RUN: begin
                    cycles <= cycles + 32'd1;
                    if (start && imem_valid) begin
                        if (!in64k) bad <= 1'b1;
                    end else if (start && dmem_valid) begin
                        if (wmask == 4'b0000) begin
                            if (!in64k) bad <= 1'b1;
                        end else if (is_res && wmask == 4'hf) begin
                            result <= dmem_wdata;
                            if (results != 2'd3) results <= results + 2'd1;
                        end else if (is_done && wmask == 4'hf) begin
                            done_val <= dmem_wdata;
                            if (dones != 2'd3) dones <= dones + 2'd1;
                        end else bad <= 1'b1;
                    end
                    if (imem_valid && imem_ready) begin
                        fetches    <= fetches + 32'd1;
                        last_fetch <= imem_addr;
                    end
                    if (halted) state <= S_WAIT;
                    else if (cycles == MAX_CYCLES) begin
                        code <= 3'd4; state <= S_END;
                    end
                end
                S_WAIT: state <= S_CHECK;
                S_CHECK: begin
                    if (bad)                                      begin code <= 3'd3; state <= S_END; end
                    else if (results != 2'd1 || result != t_a0)   begin code <= 3'd1; state <= S_END; end
                    else if (dones != 2'd1 || done_val != 32'd1)  begin code <= 3'd2; state <= S_END; end
                    else if (last_fetch != t_pc)                  begin code <= 3'd5; state <= S_END; end
                    else if (fetches != t_ret)                    begin code <= 3'd6; state <= S_END; end
                    else if (idx == N_IMAGES - 1)                 begin code <= 3'd0; state <= S_END; end
                    else begin idx <= idx + 8'd1; state <= S_LOAD; end
                end
                default: begin                                    // S_END
                    core_rst <= 1'b1;
                    finished <= 1'b1;
                end
            endcase
        end
    end

    led_report #(
        .UNIT_LOG2      (UNIT_LOG2),
        .LED_ACTIVE_LOW (LED_ACTIVE_LOW)
    ) report (
        .clk   (CLK),
        .rst   (rst),
        .done  (finished),
        .fault (1'b0),
        .code  (code),
        .led   (LED)
    );

    always @(posedge CLK) begin
        LED_RUN  <= rst || !finished;
        LED_PASS <= !rst && finished && (code == 3'd0);
        LED_FAIL <= !rst && finished && (code != 3'd0);
    end
endmodule

`default_nettype wire
