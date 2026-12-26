# Run the testbench in xsim. From the build/ folder:
#   vivado -mode batch -source ../scripts/sim.tcl                      (VHDL sources)
#   vivado -mode batch -source ../scripts/sim.tcl -tclargs netlist     (after build.tcl, 1 image)
set root [file dirname [file dirname [file normalize [info script]]]]
set bin [file join $::env(XILINX_VIVADO) bin]
foreach f [glob $root/mem/*.mem] { file copy -force $f . }

proc run {tool args} {
    global bin
    set status [catch {exec [file join $bin $tool.bat] {*}$args 2>@1} out]
    puts $out
    if {$status} { error "$tool failed" }
    return $out
}

if {[lindex $argv 0] eq "netlist"} {
    run xvhdl --2008 netlist.vhd $root/vhdl/tb_mnist.vhd
    # Passed in a file because Windows batch files split arguments at '='.
    set f [open xelab_netlist.f w]
    puts $f "-generic_top N_IMAGES=1"
    close $f
    run xelab tb_mnist -s tb_netlist -f xelab_netlist.f
    set out [run xsim tb_netlist -R]
} else {
    foreach f {mac rom ram mnist_top tb_mnist} { run xvhdl --2008 $root/vhdl/$f.vhd }
    run xelab tb_mnist -s tb_rtl
    set out [run xsim tb_rtl -R]
}

if {[string first "PASS:" $out] < 0 || [string first "FAIL:" $out] >= 0} {
    puts "SIMULATION FAILED"
    exit 1
}
puts "SIMULATION PASSED"
