# run.do —— ModelSim 批处理仿真脚本
vlib work
vlog ../src/de1soc_top.v ../src/adc2308_spi.v ../src/edge_shape.v ../src/freq_period.v ../src/bin2bcd.v ../src/hex_disp.v ../src/sig_gen.v ltc2308_model.v tb_top.v
vsim -c tb_top
run -all
quit -f
