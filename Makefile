# Simulasi dengan Icarus Verilog:
#   make sim      -> tes codec (Raden)
#   make sim_top  -> tes integrasi controller + memori + injector + codec (Bhaskara)
#   make sim_e2e  -> verifikasi end-to-end terarah + acak + monitor protokol (Raden)
# Alternatif: ModelSim/Questa -> vlog rtl/*.v tb/*.v ; vsim -c tb_ecc_codec -do "run -all; quit"
SRC = rtl/ecc_encoder.v rtl/ecc_syndrome.v rtl/ecc_corrector.v rtl/ecc_decoder.v rtl/ecc_codec.v
TB  = tb/tb_ecc_codec.v

TOP_SRC = $(SRC) rtl/ecc_mem.v rtl/ecc_error_injector.v rtl/ecc_ctrl.v rtl/ecc_top.v
TOP_TB  = tb/tb_ecc_top.v
E2E_TB  = tb/tb_ecc_top_e2e.v

sim: $(SRC) $(TB)
	iverilog -g2005 -o sim.vvp $(SRC) $(TB)
	vvp sim.vvp

sim_top: $(TOP_SRC) $(TOP_TB)
	iverilog -g2005 -o sim_top.vvp $(TOP_SRC) $(TOP_TB)
	vvp sim_top.vvp

sim_e2e: $(TOP_SRC) $(E2E_TB)
	iverilog -g2005 -o sim_e2e.vvp $(TOP_SRC) $(E2E_TB)
	vvp sim_e2e.vvp

clean:
	rm -f sim.vvp sim_top.vvp sim_e2e.vvp
