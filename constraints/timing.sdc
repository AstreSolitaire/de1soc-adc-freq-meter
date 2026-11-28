# ============================================================================
# timing.sdc —— 时序约束（adc_freq_meter，DE1-SoC）
# ============================================================================
create_clock -name clk50 -period 20.000 [get_ports CLOCK_50]
derive_clock_uncertainty

# 异步输入：按键 / 拨码开关 / ADC 串行输出
set_false_path -from [get_ports {KEY[*]}]
set_false_path -from [get_ports {SW[*]}]
set_false_path -from [get_ports ADC_DOUT]

# 输出引脚相对内部时钟的路径不参与静态时序分析
set_false_path -to [get_ports {HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*]}]
set_false_path -to [get_ports {LEDR[*]}]
set_false_path -to [get_ports {ADC_CS_N ADC_SCLK ADC_DIN GPIO_SIG}]
