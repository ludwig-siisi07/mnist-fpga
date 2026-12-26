# 100 MHz clock.
create_clock -name clk -period 10.000 [get_ports clk]
# Out-of-context run: tell the timer the clock comes from a global clock buffer.
set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports clk]
