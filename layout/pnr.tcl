# Placement and routing for layout/run.sh.
read_lef $::env(PLATFORM)/lef/sky130_fd_sc_hd.tlef
read_lef $::env(PLATFORM)/lef/sky130_fd_sc_hd_merged.lef
read_liberty $::env(PLATFORM)/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog build/layout/synth.v
link_design voltage_droop_monitor
create_clock -name clk -period 10 [get_ports clk]
set_clock_uncertainty 0.25 [get_clocks clk]
set_input_delay 2 -clock clk [get_ports {rst_n wr_en addr* wdata*}]
set_output_delay 2 -clock clk [all_outputs]
# The sensor's launch flop to sampling flops is the measurement, not a timing path.
set_false_path -through [get_pins {u_sensor.u_mux/X}]
initialize_floorplan -site unithd -die_area {0 0 125 125} -core_area {5.52 5.44 119.6 119.68}
source $::env(PLATFORM)/make_tracks.tcl
tapcell -distance 14 -tapcell_master sky130_fd_sc_hd__tapvpwrvgnd_1
add_global_connection -net VDD -pin_pattern {VPWR|VPB} -power
add_global_connection -net VSS -pin_pattern {VGND|VNB} -ground
set_voltage_domain -name CORE -power VDD -ground VSS
define_pdn_grid -name grid -voltage_domains CORE -pins met5
add_pdn_stripe -grid grid -layer met1 -width 0.48 -followpins
add_pdn_stripe -grid grid -layer met4 -width 1.6 -pitch 27.14 -offset 13.57
add_pdn_stripe -grid grid -layer met5 -width 1.6 -pitch 27.2 -offset 13.6
add_pdn_connect -grid grid -layers {met1 met4}
add_pdn_connect -grid grid -layers {met4 met5}
pdngen
source $::env(PLATFORM)/setRC.tcl
place_pins -hor_layers met3 -ver_layers met2
global_placement -density 0.65
estimate_parasitics -placement
set_max_fanout 12 [current_design]
buffer_ports -inputs
repair_design
detailed_placement
clock_tree_synthesis -root_buf sky130_fd_sc_hd__clkbuf_4 -buf_list sky130_fd_sc_hd__clkbuf_4
set_propagated_clock [all_clocks]
detailed_placement
estimate_parasitics -placement
repair_timing -hold
detailed_placement
check_placement -verbose
set_routing_layers -signal met1-met5 -clock met3-met5
global_route -guide_file build/layout/route.guide -allow_congestion
set_thread_count 2
detailed_route -output_drc build/layout/drc.rpt -droute_end_iter 40 -bottom_routing_layer met1 -top_routing_layer met5 -verbose 1
filler_placement {sky130_fd_sc_hd__fill_1 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_8}
estimate_parasitics -global_routing
puts "== TIMING"; report_worst_slack -max; report_worst_slack -min; report_tns
report_check_types -violators -max_slew -max_cap
puts "== AREA"; report_design_area
puts "== POWER"; report_power
write_def build/layout/voltage_droop_monitor.def
write_verilog build/layout/voltage_droop_monitor.v
exit
