`timescale 1ns / 1ps
// Drives the supply voltage, checks the detector every clock against a separate model, and
// checks each feature with directed droops and then random ones.
module tb_voltage_droop_monitor;
    reg        clk = 1'b0, rst_n = 1'b0, wr_en = 1'b0;
    reg  [2:0] addr = 3'd3;
    reg  [7:0] wdata = 8'd0;
    wire [7:0] rdata;
    wire       alert;

    integer errors = 0, checks = 0, droops = 0, alerts = 0;
    integer i, n, mv, code, last, trip, nominal, cycles, seed, thr, seen;
    integer file;

    voltage_droop_monitor dut (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .addr(addr), .wdata(wdata),
        .rdata(rdata), .alert(alert));

    supply_model supply ();

    always #5 clk = ~clk;   // 100 MHz

    task check(input ok, input [8*48-1:0] what);
        begin
            checks = checks + 1;
            if (!ok) begin
                errors = errors + 1;
                if (errors <= 20) $display("FAIL at %0t ns: %0s", $time, what);
            end
        end
    endtask

    task write(input [2:0] a, input [7:0] d);
        begin
            @(negedge clk); wr_en = 1'b1; addr = a; wdata = d;
            @(negedge clk); wr_en = 1'b0;
        end
    endtask

    task read(input [2:0] a, output integer value);
        begin
            @(negedge clk); addr = a;
            #1 value = rdata;
        end
    endtask

    task volts(input integer millivolts, input integer clocks);
        begin
            @(posedge clk); #1 supply.vdd = millivolts / 1000.0;
            repeat (clocks) @(posedge clk);
        end
    endtask

    // Raise the chain length until the code is at most 26, leaving room for overshoot.
    task calibrate;
        begin : search
            for (i = 0; i < 16; i = i + 1) begin
                write(3'd0, 8'hC0 | i);
                repeat (30) @(posedge clk);
                read(3'd3, code);
                if (code <= 26) disable search;
            end
        end
    endtask

    // ---- Model of the detector, stepped every clock from the sensor's readings ----
    integer m_code, m_low, m_min, m_events, m_ones, m_prev, k;
    reg     m_alert, m_fresh, m_en;
    always @(posedge clk) begin
        m_en = dut.enable && dut.settle == 0;
        m_ones = 0;
        for (k = 0; k < 32; k = k + 1) if (dut.reached[k]) m_ones = m_ones + 1;
        if (!rst_n) begin
            m_code = 0; m_prev = 0; m_low = 0; m_min = 32; m_events = 0;
            m_alert = 0; m_fresh = 0;
        end else begin
            if (!m_en) begin
                m_alert = 0; m_low = 0;
            end else if (m_fresh) begin
                if (m_code < m_min) m_min = m_code;
                if (m_alert) begin
                    if (m_code >= {26'd0, dut.threshold} + {28'd0, dut.hysteresis}) m_alert = 0;
                end else begin
                    m_low = (m_code < dut.threshold) ? m_low + 1 : 0;
                    if (m_low > dut.persist) begin
                        m_alert = 1;
                        m_low = 0;
                        if (m_events < 255) m_events = m_events + 1;
                    end
                end
            end
            if (dut.clear) begin m_min = 32; m_events = 0; end
            m_fresh = dut.sample && m_en;
            if (dut.sample) begin
                m_code = (m_ones > m_prev) ? m_prev : m_ones;
                m_prev = m_ones;
            end
        end
        #1;
        check(alert === m_alert, "alert differs from model");
        check(dut.code === m_code, "code differs from model");
        check(dut.min_code === m_min, "min_code differs from model");
        check(dut.event_count === m_events, "event_count differs from model");
    end

    always @(posedge alert) alerts = alerts + 1;

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("droop.vcd");
            $dumpvars(1, tb_voltage_droop_monitor);
            $dumpvars(1, dut);
            $dumpvars(0, supply);
        end
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        repeat (4) @(posedge clk);
        @(negedge clk) rst_n = 1'b1;

        // 1. Calibration at 1.80 V, for slow, fast and typical chips.
        for (n = 0; n < 3; n = n + 1) begin
            supply.skew = (n == 0) ? 1.60 : (n == 1) ? 0.70 : 1.0;
            calibrate;
            $display("Chip speed x%0.2f: coarse = %0d, code at 1.80 V = %0d", supply.skew, dut.coarse, code);
            check(code >= 18 && code <= 26, "calibration did not centre the code");
        end
        nominal = code;

        // 2. The code falls with voltage.
        file = $fopen("code_vs_voltage.csv", "w");
        $fdisplay(file, "vdd_mv,code");
        last = 33;
        for (mv = 1900; mv >= 1400; mv = mv - 10) begin
            volts(mv, 16);
            read(3'd3, code);
            $fdisplay(file, "%0d,%0d", mv, code);
            check(code <= last, "code rose while voltage fell");
            last = code;
        end
        $fclose(file);
        check(nominal - last >= 12, "code range too small");

        // 3. Each threshold trips at its own voltage: programmable.
        write(3'd2, 8'h02);
        last = 9999;
        for (n = 2; n <= 14; n = n + 3) begin
            volts(1800, 16);
            write(3'd1, nominal - n);
            trip = 0;
            for (mv = 1800; mv >= 1400 && trip == 0; mv = mv - 5) begin
                volts(mv, 16);
                if (alert) trip = mv;
            end
            read(3'd3, code);
            $display("Threshold %0d: alert at %0d mV", nominal - n, trip);
            check(trip != 0 && trip < last, "trip voltage did not follow threshold");
            check(code < nominal - n, "alert without a low code");
            last = trip;
        end

        // 4. Latency of a 200 mV step.
        volts(1800, 20);
        write(3'd1, nominal - 6);
        volts(1600, 0);
        cycles = 0;
        while (!alert && cycles < 50) begin @(posedge clk); #2 cycles = cycles + 1; end
        $display("Alert %0d clocks after a 200 mV step", cycles);
        check(cycles <= 10, "alert too slow");

        // 5. Hysteresis: a partial recovery does not end the alert, a full one does.
        write(3'd2, 8'h04);
        volts(1800, 20);
        check(!alert, "alert did not clear");
        volts(1600, 16);
        for (mv = 1605; mv <= 1800; mv = mv + 5) begin
            volts(mv, 16);
            read(3'd3, code);
            check(alert == (code < nominal - 2), "hysteresis wrong");
        end

        // 6. Persistence: short droops are ignored, long ones are not.
        write(3'd2, 8'h42);
        write(3'd0, 8'hC0 | dut.coarse);
        volts(1800, 16);
        volts(1600, 3);
        volts(1800, 16);
        read(3'd5, code);  check(code == 0, "short droop was counted");
        volts(1600, 30);
        volts(1800, 16);
        read(3'd5, code);  check(code == 1, "long droop was not counted");
        read(3'd4, code);  check(code < nominal - 6, "min_code missed the droop");

        // 7. Clear, disable and recalibration raise no alert.
        write(3'd0, 8'hC0 | dut.coarse);
        repeat (2) @(posedge clk);
        read(3'd5, code);  check(code == 0, "event_count did not clear");
        write(3'd2, 8'h02);
        alerts = 0;
        write(3'd0, 8'h00 | dut.coarse);
        repeat (10) @(posedge clk);
        write(3'd0, 8'h40 | dut.coarse);
        repeat (40) @(posedge clk);
        write(3'd0, 8'h40 | (dut.coarse - 4'd1));
        repeat (40) @(posedge clk);
        write(3'd0, 8'h40 | (dut.coarse + 4'd1));
        repeat (40) @(posedge clk);
        check(alerts == 0, "false alert on enable or recalibration");

        // 8. A collapse raises the alert and holds it, however deep and however sudden.
        write(3'd1, nominal - 6);
        for (mv = 1550; mv >= 1000; mv = mv - 10) begin
            volts(1800, 40);
            check(!alert, "alert did not clear after collapse");
            volts(mv, 16);
            seen = 1;
            repeat (100) begin @(posedge clk); #2 if (!alert) seen = 0; end
            check(seen == 1, "alert dropped during a collapse");
        end
        read(3'd0, code);
        check(code[5], "out_of_range not set at 1.0 V");
        volts(1800, 40);

        // 9. Event counter stops at 255.
        write(3'd0, 8'hC0 | dut.coarse);
        for (n = 0; n < 260; n = n + 1) begin volts(1600, 14); volts(1800, 14); end
        read(3'd5, code);  check(code == 255, "event_count did not saturate");

        // 10. Random droops and settings.
        for (n = 0; n < 500; n = n + 1) begin
            volts(1800, 16);
            thr = nominal - 3 - $unsigned($random(seed)) % 8;
            write(3'd1, thr);
            write(3'd2, {2'b0, 2'b11 & $random(seed), 2'b0, 2'b11 & $random(seed)});
            volts(1800, 16);
            // Hysteresis may not reach past the calibrated code, or the alert could never end.
            check(!alert || thr + dut.hysteresis > nominal, "alert stuck at 1.80 V");
            alerts = 0;
            volts(1500 + $unsigned($random(seed)) % 300, 24);
            read(3'd3, code);
            seen = alert || alerts > 0;
            check(seen == (code < thr), "random droop: wrong decision");
            if (code < thr) droops = droops + 1;
        end

        $display("%0d checks, %0d random droops caught, %0d errors", checks, droops, errors);
        if (errors == 0) $display("PASS"); else $display("FAIL");
        $finish;
    end

    initial begin
        #2_000_000 $display("FAIL: timeout");
        $finish;
    end
endmodule
