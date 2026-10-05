`timescale 1ns/1ps
module i2c_tb;
    wire m_done;
    wire [7:0] m_rx_data;
    reg clk, rst, start_w, rw;
    reg [6:0] slave_addr;
    reg [7:0] m_tx_data;
    wire i2c_sda, i2c_scl;
    wire [7:0] s_rx_data;
    wire s_done;
    reg [7:0] s_tx_data;
    reg [1:0] n_byte;

    // master dut
    i2c_master master_dut(
        .done(m_done), .rx_data(m_rx_data), 
        .clk(clk), .rst(rst), .start_w(start_w),
        .rw(rw), .n_byte(n_byte), 
        .slave_addr(slave_addr),
        .tx_data(m_tx_data),
        .i2c_sda(i2c_sda), .i2c_scl(i2c_scl)
    );
    // slave dut
    i2c_slave slave_dut(
        .rx_data(s_rx_data), .done(s_done),
        .clk(clk), .rst(rst),
        .tx_data(s_tx_data), .n_byte(n_byte),
        .i2c_sda(i2c_sda), .i2c_scl(i2c_scl)
    );
    // modelling the clk
    always #10 clk = ~clk;
    // modelling pullup resistors
    assign (weak1, strong0) i2c_sda = 1'b1;
    assign (weak1, strong0) i2c_scl = 1'b1;

    initial begin
        $dumpfile("i2c.vcd");
        $dumpvars(0, i2c_tb);
        // initial values 
        {clk, rst, start_w, rw, slave_addr, m_tx_data, s_tx_data, n_byte} = 0;
        repeat(2) @(posedge clk) // wait for global reset
        rst = 1'b1;
        @(posedge clk);
        // modelling write operation performed by master
        while (~m_done) begin
            rw = 1'b0;
            start_w = 1'b1;
            slave_addr = 7'd89;
            m_tx_data = 8'd36;
            n_byte = 2'd1;
            @(posedge clk);
        end
        // reset all signals
        {rst, start_w, rw, slave_addr, m_tx_data, s_tx_data, n_byte} = 0;
        repeat(2) @(posedge clk);
        rst = 1'b1;
        @(posedge clk);
        // modelling read operation performed by master
        while (~m_done) begin
            rw = 1'b1;
            start_w = 1'b1;
            slave_addr = 7'd89;
            s_tx_data = 8'd36;
            n_byte = 2'd1;
            @(posedge clk);
        end
        #1;
        $finish();
    end
endmodule