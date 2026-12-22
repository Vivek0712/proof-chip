// proofchip_f2: proofchip_core, 64 KiB of block RAM and the host registers
// behind one AXI4-Lite slave. Portable; cl_proofchip.sv connects it to the AWS
// Shell. Register map, memory map and bus timing: docs/f2.md sections 3 to 7.
// Verilog-2005.

`default_nettype none

module proofchip_f2 (
    input  wire        clk,
    input  wire        rst_n,          // synchronous to clk, active low

    input  wire [31:0] s_axil_awaddr,
    input  wire        s_axil_awvalid,
    output wire        s_axil_awready,
    input  wire [31:0] s_axil_wdata,
    input  wire [3:0]  s_axil_wstrb,
    input  wire        s_axil_wvalid,
    output wire        s_axil_wready,
    output wire [1:0]  s_axil_bresp,
    output wire        s_axil_bvalid,
    input  wire        s_axil_bready,
    input  wire [31:0] s_axil_araddr,
    input  wire        s_axil_arvalid,
    output wire        s_axil_arready,
    output wire [31:0] s_axil_rdata,
    output wire [1:0]  s_axil_rresp,
    output wire        s_axil_rvalid,
    input  wire        s_axil_rready
);

    localparam [31:0] ID        = 32'h5043_4632;   // "PCF2"
    localparam [31:0] VERSION   = 32'h0001_0000;
    localparam [31:0] MEM_BYTES = 32'h0001_0000;
    localparam [31:0] UNMAPPED  = 32'hDEAD_BEEF;

    localparam [31:0] ADDR_DONE   = 32'h1000_000C;
    localparam [31:0] ADDR_RESULT = 32'h1000_0010;

    // ------------------------------------------------------------------
    // Resets
    // ------------------------------------------------------------------
    reg rst = 1'b1;
    always @(posedge clk)
        rst <= !rst_n;

    reg ctl_core_rst = 1'b1;
    reg ctl_run      = 1'b0;

    reg core_rst = 1'b1;
    always @(posedge clk)
        core_rst <= rst || ctl_core_rst || !ctl_run;

    // ------------------------------------------------------------------
    // AXI4-Lite slave
    // ------------------------------------------------------------------
    wire        h_valid, h_write;
    wire [25:0] h_addr;
    wire [31:0] h_wdata;
    wire [3:0]  h_wstrb;
    reg  [31:0] h_rdata;

    f2_axil_slave slave (
        .clk            (clk),
        .rst            (rst),
        .s_axil_awaddr  (s_axil_awaddr),
        .s_axil_awvalid (s_axil_awvalid),
        .s_axil_awready (s_axil_awready),
        .s_axil_wdata   (s_axil_wdata),
        .s_axil_wstrb   (s_axil_wstrb),
        .s_axil_wvalid  (s_axil_wvalid),
        .s_axil_wready  (s_axil_wready),
        .s_axil_bresp   (s_axil_bresp),
        .s_axil_bvalid  (s_axil_bvalid),
        .s_axil_bready  (s_axil_bready),
        .s_axil_araddr  (s_axil_araddr),
        .s_axil_arvalid (s_axil_arvalid),
        .s_axil_arready (s_axil_arready),
        .s_axil_rdata   (s_axil_rdata),
        .s_axil_rresp   (s_axil_rresp),
        .s_axil_rvalid  (s_axil_rvalid),
        .s_axil_rready  (s_axil_rready),
        .h_valid        (h_valid),
        .h_write        (h_write),
        .h_addr         (h_addr),
        .h_wdata        (h_wdata),
        .h_wstrb        (h_wstrb),
        .h_rdata        (h_rdata)
    );

    // ------------------------------------------------------------------
    // Core
    // ------------------------------------------------------------------
    wire        imem_valid, dmem_valid, halted;
    wire [31:0] imem_addr, dmem_addr, dmem_wdata;
    wire [3:0]  dmem_wmask;
    wire        imem_ready, dmem_ready;
    reg  [31:0] rdata_q;

    proofchip_core core (
        .clk        (clk),
        .rst        (core_rst),
        .imem_valid (imem_valid),
        .imem_ready (imem_ready),
        .imem_addr  (imem_addr),
        .imem_rdata (rdata_q),
        .dmem_valid (dmem_valid),
        .dmem_ready (dmem_ready),
        .dmem_addr  (dmem_addr),
        .dmem_wmask (dmem_wmask),
        .dmem_wdata (dmem_wdata),
        .dmem_rdata (rdata_q),
        .halted     (halted)
    );

    // ------------------------------------------------------------------
    // Core bus: cycle 0 start, 1 access (s1), 2 read data (s2), 3 ack
    // ------------------------------------------------------------------
    reg         s1 = 1'b0, s2 = 1'b0, ack = 1'b0;
    reg         fetch_q;               // the access is an instruction fetch
    reg  [31:0] addr_q, wdata_q;
    reg  [3:0]  wmask_q;

    wire start = (imem_valid || dmem_valid) && !s1 && !s2 && !ack;

    always @(posedge clk) begin
        if (core_rst) begin
            s1  <= 1'b0;
            s2  <= 1'b0;
            ack <= 1'b0;
        end else begin
            s1  <= start;
            s2  <= s1;
            ack <= s2;
        end
    end

    // The core holds a request until ready, so the captured flag says which
    // port is waiting. This equals ack && imem_valid / ack && dmem_valid, but
    // keeps the late-arriving valid signals out of the ready path.
    assign imem_ready = ack && fetch_q;
    assign dmem_ready = ack && !fetch_q;

    always @(posedge clk) begin
        if (start) begin
            fetch_q <= imem_valid;
            addr_q  <= imem_valid ? imem_addr : dmem_addr;
            wmask_q <= imem_valid ? 4'b0000 : dmem_wmask;
            wdata_q <= dmem_wdata;
        end
    end

    // Cycle 1. An access cut off by core_rst has no effect.
    wire access     = s1 && !core_rst;
    wire hit_ram    = (addr_q[31:16] == 16'd0);
    wire hit_done   = !fetch_q && (addr_q == ADDR_DONE);
    wire hit_result = !fetch_q && (addr_q == ADDR_RESULT);

    reg        done;
    reg [31:0] result;
    reg        bus_err;
    always @(posedge clk) begin
        if (core_rst) begin
            done    <= 1'b0;
            result  <= 32'd0;
            bus_err <= 1'b0;
        end else if (access) begin
            if (hit_done && wmask_q[0] && wdata_q[0])
                done <= 1'b1;
            if (hit_result) begin
                if (wmask_q[0]) result[7:0]   <= wdata_q[7:0];
                if (wmask_q[1]) result[15:8]  <= wdata_q[15:8];
                if (wmask_q[2]) result[23:16] <= wdata_q[23:16];
                if (wmask_q[3]) result[31:24] <= wdata_q[31:24];
            end
            if (!hit_ram && !hit_done && !hit_result)
                bus_err <= 1'b1;
        end
    end

    wire [31:0] ram_a_rdata, ram_b_rdata;

    // Cycle 2
    reg        from_ram;
    reg [31:0] mmio_q;
    always @(posedge clk) begin
        from_ram <= hit_ram;
        mmio_q   <= hit_done   ? {31'd0, done} :
                    hit_result ? result : 32'd0;
        rdata_q  <= from_ram ? ram_a_rdata : mmio_q;
    end

    // ------------------------------------------------------------------
    // Counters
    // ------------------------------------------------------------------
    reg [63:0] cycles, retired;
    always @(posedge clk) begin
        if (core_rst) begin
            cycles  <= 64'd0;
            retired <= 64'd0;
        end else begin
            if (!halted)
                cycles <= cycles + 64'd1;
            if (imem_ready)
                retired <= retired + 64'd1;
        end
    end

    // ------------------------------------------------------------------
    // Host bus: decode in cycle t, register the read data at the end of t+1
    // ------------------------------------------------------------------
    wire h_sel_reg = (h_addr[25:6] == 20'd0);
    wire h_sel_mem = (h_addr[25:16] == 10'd1);
    wire h_wr      = h_valid && h_write;
    wire h_mem_wr  = h_wr && h_sel_mem;

    reg [31:0] scratch;
    always @(posedge clk) begin
        if (rst) begin
            ctl_core_rst <= 1'b1;
            ctl_run      <= 1'b0;
            scratch      <= 32'd0;
        end else if (h_wr && h_sel_reg) begin
            if (h_addr[5:2] == 4'd2 && h_wstrb[0]) begin
                ctl_core_rst <= h_wdata[0];
                ctl_run      <= h_wdata[1];
            end
            if (h_addr[5:2] == 4'd11) begin
                if (h_wstrb[0]) scratch[7:0]   <= h_wdata[7:0];
                if (h_wstrb[1]) scratch[15:8]  <= h_wdata[15:8];
                if (h_wstrb[2]) scratch[23:16] <= h_wdata[23:16];
                if (h_wstrb[3]) scratch[31:24] <= h_wdata[31:24];
            end
        end
    end

    reg wr_denied;
    always @(posedge clk) begin
        if (core_rst)
            wr_denied <= 1'b0;
        else if (h_mem_wr)
            wr_denied <= 1'b1;
    end

    // halted is not known before the first clock edge in reset, so mask it.
    wire        st_halted = !core_rst && halted;
    wire [31:0] status = {26'd0,
                          wr_denied,
                          !core_rst && !halted,       // RUNNING
                          bus_err,
                          done,
                          st_halted && !done,         // TRAPPED
                          st_halted};

    reg [31:0] h_reg_q;
    reg        h_mem_q;
    always @(posedge clk) begin
        h_mem_q <= h_sel_mem;
        h_reg_q <= UNMAPPED;
        if (h_sel_reg) begin
            case (h_addr[5:2])
                4'd0:    h_reg_q <= ID;
                4'd1:    h_reg_q <= VERSION;
                4'd2:    h_reg_q <= {30'd0, ctl_run, ctl_core_rst};
                4'd3:    h_reg_q <= status;
                4'd4:    h_reg_q <= cycles[31:0];
                4'd5:    h_reg_q <= cycles[63:32];
                4'd6:    h_reg_q <= retired[31:0];
                4'd7:    h_reg_q <= retired[63:32];
                4'd8:    h_reg_q <= result;
                4'd9:    h_reg_q <= imem_addr;
                4'd10:   h_reg_q <= MEM_BYTES;
                4'd11:   h_reg_q <= scratch;
                default: h_reg_q <= UNMAPPED;
            endcase
        end
        h_rdata <= h_mem_q ? ram_b_rdata : h_reg_q;
    end

    // ------------------------------------------------------------------
    // RAM: port A core, port B host (writes only while the core is in reset)
    // ------------------------------------------------------------------
    f2_ram ram (
        .clk     (clk),
        .a_en    (access && hit_ram),
        .a_we    (wmask_q),
        .a_addr  (addr_q[15:2]),
        .a_wdata (wdata_q),
        .a_rdata (ram_a_rdata),
        .b_en    (h_valid && h_sel_mem),
        .b_we    ((h_write && core_rst) ? h_wstrb : 4'b0000),
        .b_addr  (h_addr[15:2]),
        .b_wdata (h_wdata),
        .b_rdata (ram_b_rdata)
    );

    wire unused = &{1'b0, h_addr[1:0]};

endmodule

`default_nettype wire
