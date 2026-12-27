`timescale 1ns / 1ps
// Programmable digital voltage droop monitor: delay sensor, detector and registers.
//
//  addr  write                      read
//  0     {clear, enable, 2'b0,      {alert, enable, out_of_range, 1'b0, coarse}
//         coarse[3:0]}
//  1     threshold[5:0]             threshold
//  2     {persist, hysteresis}      {persist, hysteresis}
//  3     -                          code
//  4     -                          min_code
//  5     -                          event_count
module voltage_droop_monitor (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       wr_en,
    input  wire [2:0] addr,
    input  wire [7:0] wdata,
    output reg  [7:0] rdata,
    output wire       alert
);
    reg  [3:0] coarse, hysteresis, persist;
    reg  [5:0] threshold;
    reg        enable, clear;
    reg  [3:0] settle;

    wire        sample;
    wire [31:0] reached;
    wire [5:0]  code, min_code;
    wire [7:0]  event_count;
    wire        out_of_range;

    always @(posedge clk)
        if (!rst_n) begin
            enable     <= 1'b0;
            clear      <= 1'b0;
            coarse     <= 4'd0;
            threshold  <= 6'd0;
            hysteresis <= 4'd2;
            persist    <= 4'd0;
            settle     <= 4'd15;
        end else begin
            clear <= 1'b0;
            if (settle != 4'd0) settle <= settle - 4'd1;
            if (wr_en)
                case (addr)
                    3'd0: begin
                        {clear, enable} <= wdata[7:6];
                        coarse          <= wdata[3:0];
                        // Skip the readings taken while the chain length changes.
                        if (!enable || coarse != wdata[3:0]) settle <= 4'd15;
                    end
                    3'd1: threshold             <= wdata[5:0];
                    3'd2: {persist, hysteresis} <= wdata;
                    default: ;
                endcase
        end

    delay_sensor u_sensor (
        .clk(clk), .rst_n(rst_n), .enable(enable), .coarse(coarse),
        .sample(sample), .reached(reached));

    droop_detector u_detector (
        .clk(clk), .rst_n(rst_n), .enable(enable && settle == 4'd0), .clear(clear),
        .sample(sample), .reached(reached), .threshold(threshold), .hysteresis(hysteresis), .persist(persist),
        .code(code), .min_code(min_code), .event_count(event_count),
        .alert(alert), .out_of_range(out_of_range));

    always @*
        case (addr)
            3'd0:    rdata = {alert, enable, out_of_range, 1'b0, coarse};
            3'd1:    rdata = {2'b0, threshold};
            3'd2:    rdata = {persist, hysteresis};
            3'd3:    rdata = {2'b0, code};
            3'd4:    rdata = {2'b0, min_code};
            3'd5:    rdata = event_count;
            default: rdata = 8'd0;
        endcase
endmodule
