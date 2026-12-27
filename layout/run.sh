#!/bin/sh
# Synthesis, placement and routing with SKY130 cells. From the repository root:
#   ORFS=<clone of OpenROAD-flow-scripts> sh layout/run.sh
# Needs yosys and openroad. Tested with an older OpenROAD (commit f12e2f47).
set -e
export PLATFORM="$ORFS/flow/platforms/sky130hd"
LIB="$PLATFORM/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"
mkdir -p build/layout

# Hide low-power and probe cells from logic mapping.
python3 - "$LIB" build/layout/map.lib <<'P'
import re, sys
s = open(sys.argv[1]).read()
out, i = [], 0
for m in re.finditer(r'\n\s*cell \("?(\w+)"?\) \{', s):
    if re.search("lpflow|probe", m[1]):
        depth, j = 1, m.end()
        while depth:
            depth += (s[j] == "{") - (s[j] == "}")
            j += 1
        out.append(s[i:m.start()])
        i = j
open(sys.argv[2], "w").write("".join(out) + s[i:])
P

yosys -q -p "
  read_liberty -lib $LIB
  read_verilog rtl/delay_sensor.v rtl/droop_detector.v rtl/voltage_droop_monitor.v
  synth -flatten -top voltage_droop_monitor
  dfflibmap -liberty build/layout/map.lib
  abc -D 10000 -liberty build/layout/map.lib
  setundef -zero
  splitnets
  opt_clean
  hilomap -singleton -hicell sky130_fd_sc_hd__conb_1 HI -locell sky130_fd_sc_hd__conb_1 LO
  write_verilog -noattr -noexpr -nohex -nodec build/layout/synth.v"

openroad -exit layout/pnr.tcl | tee build/layout/pnr.log
