# maze_chase.sdc -- timing constraints for Quartus
# Tells Quartus the board clock is 50 MHz (20 ns), so it lays out the design
# to meet that speed and warns you in the Timing Analyzer if it can't.

create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]
derive_clock_uncertainty
