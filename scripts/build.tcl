# Synthesis and implementation, out of context. From the build/ folder:
#   vivado -mode batch -source ../scripts/build.tcl
set root [file dirname [file dirname [file normalize [info script]]]]
foreach f [glob $root/mem/*.mem] { file copy -force $f . }

read_mem [glob *_weights.mem *_biases.mem]
foreach f {mac rom ram mnist_top} { read_vhdl -vhdl2008 $root/vhdl/$f.vhd }
read_xdc -mode out_of_context $root/scripts/clock.xdc

synth_design -top mnist_top -part xc7z020clg400-1 -mode out_of_context
report_utilization -file utilization_synth.rpt
opt_design
place_design
route_design

report_utilization -file utilization.rpt
report_timing_summary -file timing.rpt
report_drc -file drc.rpt
write_checkpoint -force mnist_routed.dcp
write_vhdl -mode funcsim -force netlist.vhd
