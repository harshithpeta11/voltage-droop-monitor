# Runs the testbench in Vivado's simulator. The sensor is made of SKY130 cells, so there is
# no FPGA implementation.
# From the repository root: vivado -mode batch -source scripts/vivado.tcl
create_project voltage_droop_monitor vivado -part xc7a35tcpg236-1 -force
add_files [list rtl/delay_sensor.v rtl/droop_detector.v rtl/voltage_droop_monitor.v]
add_files -fileset sim_1 [list tb/sky130_sim.v tb/tb_voltage_droop_monitor.v]
set_property include_dirs [file normalize tb] [get_filesets sim_1]
set_property top tb_voltage_droop_monitor [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value all -objects [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation
close_sim
puts "SCRIPT FINISHED"
