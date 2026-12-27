`timescale 1ns / 1ps
// Simulation models of the two SKY130 cells in the sensor. Their delay follows the supply
// voltage, using the transistor-level results in spice/.
// The testbench must hold an instance of supply_model called "supply".
module supply_model;
    real    vdd;       // volts, driven by the testbench
    real    skew;      // 1.0 = typical chip, larger = slower
    real    inv_ns;    // delay of one inverter now
    real    v [0:13];
    real    d [0:13];
    integer i;

    initial begin
        `include "stage_delay.vh"
        vdd  = 1.8;
        skew = 1.0;
    end

    always @(vdd or skew) begin
        i = 0;
        while (i < 12 && vdd > v[i+1]) i = i + 1;
        inv_ns = skew * (d[i] + (vdd - v[i]) * (d[i+1] - d[i]) / (v[i+1] - v[i])) / 1000.0;
    end
endmodule

module sky130_fd_sc_hd__inv_1 (input wire A, output reg Y);
    always @(A) Y <= #(supply.inv_ns) ~A;
endmodule

module sky130_fd_sc_hd__mux4_1 (
    input wire A0, input wire A1, input wire A2, input wire A3,
    input wire S0, input wire S1, output reg X
);
    // Two of these are in the path. Together they stand for the launch flop and both
    // muxes, in units of one inverter delay. Falling edges are slower, as in spice/.
    parameter RISE = 4.4, FALL = 7.3;
    wire pick = S1 ? (S0 ? A3 : A2) : (S0 ? A1 : A0);
    always @(pick) X <= #(supply.inv_ns * (pick ? RISE : FALL)) pick;
endmodule
