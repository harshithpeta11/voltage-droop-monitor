`timescale 1ns / 1ps
// Launches an edge into an inverter chain and samples, one clock later, how far it got.
// Low supply -> slow inverters -> fewer taps reached.
//
//   launch --> 48 inverters --> 240 inverters, tapped every 16 --> 16:1 mux --> 64 inverters
//                                               (coarse)                      tap every 2nd
//
// The next edge is launched only after this one has reached the last tap. Two edges in the
// chain would look like a healthy reading when the supply collapses.
module delay_sensor (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        enable,
    input  wire [3:0]  coarse,   // adds 16 x coarse inverters
    output reg         sample,   // high for one clock with each new reading
    output reg  [31:0] reached   // bit i = 1: the edge had passed tap i
);
    localparam FIXED = 48, COARSE = 240, FINE = 64;

    // Each stage has its own wire. One long vector would make simulation very slow.
    wire [15:0] sel;
    wire [3:0]  m;
    wire        fine_in;
    wire [31:0] tap;
    reg         launch;
    reg  [1:0]  phase;
    reg  [31:0] sampled;
    genvar i;

    generate
        for (i = 0; i < FIXED + COARSE; i = i + 1) begin : g_coarse
            (* keep = "true" *) wire a;
            (* keep = "true" *) wire y;
            if (i == 0) begin : g_a assign a = launch; end
            else        begin : g_a assign a = g_coarse[i-1].y; end
            (* keep = "true" *) sky130_fd_sc_hd__inv_1 u (.A(a), .Y(y));
        end
        for (i = 0; i < 16; i = i + 1) begin : g_sel
            assign sel[i] = g_coarse[FIXED - 1 + 16*i].y;
        end
        for (i = 0; i < 4; i = i + 1) begin : g_mux
            (* keep = "true" *) sky130_fd_sc_hd__mux4_1 u (
                .A0(sel[4*i]), .A1(sel[4*i+1]), .A2(sel[4*i+2]), .A3(sel[4*i+3]),
                .S0(coarse[0]), .S1(coarse[1]), .X(m[i]));
        end
        for (i = 0; i < FINE; i = i + 1) begin : g_fine
            (* keep = "true" *) wire a;
            (* keep = "true" *) wire y;
            if (i == 0) begin : g_a assign a = fine_in; end
            else        begin : g_a assign a = g_fine[i-1].y; end
            (* keep = "true" *) sky130_fd_sc_hd__inv_1 u (.A(a), .Y(y));
            if (i % 2 == 1) begin : g_tap assign tap[i/2] = y; end
        end
    endgenerate
    (* keep = "true" *) sky130_fd_sc_hd__mux4_1 u_mux (
        .A0(m[0]), .A1(m[1]), .A2(m[2]), .A3(m[3]),
        .S0(coarse[2]), .S1(coarse[3]), .X(fine_in));

    localparam LAUNCH = 2'd0, CAPTURE = 2'd1, COMPARE = 2'd2;

    // A tap can be caught mid-edge. It has a full clock to settle before COMPARE uses it.
    always @(posedge clk)
        sampled <= tap;

    always @(posedge clk)
        if (!rst_n) begin
            phase   <= LAUNCH;
            launch  <= 1'b0;
            sample  <= 1'b0;
            reached <= 32'd0;
        end else begin
            sample <= 1'b0;
            case (phase)
                LAUNCH:
                    if (sampled[31] == launch) begin
                        if (enable) begin
                            launch <= ~launch;
                            phase  <= CAPTURE;
                        end
                    end else begin
                        // Still travelling after three clocks: report no taps reached.
                        reached <= 32'd0;
                        sample  <= 1'b1;
                    end
                CAPTURE: phase <= COMPARE;
                default: begin
                    // The launched level alternates, so compare rather than test for 1.
                    reached <= ~(sampled ^ {32{launch}});
                    sample  <= 1'b1;
                    phase   <= LAUNCH;
                end
            endcase
        end
endmodule
