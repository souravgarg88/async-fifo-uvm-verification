# Run with a UVM-capable simulator. Examples:
#   make vcs      (Synopsys VCS)
#   make questa   (Siemens Questa/ModelSim)
#   make xrun     (Cadence Xcelium)
UVM_HOME ?= $(UVM_HOME)
FILELIST  = filelist.f

vcs:
	vcs -sverilog -ntb_opts uvm -f $(FILELIST) -o simv && ./simv

questa:
	vlib work && vlog -sv -f $(FILELIST) && vsim -c top -do "run -all; quit"

xrun:
	xrun -uvm -f $(FILELIST)

clean:
	rm -rf simv* csrc work transcript *.log
