// Behavioural models of the two Gowin block RAM primitives that synth_gowin uses in
// this design. Yosys 0.72 ships them only as blackboxes (gowin/cells_xtra_gw1n.v,
// gowin/cells_sim.v), so the equivalence proof and the gate-level simulations need a
// model. THESE MODELS ARE TRUSTED, NOT PROVED: they are written from the contract that
// Yosys itself assumes when it maps memories to these cells (gowin/brams.txt and
// gowin/brams_map.v in Yosys 0.72), and are deliberately conservative where that
// contract says nothing:
//
//   - Width 36 (x36): word address AD[13:5], byte enables AD[3:0] (one per 9-bit lane),
//     AD[4] = 1 (brams_map.v `addrbe`). Width 9 (x9): word address AD[13:3].
//   - BLKSEL must equal the BLK_SEL parameter for the port to act.
//   - READ_MODE 0 (bypass): DO is the registered read data, loaded on the read clock
//     when CE is high. RESET clears it ("rdsrst zero" / "rdarst zero"); power-up value
//     is 0 ("rdinit zero").
//   - SDPX9B: read and write of the same word in the same cycle. brams.txt declares no
//     transparency between the "R" and "W" ports, so Yosys adds its own forwarding
//     logic; the model returns an UNCONSTRAINED value in that case (a free input in the
//     proof, x in simulation), so the proof cannot rely on any collision behaviour.
//   - Any address-mode bit or block select outside the contract corrupts the result in
//     the same way (free value / x), instead of being silently ignored.
//   - SPX9 (simulation only): WRITE_MODE 0 = "no_change", the read register holds in a
//     write cycle.
//
// Only the parameter values that occur in this design are supported; anything else
// stops elaboration ($error / $finish), so an unexpected cell cannot pass by accident.
//
// Proof use: read by yosys with -formal (FORMAL defined): the free values are
// (* anyseq *). Simulation use: iverilog, where the free values are x.

`default_nettype none

`ifdef FORMAL
`define GW_FREE(name, w) (* anyseq *) wire [w-1:0] name;
`else
`define GW_FREE(name, w) wire [w-1:0] name = {w{1'bx}};
`endif

// The 64 INIT_RAM_xx parameters, 288 bits each, as one flat vector, bit 0 first.
`define GW_INIT_PARAMS \
parameter [287:0] INIT_RAM_00 = 0, INIT_RAM_01 = 0, INIT_RAM_02 = 0, INIT_RAM_03 = 0, \
                  INIT_RAM_04 = 0, INIT_RAM_05 = 0, INIT_RAM_06 = 0, INIT_RAM_07 = 0, \
                  INIT_RAM_08 = 0, INIT_RAM_09 = 0, INIT_RAM_0A = 0, INIT_RAM_0B = 0, \
                  INIT_RAM_0C = 0, INIT_RAM_0D = 0, INIT_RAM_0E = 0, INIT_RAM_0F = 0, \
                  INIT_RAM_10 = 0, INIT_RAM_11 = 0, INIT_RAM_12 = 0, INIT_RAM_13 = 0, \
                  INIT_RAM_14 = 0, INIT_RAM_15 = 0, INIT_RAM_16 = 0, INIT_RAM_17 = 0, \
                  INIT_RAM_18 = 0, INIT_RAM_19 = 0, INIT_RAM_1A = 0, INIT_RAM_1B = 0, \
                  INIT_RAM_1C = 0, INIT_RAM_1D = 0, INIT_RAM_1E = 0, INIT_RAM_1F = 0, \
                  INIT_RAM_20 = 0, INIT_RAM_21 = 0, INIT_RAM_22 = 0, INIT_RAM_23 = 0, \
                  INIT_RAM_24 = 0, INIT_RAM_25 = 0, INIT_RAM_26 = 0, INIT_RAM_27 = 0, \
                  INIT_RAM_28 = 0, INIT_RAM_29 = 0, INIT_RAM_2A = 0, INIT_RAM_2B = 0, \
                  INIT_RAM_2C = 0, INIT_RAM_2D = 0, INIT_RAM_2E = 0, INIT_RAM_2F = 0, \
                  INIT_RAM_30 = 0, INIT_RAM_31 = 0, INIT_RAM_32 = 0, INIT_RAM_33 = 0, \
                  INIT_RAM_34 = 0, INIT_RAM_35 = 0, INIT_RAM_36 = 0, INIT_RAM_37 = 0, \
                  INIT_RAM_38 = 0, INIT_RAM_39 = 0, INIT_RAM_3A = 0, INIT_RAM_3B = 0, \
                  INIT_RAM_3C = 0, INIT_RAM_3D = 0, INIT_RAM_3E = 0, INIT_RAM_3F = 0; \
localparam [18431:0] INIT_ALL = { \
    INIT_RAM_3F, INIT_RAM_3E, INIT_RAM_3D, INIT_RAM_3C, INIT_RAM_3B, INIT_RAM_3A, INIT_RAM_39, INIT_RAM_38, \
    INIT_RAM_37, INIT_RAM_36, INIT_RAM_35, INIT_RAM_34, INIT_RAM_33, INIT_RAM_32, INIT_RAM_31, INIT_RAM_30, \
    INIT_RAM_2F, INIT_RAM_2E, INIT_RAM_2D, INIT_RAM_2C, INIT_RAM_2B, INIT_RAM_2A, INIT_RAM_29, INIT_RAM_28, \
    INIT_RAM_27, INIT_RAM_26, INIT_RAM_25, INIT_RAM_24, INIT_RAM_23, INIT_RAM_22, INIT_RAM_21, INIT_RAM_20, \
    INIT_RAM_1F, INIT_RAM_1E, INIT_RAM_1D, INIT_RAM_1C, INIT_RAM_1B, INIT_RAM_1A, INIT_RAM_19, INIT_RAM_18, \
    INIT_RAM_17, INIT_RAM_16, INIT_RAM_15, INIT_RAM_14, INIT_RAM_13, INIT_RAM_12, INIT_RAM_11, INIT_RAM_10, \
    INIT_RAM_0F, INIT_RAM_0E, INIT_RAM_0D, INIT_RAM_0C, INIT_RAM_0B, INIT_RAM_0A, INIT_RAM_09, INIT_RAM_08, \
    INIT_RAM_07, INIT_RAM_06, INIT_RAM_05, INIT_RAM_04, INIT_RAM_03, INIT_RAM_02, INIT_RAM_01, INIT_RAM_00 };

// Semi-dual-port 512 x 36: port A writes, port B reads. Register file of the core.
module SDPX9B (CLKA, CEA, CLKB, CEB, OCE, RESETA, RESETB, ADA, ADB, BLKSELA, BLKSELB, DI, DO);
    parameter READ_MODE   = 1'b0;
    parameter BIT_WIDTH_0 = 36;
    parameter BIT_WIDTH_1 = 36;
    parameter BLK_SEL_0   = 3'b000;
    parameter BLK_SEL_1   = 3'b000;
    parameter RESET_MODE  = "SYNC";
    `GW_INIT_PARAMS

    input  wire        CLKA, CEA, CLKB, CEB, OCE, RESETA, RESETB;
    input  wire [13:0] ADA, ADB;
    input  wire [2:0]  BLKSELA, BLKSELB;
    input  wire [35:0] DI;
    output reg  [35:0] DO;

    generate
        if (BIT_WIDTH_0 != 36 || BIT_WIDTH_1 != 36 || READ_MODE != 0)
            $error("SDPX9B model: only BIT_WIDTH 36/36, READ_MODE 0 are modelled");
        if (RESET_MODE != "SYNC" && RESET_MODE != "ASYNC")
            $error("SDPX9B model: bad RESET_MODE");
    endgenerate

    reg [35:0] memory [0:511];
    integer k;
    initial begin
        for (k = 0; k < 512; k = k + 1) memory[k] = INIT_ALL[36*k +: 36];
        DO = 36'd0;
    end

    `GW_FREE(junk_w, 36)
    `GW_FREE(junk_r, 36)

    wire       wsel  = CEA && BLKSELA == BLK_SEL_0;
    wire       wbad  = wsel && ADA[4] !== 1'b1;          // outside the x36 contract
    wire [8:0] waddr = ADA[13:5];
    wire [8:0] raddr = ADB[13:5];
    wire       rsel  = CEB && BLKSELB == BLK_SEL_1;
    wire       collide = wsel && (|ADA[3:0]) && raddr == waddr;

    always @(posedge CLKA) if (wsel) begin
        if (wbad) memory[waddr] <= junk_w;
        else begin
            if (ADA[0]) memory[waddr][8:0]   <= DI[8:0];
            if (ADA[1]) memory[waddr][17:9]  <= DI[17:9];
            if (ADA[2]) memory[waddr][26:18] <= DI[26:18];
            if (ADA[3]) memory[waddr][35:27] <= DI[35:27];
        end
    end

    // Same clock on both ports in this design; a different read clock makes the
    // collision check meaningless, so it is refused in the proof script.
    generate if (RESET_MODE == "ASYNC") begin : g_async
        always @(posedge CLKB or posedge RESETB)
            if (RESETB) DO <= 36'd0;
            else if (rsel) DO <= collide ? junk_r : memory[raddr];
    end else begin : g_sync
        always @(posedge CLKB)
            if (RESETB) DO <= 36'd0;
            else if (rsel) DO <= collide ? junk_r : memory[raddr];
    end endgenerate
endmodule

// Single-port 2048 x 9 (x9 mode). Used for the SoC RAM; simulation only.
module SPX9 (DO, DI, BLKSEL, AD, WRE, CLK, CE, OCE, RESET);
    parameter READ_MODE  = 1'b0;
    parameter WRITE_MODE = 2'b00;
    parameter BIT_WIDTH  = 36;
    parameter BLK_SEL    = 3'b000;
    parameter RESET_MODE = "SYNC";
    `GW_INIT_PARAMS

    output reg  [35:0] DO;
    input  wire [35:0] DI;
    input  wire [2:0]  BLKSEL;
    input  wire [13:0] AD;
    input  wire        WRE, CLK, CE, OCE, RESET;

    localparam W = BIT_WIDTH;
    localparam N = 18432 / W;
    generate
        if (W != 9 && W != 18 && W != 36) $error("SPX9 model: BIT_WIDTH must be 9, 18 or 36");
        if (READ_MODE != 0 || WRITE_MODE != 0) $error("SPX9 model: only READ_MODE 0, WRITE_MODE 0");
    endgenerate

    reg [W-1:0] memory [0:N-1];
    integer k;
    initial begin
        for (k = 0; k < N; k = k + 1) memory[k] = INIT_ALL[W*k +: W];
        DO = 36'd0;
    end

    wire [13:0] wa = W == 9 ? AD[13:3] : W == 18 ? AD[13:4] : AD[13:5];
    wire        sel = CE && BLKSEL == BLK_SEL;
    // Byte enables in AD for x18 (AD[1:0]) and x36 (AD[3:0]); x9 has none.
    wire [3:0]  be  = W == 9 ? 4'b0001 : W == 18 ? {2'b00, AD[1:0]} : AD[3:0];
    integer j;
    always @(posedge CLK) if (sel) begin
        if (WRE) begin
            for (j = 0; j < W / 9; j = j + 1)
                if (be[j]) memory[wa][9*j +: 9] <= DI[9*j +: 9];
        end else
            DO <= memory[wa];
        if (RESET) DO <= 36'd0;
    end
endmodule

`undef GW_FREE
`undef GW_INIT_PARAMS
`default_nettype wire
