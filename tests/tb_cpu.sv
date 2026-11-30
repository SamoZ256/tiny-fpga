module tb;
    logic clk = 0;
    always #10 clk = ~clk;

    logic vblank = 0;
    always #20000 vblank = ~vblank;

    wire [29:0] ram_addr;
    wire [ 3:0] ram_w_strobe;
    wire [31:0] ram_din;
    wire [31:0] ram_dout;
    logic [31:0] ram_mapped_dout;
    Rv32CpuFault::Type fault;

    // Must match const.sv (iverilog can't parse that file's untyped `localparam unsigned` declarations)
    localparam RAM_ADDR_WIDTH = 12;
    localparam RAM_DATA_WIDTH = 32;
    localparam RAM_SIZE = 2 ** RAM_ADDR_WIDTH;

    // Single read port, same clock and address as the write port, like the CPU side of the RAM in core.sv
    wire ram_r_clks[1];
    wire [RAM_ADDR_WIDTH-1:0] ram_r_addrs[1];
    logic [RAM_DATA_WIDTH-1:0] ram_douts[1];
    assign ram_r_clks[0] = clk;
    assign ram_r_addrs[0] = ram_addr[RAM_ADDR_WIDTH-1:0];
    assign ram_dout = ram_douts[0];

    // The program is loaded below from +hex, so no INIT_FILE
    Ram #(
        .ADDR_WIDTH(RAM_ADDR_WIDTH),
        .DATA_WIDTH(RAM_DATA_WIDTH),
        .SIZE      (RAM_SIZE)
    ) ram (
        .r_clks(ram_r_clks),
        .r_addrs(ram_r_addrs),
        .douts(ram_douts),

        .w_clk(clk),
        .w_addr(ram_addr[RAM_ADDR_WIDTH-1:0]),
        .w_strobe(ram_addr < RAM_SIZE ? ram_w_strobe : 4'b0),
        .din(ram_din)
    );

    Rv32Cpu dut (
        .clk(clk),
        .ram_addr(ram_addr),
        .ram_w_strobe(ram_w_strobe),
        .ram_din(ram_din),
        .ram_dout(ram_mapped_dout),
        .fault(fault)
    );

    // Same read map as main.sv
    always_comb begin
        ram_mapped_dout = ram_addr < RAM_SIZE ? ram_dout : 32'b0;
        case (ram_addr)
            30'h4000001: ram_mapped_dout = 0;
            30'h4000002: ram_mapped_dout = 640;
            30'h4000003: ram_mapped_dout = 480;
            30'h4000004: ram_mapped_dout = {31'b0, vblank};
        endcase
    end

    int led_writes = 0;
    always @(posedge clk) begin
        if (ram_w_strobe != 0 && ram_addr == 30'h4000000) led_writes++;
        if (ram_w_strobe != 0 && ram_addr == 30'h4000040) begin
            if (ram_din == 1) $display("PASS");
            else $display("FAIL %0d", ram_din >> 1);
            $finish;
        end
        if (fault) begin
            $display("FAULT pc=%h", dut.pc);
            $finish;
        end
    end

    string hex;
    int cycles;
    initial begin
        if (!$value$plusargs("hex=%s", hex)) $fatal(1, "missing +hex=<file>");
        if (!$value$plusargs("cycles=%d", cycles)) cycles = 200000;
        $readmemh(hex, ram.data);
        repeat (cycles) @(posedge clk);
        if ($test$plusargs("smoke") && !fault && led_writes > 0) $display("PASS");
        else $display("TIMEOUT");
        $finish;
    end
endmodule
