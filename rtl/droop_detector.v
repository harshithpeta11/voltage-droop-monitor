`timescale 1ns / 1ps
// Turns each reading into a delay code and raises an alert when the code falls below a
// programmable threshold.
module droop_detector (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        enable,     // low: readings are ignored and the alert is off
    input  wire        clear,      // restarts min_code and event_count
    input  wire        sample,
    input  wire [31:0] reached,
    input  wire [5:0]  threshold,  // droop when code < threshold
    input  wire [3:0]  hysteresis, // recovered when code >= threshold + hysteresis
    input  wire [3:0]  persist,    // extra consecutive low readings needed before the alert
    output reg  [5:0]  code,       // taps reached, 0 to 32, by the slower of the last two edges
    output reg  [5:0]  min_code,
    output reg  [7:0]  event_count,
    output reg         alert,
    output reg         out_of_range
);
    integer    i;
    reg  [5:0] ones, ones_q;
    reg  [3:0] low_run;
    reg        fresh;

    // Counting ones, rather than finding the edge, tolerates a bubble near the edge.
    always @* begin
        ones = 6'd0;
        for (i = 0; i < 32; i = i + 1)
            ones = ones + {5'd0, reached[i]};
    end

    wire low       = code < threshold;
    wire recovered = {1'b0, code} >= {1'b0, threshold} + {3'b0, hysteresis};

    always @(posedge clk)
        if (!rst_n) begin
            ones_q       <= 6'd0;
            code         <= 6'd0;
            fresh        <= 1'b0;
            min_code     <= 6'd32;
            event_count  <= 8'd0;
            alert        <= 1'b0;
            out_of_range <= 1'b0;
            low_run      <= 4'd0;
        end else begin
            fresh <= sample && enable;
            if (sample) begin
                // Rising and falling edges differ by about one tap: use the slower.
                ones_q <= ones;
                code   <= (ones < ones_q) ? ones : ones_q;
            end

            if (!enable) begin
                alert        <= 1'b0;
                out_of_range <= 1'b0;
                low_run      <= 4'd0;
            end else if (fresh) begin
                out_of_range <= (code == 6'd0) || (code == 6'd32);
                if (code < min_code) min_code <= code;
                if (alert) begin
                    if (recovered) alert <= 1'b0;
                end else if (!low) begin
                    low_run <= 4'd0;
                end else if (low_run == persist) begin
                    alert   <= 1'b1;
                    low_run <= 4'd0;
                    if (event_count != 8'hff) event_count <= event_count + 8'd1;
                end else begin
                    low_run <= low_run + 4'd1;
                end
            end

            if (clear) begin
                min_code    <= 6'd32;
                event_count <= 8'd0;
            end
        end
endmodule
