module i2c_slave(
    output reg [7:0] rx_data,
    output reg done,
    input wire clk, rst,
    input wire [7:0] tx_data,
    input wire [1:0] n_byte,

    inout wire i2c_sda, i2c_scl
);
    // slave addr
    parameter slave_addr = 7'd89;
    // state encoding
    localparam idle        = 3'd0,
               read_addr   = 3'd1,
               read_rw     = 3'd2,
               read_data   = 3'd3,
               write_ack   = 3'd4,
               write_data =  3'd5,
               read_ack    = 3'd6;

    // tristate buffer
    assign i2c_sda = (!sda_out && write_enable) ? 1'b0 : 1'bz;
    // edge detectors for i2c scl line and sda line
    reg scl_q, sda_q;
    wire scl_r, scl_f;
    wire sda_r, sda_f;
    always @(posedge clk, negedge rst) begin
        if(!rst) begin
            scl_q <= 1'b1;
            sda_q <= 1'b1;
        end else begin
            scl_q <= i2c_scl;
            sda_q <= i2c_sda;
        end
    end
    // scl line
    assign scl_r = i2c_scl & ~scl_q;        // rising edge clock
    assign scl_f = ~i2c_scl & scl_q;        // falling edge clock
    // sda line
    assign sda_r = i2c_sda & ~sda_q;        // rising edge sda 
    assign sda_f = ~i2c_sda & sda_q;        // falling edge sda

    // start and stop conditions
    wire start_w = sda_f && scl_q;
    wire stop_w = sda_r && sda_q;
    // state registers
    reg [2:0] current_state, next_state;
    reg [7:0] tx_data_reg, tx_data_next;
    reg [7:0] rx_data_reg, rx_data_next;
    reg [7:0] addr_rw, addr_rw_next;
    reg [3:0] bit_count, bit_count_next;
    reg write_enable, write_enable_next;
    reg sda_out, sda_out_next;
    reg master_ack, master_ack_next;
    reg [1:0] n_byte_reg, n_byte_next;      // sending and receiving 4 bytes of data

    // state memory and datapath
    always @(posedge clk, negedge rst) begin: STATE_MEMORY_DATAPATH
        if(!rst) begin
            current_state <= idle;
            tx_data_reg <= 0;
            rx_data_reg <= 0;
            addr_rw <= 0;
            bit_count <= 0;
            write_enable <= 0;
            sda_out <= 0;
            n_byte_reg <= 0;
            master_ack <=  0;
        end else if (stop_w) begin
            current_state <= idle;
            write_enable <= 0;
        end else begin
            current_state <= next_state;
            tx_data_reg <= tx_data_next;
            rx_data_reg <= rx_data_next;
            addr_rw <= addr_rw_next;
            bit_count <= bit_count_next;
            write_enable <= write_enable_next;
            sda_out <= sda_out_next;
            n_byte_reg <= n_byte_next;
            master_ack <= master_ack_next;
        end
    end
    // next state logic
    always @* begin: NEXT_STATE_LOGIC
        next_state = current_state;
        tx_data_next = tx_data_reg;
        rx_data_next = rx_data_reg;
        addr_rw_next = addr_rw;
        bit_count_next = bit_count;
        write_enable_next = write_enable;
        sda_out_next = sda_out;
        n_byte_next = n_byte_reg;
        master_ack_next = master_ack;
        case(current_state)
            idle: begin
                write_enable_next = 1'b0;
                if(start_w) begin
                    tx_data_next = tx_data;
                    n_byte_next = n_byte;
                    next_state = read_addr;
                end
            end
            read_addr: begin
                if(scl_r) begin
                    addr_rw_next = {addr_rw[6:0], i2c_sda};     // addr_rw[6:0] is slave addr, and [0] is the r/w bit
                end else if (scl_f) begin    
                    if(bit_count == 8) begin
                        bit_count_next = 0;
                        if(addr_rw[7:1] == slave_addr) begin
                            next_state = read_rw;
                            write_enable_next = 1'b1;       // enable buffer
                            sda_out_next = 1'b0;            // write ack
                        end
                        else begin
                            next_state = idle;
                        end
                    end else begin
                        bit_count_next = bit_count + 1;
                    end
                end
            end
            read_rw: begin
                if(scl_f) begin
                    if(addr_rw[0] == 1'b0) begin
                        write_enable_next = 1'b0;       // release bus
                        next_state = read_data;         // master is writing, slave should read
                    end else begin
                        write_enable_next = 1'b1;       // hold bus to send 1st bit
                        sda_out_next = tx_data_reg[7];  // send 
                        bit_count_next = 1;
                        tx_data_next = tx_data_reg << 1; // shift msb from tx_data
                        next_state = write_data;        // master is reading, slave should write
                    end
                end
            end
            read_data: begin
                if(scl_r) begin
                    rx_data_next = {rx_data_reg[6:0], i2c_sda};
                end else if (scl_f) begin
                    if(bit_count == 7) begin
                        bit_count_next = 0;
                        n_byte_next = n_byte_reg - 1;
                        write_enable_next = 1'b1;   // hold bus to write ack
                        next_state = write_ack;    // ack reception
                    end else begin
                        bit_count_next = bit_count + 1;
                    end
                end
            end
            write_ack: begin
                if(scl_f) begin
                    if(n_byte_reg == 0) begin       // if byte count is 0 send nack
                        write_enable_next = 1'b0;   // disable bus to send nack
                        next_state = idle;
                    end 
                    else begin                      // if there's more byte send ack
                        sda_out_next = 1'b0;
                        next_state = read_data;
                    end
                end
            end
            write_data: begin
                if(scl_f) begin
                    if(bit_count == 8) begin
                        bit_count_next = 0;
                        write_enable_next = 1'b0;   // release bus
                        next_state = read_ack;      // read masters ack
                    end else begin
                        bit_count_next = bit_count + 1;
                        sda_out_next = tx_data_reg[7];
                        tx_data_next = tx_data_reg << 1;
                    end
                end
            end
            read_ack: begin
                if(scl_r) begin
                    master_ack_next = i2c_sda;      // sample master ack
                end else if(scl_f) begin
                    if(master_ack == 0) begin              // checks if master sends ack
                        write_enable_next = 1'b1;
                        sda_out_next = tx_data_reg[7];
                        tx_data_next = tx_data_reg << 1;
                        bit_count_next = 1;
                        next_state = write_data;        // reads ack, master wants more data
                    end else begin                      // reads nack and then stops
                        next_state = idle; 
                    end
                end
            end
            default: next_state = idle;
        endcase
    end
    // output
    always @* begin
        if(current_state == read_ack || current_state == write_ack) begin
            done = 1'b1;
            rx_data = rx_data_reg;
        end else begin
            done = 1'b0;
            rx_data = 0;
        end
    end
endmodule