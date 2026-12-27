# make test: Icarus Verilog.  make wave: also writes droop.vcd and opens GTKWave.
SRC := rtl/delay_sensor.v rtl/droop_detector.v rtl/voltage_droop_monitor.v \
       tb/sky130_sim.v tb/tb_voltage_droop_monitor.v
SEED ?= 1

build/sim.vvp: $(SRC) tb/stage_delay.vh
	@mkdir -p build
	iverilog -g2005 -Wall -I tb -s tb_voltage_droop_monitor -o $@ $(SRC)

test: build/sim.vvp
	cd build && vvp sim.vvp +seed=$(SEED)

wave: build/sim.vvp
	cd build && vvp sim.vvp +vcd && gtkwave droop.vcd

clean:
	rm -rf build vivado

.PHONY: test wave clean
