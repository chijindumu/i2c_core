module i2c_master(
    output reg done,
    output reg [7:0] rx_data,
    input wire clk, rst,
    input wire start_w, rw,
    input wire [1:0] n_byte,
    input wire [6:0] slave_addr,
    input wire [7:0] tx_data,

    inout wire i2c_sda, i2c_scl
);
    // state encoding
    localparam idle       = 4'd0,
               start      = 4'd1,
               addr       = 4'd2,
               read_ack1  = 4'd3,
               write_data = 4'd4,
               read_ack2  = 4'd5,
               read_data  = 4'd6,
               write_ack  = 4'd7,
               stop       = 4'd8;

    // state registers
    reg [3:0] current_state, next_state;
    reg [7:0] tx_data_reg, tx_data_next; // data to send
    reg [7:0] rx_data_reg, rx_data_next; // data received
    reg [3:0] bit_count, bit_count_next; // bit count
    reg scl_enable, scl_enable_next;     // scl enable
    reg write_enable, write_enable_next; // write enable
    reg sda_out, sda_out_next;           // sda line
    reg scl;                             // 100kHz clk 
    reg [7:0] slave_addr_reg, slave_addr_next;  // slave addr and rw bit
    reg slave_ack, slave_ack_next;
    reg [1:0] n_byte_reg, n_byte_next;      // sending and receiving 4 bytes of data

    // tristate buffers
    assign i2c_sda = (!sda_out && write_enable) ? 1'b0 : 1'bz;
    assign i2c_scl = (scl_enable && !scl) ? 1'b0 : 1'bz;

    // clock divider circuit
    reg [9:0] scl_count;
    // mod-1000 counter, 50% duty cycle, 100KHz
    always @(posedge clk, negedge rst) begin: MOD_COUNTER
        if(!rst) begin
            scl <= 1'b0;
            scl_count <= 0;
        end else if (scl_count == 999) begin
            scl <= 1'b0;
            scl_count <= 0;
        end else if (scl_count >= 399)begin
            scl <= 1'b1;
            scl_count <= scl_count + 1;
        end else begin
            scl <= 1'b0;
            scl_count <= scl_count + 1;
        end
    end

    // edge detectors
    wire scl_r, scl_f;
    reg q_scl;
    always @(posedge clk, negedge rst) begin
        if(!rst) begin
            q_scl <= 1;
        end else begin
            q_scl <= scl;
        end
    end
    assign scl_r = scl & ~q_scl;    // rising edge detector
    assign scl_f = ~scl & q_scl;    // falling edge detector
    
    // FSMD
    // state memory and datapath
    always @(posedge clk, negedge rst) begin: STATE_MEMORY_DATAPATH
       if(!rst) begin
            current_state <= idle;
            tx_data_reg <= 0;
            rx_data_reg <= 0;
            bit_count <= 0;
            scl_enable <= 0;
            write_enable <= 0;
            sda_out <= 0;
            n_byte_reg <= 0;
            slave_addr_reg <= 0;
            slave_ack <= 0;
       end else begin
            current_state <= next_state;
            tx_data_reg <= tx_data_next;
            rx_data_reg <= rx_data_next;
            bit_count <= bit_count_next;
            scl_enable <= scl_enable_next;
            write_enable <= write_enable_next;
            sda_out <= sda_out_next;
            n_byte_reg <= n_byte_next;
            slave_addr_reg <= slave_addr_next;
            slave_ack <= slave_ack_next;
       end
    end
    // next state logic
    always @* begin: NEXT_STATE_LOGIC
        next_state = current_state;
        tx_data_next = tx_data_reg;
        rx_data_next = rx_data_reg;
        bit_count_next = bit_count;
        scl_enable_next = scl_enable;
        write_enable_next = write_enable;
        sda_out_next = sda_out;
        n_byte_next = n_byte_reg;
        slave_addr_next = slave_addr_reg;
        slave_ack_next = slave_ack;
        case(current_state)
            idle: begin
                write_enable_next = 1'b0;
                scl_enable_next = 1'b0;
                if(start_w) begin
                    tx_data_next = tx_data;
                    slave_addr_next = {slave_addr, rw};
                    n_byte_next = n_byte;
                    write_enable_next = 1'b1;
                    sda_out_next = 1'b0;
                    next_state = start;
                end     
            end
            start: begin
                if(scl_f) begin
                    scl_enable_next = 1'b1;
                    sda_out_next = slave_addr_reg[7];
                    slave_addr_next = slave_addr_reg << 1;
                    bit_count_next = 1;
                    next_state = addr;
                end
            end
            addr: begin
                if(scl_f) begin
                    if(bit_count == 8) begin
                        bit_count_next = 0;
                        write_enable_next = 1'b0;
                        next_state = read_ack1;
                    end else begin
                        bit_count_next = bit_count + 1;
                        sda_out_next = slave_addr_reg[7];
                        slave_addr_next = slave_addr_reg << 1;
                    end
                end
            end
            read_ack1: begin
                if (scl_r) begin
                    slave_ack_next = i2c_sda;
                end else if (scl_f) begin
                    if(slave_ack == 0) begin
                        case(rw)
                            1'b0: begin
                                write_enable_next = 1'b1;
                                sda_out_next = tx_data_reg[7];
                                tx_data_next = tx_data_reg << 1;
                                bit_count_next = 1;
                                next_state = write_data;
                            end 
                            1'b1: begin
                                write_enable_next = 1'b0;
                                next_state = read_data;
                            end
                        endcase
                    end else begin
                        next_state = idle;
                    end
                end
            end
            write_data: begin
                if(scl_f) begin
                    if(bit_count == 8) begin
                        bit_count_next = 0;
                        write_enable_next = 1'b0;
                        next_state = read_ack2;
                    end else begin
                        bit_count_next = bit_count + 1;
                        sda_out_next = tx_data_reg[7];
                        tx_data_next = tx_data_reg << 1;
                    end
                end
            end
            read_ack2: begin
                if(scl_r)begin
                    slave_ack_next = i2c_sda;
                end else if(scl_f) begin
                    if(slave_ack == 0) begin              // checks if slave sends ack
                        n_byte_next = n_byte_reg - 1;
                        if(n_byte_reg == 0) begin
                            next_state = stop;        
                        end else begin
                            write_enable_next = 1'b1;
                            sda_out_next = tx_data_reg[7];
                            tx_data_next = tx_data_reg << 1;
                            bit_count_next = 1;
                            next_state = write_data;        // reads ack, slave wants more data
                        end
                    end else begin                      // reads nack and then stops
                        next_state = stop; 
                    end
                end
            end
            read_data: begin
                if(scl_r) begin
                    rx_data_next = {rx_data_reg[6:0], i2c_sda};
                end else if(scl_f) begin
                    if(bit_count == 7) begin
                        bit_count_next = 0;
                        n_byte_next = n_byte_reg - 1;
                        write_enable_next = 1'b1;   // hold bus to write ack
                        next_state = write_ack;
                    end else begin
                        bit_count_next = bit_count + 1;
                    end
                end
            end
            write_ack: begin
                if (scl_f) begin
                    if(n_byte_reg == 0) begin       // if byte count is 0 send nack
                        write_enable_next = 1'b0;   // disable bus to send nack
                        next_state = stop;
                    end 
                    else begin                      // if there's more byte send ack
                        sda_out_next = 1'b0;
                        next_state = read_data;
                    end 
                end
            end
            stop: begin
               if(scl_f) begin
                    write_enable_next = 1'b1;
                    sda_out_next = 1'b0;
                    scl_enable_next = 1'b0;     // disable scl
               end else if (scl_r) begin
                    write_enable_next = 1'b0;   // release bus
                    next_state = idle;
               end
            end
            default: next_state = idle;
        endcase
    end
    // output
    always @* begin
        if(current_state == stop) begin
            done = 1'b1;
            rx_data = rx_data_reg;
        end else begin
            done = 1'b0;
            rx_data = 0;
        end
    end
endmodule