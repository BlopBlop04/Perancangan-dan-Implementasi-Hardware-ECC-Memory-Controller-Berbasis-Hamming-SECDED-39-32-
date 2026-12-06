# Simulasi dengan Icarus Verilog:  make sim
# Alternatif: ModelSim/Questa -> vlog rtl/*.v tb/*.v ; vsim -c tb_ecc_codec -do "run -all; quit"
SRC = rtl/ecc_encoder.v rtl/ecc_syndrome.v rtl/ecc_corrector.v rtl/ecc_decoder.v rtl/ecc_codec.v
TB  = tb/tb_ecc_codec.v

sim: $(SRC) $(TB)
	iverilog -g2005 -o sim.vvp $(SRC) $(TB)
	vvp sim.vvp
clean:
	rm -f sim.vvp
