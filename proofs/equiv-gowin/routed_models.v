// Models of the cells that nextpnr-himbaechel (gowin) writes into the routed
// netlist (`--write proofchip.pnr.json`) and that Yosys 0.72's gowin/cells_sim.v
// does not describe in that form. Used for the routed-level gate simulation
// (sim/gowin/run-gatesim.sh) and for the routed side of proof P2
// (proofs/equiv-gowin/routed-equiv.sh). THESE MODELS ARE TRUSTED, NOT PROVED.
// Read together with bsram_models.v (SDPX9B, SPX9).
//
// ALU   nextpnr rewrites every ALU: it adds an I2 pin (tied to VCC), folds constant
//       inputs into a 16-bit RAW_ALU_LUT, and inserts chain head/tail/dummy ALUs
//       with ALU_MODE "C2L" / "ONE2C". This model takes the 16-bit table from
//       RAW_ALU_LUT if present, else from ALU_MODE using apicula 0.36's table
//       (apycula/chipdb.py, add_alu_mode), and evaluates it as
//           S    = LUT[{I3, I2, I1, I0}]      (propagate)
//           C    = LUT[{1'b0, 1'b0, I1, I0}]  (generate; nibble 0)
//           SUM  = S ^ CIN,  COUT = S ? CIN : C
//       This reading reproduces Yosys's own ALU model (cells_sim.v) for every
//       numbered mode in that table when I2 = 1 (ADD, SUB, ADDSUB, NE, GE, CUP, CDN,
//       CUPCDN, MULT); it was checked by hand, and P2 checks it on every ALU of the
//       design against Yosys's model. A chain head whose CIN is unconnected gets
//       CIN = 0: this is an assumption about the silicon (the carry into the first
//       position of a chain), as nextpnr makes it. Unconnected I0/I1/I3 are free
//       (x in simulation), so the LUT may not depend on them.
// SDP   nextpnr's name for SDPX9B (BSRAM_SUBTYPE X9), with one scalar port per
//       bit and three extra pins: WREA (must be 1 for port A to write), WREB and
//       OCEB (ignored: port B only reads, and READ_MODE 0 has no output register).
// SP    nextpnr's name for SPX9, with scalar ports.
// BUFG  global clock buffer: O = I.   GSR: global set/reset, GSRI must be 1 (the
//       scripts check that it is tied to VCC); no effect otherwise.
// GOWIN_GND / GOWIN_VCC: constant drivers.

`default_nettype none

module ALU (SUM, COUT, I0, I1, I2, I3, CIN);
    input  wire I0, I1, I2, I3, CIN;
    output wire SUM, COUT;
    parameter ALU_MODE    = 0;
    parameter RAW_ALU_LUT = -1;          // -1: not given
    parameter CIN_NETTYPE = "";

    function [15:0] mode_lut;
        input [8*8-1:0] mode;            // a number or a string
        begin
            case (mode)
                0, "0":       mode_lut = 16'b0110000001101010;   // ADD
                1, "1":       mode_lut = 16'b1001000010011010;   // SUB
                2, "2":       mode_lut = 16'b0110000010011010;   // ADDSUB
                3, "3":       mode_lut = 16'b1001000010011111;   // NE
                4, "4":       mode_lut = 16'b1001000010011010;   // GE
                6, "6":       mode_lut = 16'b1010000010100000;   // CUP
                7, "7":       mode_lut = 16'b0101000001011111;   // CDN
                8, "8":       mode_lut = 16'b1010111101011010;   // CUPCDN
                9, "9":       mode_lut = 16'b0111100010001000;   // MULT
                "C2L":        mode_lut = 16'b0000000000000000;   // carry to logic
                "ONE2C":      mode_lut = 16'b0000000000001111;   // 1 to carry
                default:      mode_lut = 16'bx;
            endcase
        end
    endfunction

    localparam [15:0] LUT = (RAW_ALU_LUT == -1) ? mode_lut(ALU_MODE) : RAW_ALU_LUT[15:0];

    wire s = LUT[{I3, I2, I1, I0}];
    wire c = LUT[{2'b00, I1, I0}];
    assign SUM  = s ^ CIN;
    assign COUT = s ? CIN : c;
endmodule

module BUFG (output wire O, input wire I);
    assign O = I;
endmodule

module GSR (input wire GSRI);
endmodule

module GOWIN_GND (output wire G);
    assign G = 1'b0;
endmodule

module GOWIN_VCC (output wire V);
    assign V = 1'b1;
endmodule

`define GW_INIT_PASS \
    .INIT_RAM_00(INIT_RAM_00), .INIT_RAM_01(INIT_RAM_01), .INIT_RAM_02(INIT_RAM_02), .INIT_RAM_03(INIT_RAM_03), \
    .INIT_RAM_04(INIT_RAM_04), .INIT_RAM_05(INIT_RAM_05), .INIT_RAM_06(INIT_RAM_06), .INIT_RAM_07(INIT_RAM_07), \
    .INIT_RAM_08(INIT_RAM_08), .INIT_RAM_09(INIT_RAM_09), .INIT_RAM_0A(INIT_RAM_0A), .INIT_RAM_0B(INIT_RAM_0B), \
    .INIT_RAM_0C(INIT_RAM_0C), .INIT_RAM_0D(INIT_RAM_0D), .INIT_RAM_0E(INIT_RAM_0E), .INIT_RAM_0F(INIT_RAM_0F), \
    .INIT_RAM_10(INIT_RAM_10), .INIT_RAM_11(INIT_RAM_11), .INIT_RAM_12(INIT_RAM_12), .INIT_RAM_13(INIT_RAM_13), \
    .INIT_RAM_14(INIT_RAM_14), .INIT_RAM_15(INIT_RAM_15), .INIT_RAM_16(INIT_RAM_16), .INIT_RAM_17(INIT_RAM_17), \
    .INIT_RAM_18(INIT_RAM_18), .INIT_RAM_19(INIT_RAM_19), .INIT_RAM_1A(INIT_RAM_1A), .INIT_RAM_1B(INIT_RAM_1B), \
    .INIT_RAM_1C(INIT_RAM_1C), .INIT_RAM_1D(INIT_RAM_1D), .INIT_RAM_1E(INIT_RAM_1E), .INIT_RAM_1F(INIT_RAM_1F), \
    .INIT_RAM_20(INIT_RAM_20), .INIT_RAM_21(INIT_RAM_21), .INIT_RAM_22(INIT_RAM_22), .INIT_RAM_23(INIT_RAM_23), \
    .INIT_RAM_24(INIT_RAM_24), .INIT_RAM_25(INIT_RAM_25), .INIT_RAM_26(INIT_RAM_26), .INIT_RAM_27(INIT_RAM_27), \
    .INIT_RAM_28(INIT_RAM_28), .INIT_RAM_29(INIT_RAM_29), .INIT_RAM_2A(INIT_RAM_2A), .INIT_RAM_2B(INIT_RAM_2B), \
    .INIT_RAM_2C(INIT_RAM_2C), .INIT_RAM_2D(INIT_RAM_2D), .INIT_RAM_2E(INIT_RAM_2E), .INIT_RAM_2F(INIT_RAM_2F), \
    .INIT_RAM_30(INIT_RAM_30), .INIT_RAM_31(INIT_RAM_31), .INIT_RAM_32(INIT_RAM_32), .INIT_RAM_33(INIT_RAM_33), \
    .INIT_RAM_34(INIT_RAM_34), .INIT_RAM_35(INIT_RAM_35), .INIT_RAM_36(INIT_RAM_36), .INIT_RAM_37(INIT_RAM_37), \
    .INIT_RAM_38(INIT_RAM_38), .INIT_RAM_39(INIT_RAM_39), .INIT_RAM_3A(INIT_RAM_3A), .INIT_RAM_3B(INIT_RAM_3B), \
    .INIT_RAM_3C(INIT_RAM_3C), .INIT_RAM_3D(INIT_RAM_3D), .INIT_RAM_3E(INIT_RAM_3E), .INIT_RAM_3F(INIT_RAM_3F)

`define GW_INIT_DECL \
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
                  INIT_RAM_3C = 0, INIT_RAM_3D = 0, INIT_RAM_3E = 0, INIT_RAM_3F = 0;

module SDP (
    input  wire ADA0, ADA1, ADA2, ADA3, ADA4, ADA5, ADA6, ADA7, ADA8, ADA9, ADA10, ADA11, ADA12, ADA13,
    input  wire ADB0, ADB1, ADB2, ADB3, ADB4, ADB5, ADB6, ADB7, ADB8, ADB9, ADB10, ADB11, ADB12, ADB13,
    input  wire DI0, DI1, DI2, DI3, DI4, DI5, DI6, DI7, DI8, DI9, DI10, DI11, DI12, DI13, DI14, DI15, DI16, DI17,
    input  wire DI18, DI19, DI20, DI21, DI22, DI23, DI24, DI25, DI26, DI27, DI28, DI29, DI30, DI31, DI32, DI33, DI34, DI35,
    output wire DO0, DO1, DO2, DO3, DO4, DO5, DO6, DO7, DO8, DO9, DO10, DO11, DO12, DO13, DO14, DO15, DO16, DO17,
    output wire DO18, DO19, DO20, DO21, DO22, DO23, DO24, DO25, DO26, DO27, DO28, DO29, DO30, DO31, DO32, DO33, DO34, DO35,
    input  wire BLKSELA0, BLKSELA1, BLKSELA2, BLKSELB0, BLKSELB1, BLKSELB2,
    input  wire CEA, CEB, CLKA, CLKB, OCE, OCEB, RESETA, RESETB, WREA, WREB
);
    parameter READ_MODE   = 1'b0;
    parameter BIT_WIDTH_0 = 36;
    parameter BIT_WIDTH_1 = 36;
    parameter BLK_SEL_0   = 3'b000;
    parameter BLK_SEL_1   = 3'b000;
    parameter RESET_MODE  = "SYNC";
    `GW_INIT_DECL

    SDPX9B #(.READ_MODE(READ_MODE), .BIT_WIDTH_0(BIT_WIDTH_0), .BIT_WIDTH_1(BIT_WIDTH_1),
             .BLK_SEL_0(BLK_SEL_0), .BLK_SEL_1(BLK_SEL_1), .RESET_MODE(RESET_MODE), `GW_INIT_PASS) x9 (
        .CLKA(CLKA), .CEA(CEA && WREA), .CLKB(CLKB), .CEB(CEB), .OCE(OCE),
        .RESETA(RESETA), .RESETB(RESETB),
        .ADA({ADA13, ADA12, ADA11, ADA10, ADA9, ADA8, ADA7, ADA6, ADA5, ADA4, ADA3, ADA2, ADA1, ADA0}),
        .ADB({ADB13, ADB12, ADB11, ADB10, ADB9, ADB8, ADB7, ADB6, ADB5, ADB4, ADB3, ADB2, ADB1, ADB0}),
        .BLKSELA({BLKSELA2, BLKSELA1, BLKSELA0}), .BLKSELB({BLKSELB2, BLKSELB1, BLKSELB0}),
        .DI({DI35, DI34, DI33, DI32, DI31, DI30, DI29, DI28, DI27, DI26, DI25, DI24, DI23, DI22, DI21, DI20, DI19, DI18,
             DI17, DI16, DI15, DI14, DI13, DI12, DI11, DI10, DI9, DI8, DI7, DI6, DI5, DI4, DI3, DI2, DI1, DI0}),
        .DO({DO35, DO34, DO33, DO32, DO31, DO30, DO29, DO28, DO27, DO26, DO25, DO24, DO23, DO22, DO21, DO20, DO19, DO18,
             DO17, DO16, DO15, DO14, DO13, DO12, DO11, DO10, DO9, DO8, DO7, DO6, DO5, DO4, DO3, DO2, DO1, DO0}));
endmodule

module SP (
    input  wire AD0, AD1, AD2, AD3, AD4, AD5, AD6, AD7, AD8, AD9, AD10, AD11, AD12, AD13,
    input  wire DI0, DI1, DI2, DI3, DI4, DI5, DI6, DI7, DI8, DI9, DI10, DI11, DI12, DI13, DI14, DI15, DI16, DI17,
    input  wire DI18, DI19, DI20, DI21, DI22, DI23, DI24, DI25, DI26, DI27, DI28, DI29, DI30, DI31, DI32, DI33, DI34, DI35,
    output wire DO0, DO1, DO2, DO3, DO4, DO5, DO6, DO7, DO8, DO9, DO10, DO11, DO12, DO13, DO14, DO15, DO16, DO17,
    output wire DO18, DO19, DO20, DO21, DO22, DO23, DO24, DO25, DO26, DO27, DO28, DO29, DO30, DO31, DO32, DO33, DO34, DO35,
    input  wire BLKSEL0, BLKSEL1, BLKSEL2, CE, CLK, OCE, RESET, WRE
);
    parameter READ_MODE  = 1'b0;
    parameter WRITE_MODE = 2'b00;
    parameter BIT_WIDTH  = 36;
    parameter BLK_SEL    = 3'b000;
    parameter RESET_MODE = "SYNC";
    `GW_INIT_DECL

    SPX9 #(.READ_MODE(READ_MODE), .WRITE_MODE(WRITE_MODE), .BIT_WIDTH(BIT_WIDTH), .BLK_SEL(BLK_SEL),
           .RESET_MODE(RESET_MODE), `GW_INIT_PASS) x9 (
        .CLK(CLK), .CE(CE), .OCE(OCE), .RESET(RESET), .WRE(WRE),
        .AD({AD13, AD12, AD11, AD10, AD9, AD8, AD7, AD6, AD5, AD4, AD3, AD2, AD1, AD0}),
        .BLKSEL({BLKSEL2, BLKSEL1, BLKSEL0}),
        .DI({DI35, DI34, DI33, DI32, DI31, DI30, DI29, DI28, DI27, DI26, DI25, DI24, DI23, DI22, DI21, DI20, DI19, DI18,
             DI17, DI16, DI15, DI14, DI13, DI12, DI11, DI10, DI9, DI8, DI7, DI6, DI5, DI4, DI3, DI2, DI1, DI0}),
        .DO({DO35, DO34, DO33, DO32, DO31, DO30, DO29, DO28, DO27, DO26, DO25, DO24, DO23, DO22, DO21, DO20, DO19, DO18,
             DO17, DO16, DO15, DO14, DO13, DO12, DO11, DO10, DO9, DO8, DO7, DO6, DO5, DO4, DO3, DO2, DO1, DO0}));
endmodule

`undef GW_INIT_PASS
`undef GW_INIT_DECL
`default_nettype wire
