# Programmable digital voltage droop monitor

A Verilog block that watches its own supply voltage. It times an edge through a chain of SKY130 inverters, which slow down as the supply drops, and raises `alert` when the reading falls below a programmable threshold.

## How it works

```text
          +-- 48 inverters -- 240 inverters, 16:1 mux -- 64 inverters, 32 taps
 launch --+                       (coarse)                      |
                                                       sampled 10 ns later
                                                                |
                          alert <-- threshold, hysteresis <-- count taps = code
```

- **Code:** the number of taps the edge reached in one 100 MHz clock, 0 to 32. Lower voltage gives a lower code.
- **Calibration:** `coarse` sets the chain length, so slow and fast chips both start near the same code. Raise it from 0 until the code at the normal supply is 26 or less.
- **One edge at a time:** a new edge starts only after the last one has left the chain, so there is a reading every 3 clocks. With several edges in the chain, a deep collapse can look healthy.
- **Edge pairs:** rising and falling edges travel at slightly different speeds, so the code uses the slower of the last two.

## Registers

| Address | Write | Read |
|---|---|---|
| 0 | bit 7 clear, bit 6 enable, bits 3:0 coarse | bit 7 alert, bit 6 enable, bit 5 out of range, bits 3:0 coarse |
| 1 | threshold | threshold |
| 2 | bits 7:4 persist, bits 3:0 hysteresis | same |
| 3 | | code |
| 4 | | lowest code seen |
| 5 | | number of alerts, stops at 255 |

The alert starts after `persist` + 1 consecutive readings below `threshold`, and ends at `threshold` + `hysteresis`. Keep that sum at or below the calibrated code, or the alert cannot end.

## Results

![Inverter delay and sensor code against supply voltage](spice/results.png)

**Transistor level (ngspice, typical chip, 25 °C, coarse = 8)**

| Supply | 1.80 V | 1.75 V | 1.70 V | 1.65 V | 1.60 V |
|---|---|---|---|---|---|
| Code | 23 | 17 | 11 | 4 | 0 |

That is about 8 mV per code. Below about 1.6 V the code stays at 0 and the alert stays on.

**Testbench:** 208,146 checks in Icarus Verilog and 207,402 in Vivado 2024.1, 0 errors in both. The counts differ because the simulators treat fractions of a picosecond differently. It covers calibration of slow, typical and fast chips, five thresholds, hysteresis, persistence, sudden collapses down to 1.0 V, and 500 random supply steps. The alert came 4 clocks after a 200 mV step in Icarus Verilog and 5 in Vivado.

**Layout (yosys and OpenROAD, typical corner, 1.80 V)**

| | |
|---|---|
| Clock | 100 MHz, worst setup slack 3.95 ns, worst hold slack 0.20 ns |
| Die | 125 x 125 um, 63% utilization |
| Routing violations | 0 |
| Estimated power | 1.1 mW |

## Limits

- Nothing has been fabricated or measured.
- The transistor simulations use an estimated 1.5 fF per wire, not wires extracted from the layout.
- The layout has not been through LVS or signoff DRC, and timing was checked at one corner only.
- The clock is assumed steady. A droop that also slows the clock would be partly hidden.
- Each reading averages the supply over 10 ns in every 30 ns, so a droop shorter than about 20 ns can be missed.
- The simulation slows the inverter chain at low voltage but not the control logic.

## Run it

```sh
make test      # Icarus Verilog
make wave      # the same, then GTKWave
```

With Vivado's simulator, from the repository root:

```sh
vivado -mode batch -source scripts/vivado.tcl
```

`spice/characterize.py` and `layout/run.sh` repeat the transistor simulations and the layout. Each file says what it needs.

## Files

- `rtl/delay_sensor.v`: inverter chain and sampling
- `rtl/droop_detector.v`: code, threshold, hysteresis, persistence and counters
- `rtl/voltage_droop_monitor.v`: top level and registers
- `tb/`: testbench, and cell models whose delay follows the supply
- `spice/`: transistor-level script and results
- `layout/`: synthesis, placement and routing
