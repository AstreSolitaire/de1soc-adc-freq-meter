// ============================================================================
// de1soc_top.v —— 模数转换控制及鉴频 实验顶层（DE1-SoC）
// ----------------------------------------------------------------------------
// 系统结构：
//   sig_gen(开关调频方波) --> JP1 GPIO_0[0] --杜邦线--> ADC_IN0
//   ADC_IN0 -> LTC2308 --> adc2308_spi(12bit 采样) -> edge_shape(阈值整形)
//           -> freq_period(周期测频) -> bin2bcd -> hex_disp(数码管显示 Hz)
//   KEY0：全局异步复位（清空 ADC 状态机/边沿寄存器/测频计数器/显示寄存器）
//
// LED 指示：
//   LEDR[0]  心跳灯（1Hz 翻转，指示系统时钟运行）
//   LEDR[1]  测量有效（最近一次测频成功且未溢出时点亮）
//   LEDR[2]  溢出指示（频率 > 999999Hz）
//   LEDR[5:3]帧中通道号（正常应为 000 = CH0）
// ============================================================================
module de1soc_top #(
    parameter integer M_PERIODS    = 16,               // 周期测频平均周期数
    parameter [26:0] TIMEOUT_CYC   = 27'd67_108_864    // 无信号超时
)(
    input  wire        CLOCK_50,
    input  wire [3:0]  KEY,          // 按下为低电平；KEY0 = 全局复位
    input  wire [9:0]  SW,           // SW[9:0] 设定测试方波频率
    output wire [9:0]  LEDR,
    output wire [6:0]  HEX0,
    output wire [6:0]  HEX1,
    output wire [6:0]  HEX2,
    output wire [6:0]  HEX3,
    output wire [6:0]  HEX4,
    output wire [6:0]  HEX5,
    output wire        ADC_CS_N,
    output wire        ADC_SCLK,
    output wire        ADC_DIN,
    input  wire        ADC_DOUT,
    output wire        GPIO_SIG      // JP1(GPIO0) 引脚：测试方波输出（PIN_AC18）
);

    //--------------------------------------------------------------------------
    // 复位：按键异步复位、同步释放（异步断言/同步释放）
    //--------------------------------------------------------------------------
    wire rst_raw_n = KEY[0];
    reg  [1:0] rst_sync;
    always @(posedge CLOCK_50 or negedge rst_raw_n) begin
        if (!rst_raw_n) rst_sync <= 2'b00;
        else            rst_sync <= {rst_sync[0], 1'b1};
    end
    wire rst_n = rst_sync[1];

    //--------------------------------------------------------------------------
    // LTC2308 SPI 驱动（自由运行，约 174KSPS）
    //--------------------------------------------------------------------------
    wire [11:0] adc_data;
    wire [2:0]  adc_ch;
    wire        adc_dv;

    wire [15:0] dbg_frame;

    adc2308_spi u_adc (
        .clk       (CLOCK_50),
        .rst_n     (rst_n),
        .dout      (ADC_DOUT),
        .cs_n      (ADC_CS_N),
        .sclk      (ADC_SCLK),
        .din       (ADC_DIN),
        .data      (adc_data),
        .ch_id     (adc_ch),
        .dv        (adc_dv),
        .dbg_frame (dbg_frame)
    );

    //--------------------------------------------------------------------------
    // 阈值整形与上升沿检测
    //--------------------------------------------------------------------------
    wire adc_rise;

    edge_shape #(
        .THRESH (12'd2048),
        .HYS    (12'd128)
    ) u_shape (
        .clk   (CLOCK_50),
        .rst_n (rst_n),
        .dv    (adc_dv),
        .data  (adc_data),
        .rise  (adc_rise)
    );

    //--------------------------------------------------------------------------
    // 周期测频
    //--------------------------------------------------------------------------
    wire [19:0] freq_hz;
    wire        freq_valid;
    wire        freq_ovf;

    freq_period #(
        .M       (M_PERIODS),
        .TIMEOUT (TIMEOUT_CYC)
    ) u_freq (
        .clk      (CLOCK_50),
        .rst_n    (rst_n),
        .edge_in  (adc_rise),
        .freq_hz  (freq_hz),
        .valid    (freq_valid),
        .overflow (freq_ovf)
    );

    //--------------------------------------------------------------------------
    // 二进制 -> BCD -> 数码管
    //--------------------------------------------------------------------------
    wire [23:0] digits;

    bin2bcd u_bcd (
        .clk    (CLOCK_50),
        .rst_n  (rst_n),
        .start  (freq_valid),
        .value  (freq_hz),
        .digits (digits),
        .done   ()                // 转换仅需 20 个时钟，结果立即被显示模块使用
    );

    wire dbg = ~KEY[1];                  // 按住 KEY1 进入调试显示（HEX 显示原始帧）

    hex_disp u_disp (
        .digits    (digits),
        .dbg       (dbg),
        .dbg_frame (dbg_frame),
        .hex5   (HEX5),
        .hex4   (HEX4),
        .hex3   (HEX3),
        .hex2   (HEX2),
        .hex1   (HEX1),
        .hex0   (HEX0)
    );

    //--------------------------------------------------------------------------
    // 板载测试方波发生器（输出到 JP1，需杜邦线外接 ADC_IN0 验证）
    //--------------------------------------------------------------------------
    sig_gen u_gen (
        .clk    (CLOCK_50),
        .rst_n  (rst_n),
        .sw     (SW),
        .sq_out (GPIO_SIG)
    );

    //--------------------------------------------------------------------------
    // LED 指示
    //--------------------------------------------------------------------------
    reg        hb;
    reg [31:0] hb_cnt;
    always @(posedge CLOCK_50 or negedge rst_n) begin
        if (!rst_n) begin
            hb     <= 1'b0;
            hb_cnt <= 32'd0;
        end else if (hb_cnt == 32'd25_000_000) begin
            hb_cnt <= 32'd0;
            hb     <= ~hb;               // 1Hz 心跳
        end else begin
            hb_cnt <= hb_cnt + 32'd1;
        end
    end

    reg led_ok, led_ovf;
    always @(posedge CLOCK_50 or negedge rst_n) begin
        if (!rst_n) begin
            led_ok  <= 1'b0;
            led_ovf <= 1'b0;
        end else if (freq_valid) begin
            led_ok  <= ~freq_ovf;
            led_ovf <= freq_ovf;
        end
    end

    assign LEDR = {4'b0000, adc_ch, led_ovf, led_ok, hb};

endmodule
