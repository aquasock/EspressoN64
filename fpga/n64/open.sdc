create_clock -name clk50 -period 20.000 [get_ports {sys_clk}]
create_clock -name mclk -period 3.200 [get_nets {mclk}]
create_clock -name pclk -period 12.800 [get_nets {pclk}]
create_clock -name clk1x -period 33.333 [get_nets {clk1x}]
