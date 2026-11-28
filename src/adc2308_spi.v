// ============================================================================
// adc2308_spi.v —— LTC2308 SPI 串行驱动模块（DE1-SoC 板载 ADC）
// ----------------------------------------------------------------------------
// 时序与 Terasic 官方 IP（adc_ltc2308.v，已在 DE1/DE2-SoC 系列板上验证）一致：
//   * CS_N 低电平选通；转换在 CS_N 上升沿启动（板上 CONVST 与 CS_N 相连），
//     CS 高电平保持 ≥ tCONV(max 1.6us)，确保下一帧转换完成；
//   * CS 拉低后等待 ≥ tCONV，帧首数据（MSB/前导位）即出现在 DOUT 上；
//   * SCLK 空闲为低电平，帧内第一个边沿必须是【上升沿】（否则 MSB 会丢失）；
//     每个 SCLK 上升沿采样 DOUT、锁存 DIN；下降沿时芯片移出下一位、
//     FPGA 更新下一位 DIN；
//   * 连续 16 个上升沿依次捕获 16bit：帧 = {前导 0, 3bit 通道号, 12bit 数据}
//     （对 12bit 直出行为，16 次捕获 = B11..B0 + 4 位循环/高阻位，调试可见）。
// 控制字 CFG_WORD = {S/D,O/S,S1,S0,UNI,SLP} = 6'b100010：
//   单端、通道 0（CH0-COM）、单极性（0~4.096V）、普通模式。
// SCLK ≈ 8.33MHz（<40MHz），帧周期约 5.7us（≈175KSPS）。
// ============================================================================
module adc2308_spi #(
    parameter [5:0]   CFG_WORD  = 6'b100010, // 单端/CH0/单极性/Nap
    parameter integer SCLK_HALF = 3,          // SCLK 半周期时钟数（3 -> SCLK=8.33MHz）
    parameter integer CONV_WAIT = 90,         // CS 低后等待转换完成（90*20ns=1.8us >= tCONV max 1.6us）
    parameter integer CS_HIGH   = 100         // 帧间 CS 高电平时间（100*20ns=2.0us >= tCONV）
)(
    input  wire        clk,        // 50MHz 系统时钟
    input  wire        rst_n,      // 全局复位（低有效）
    input  wire        dout,       // ADC_DOUT：LTC2308 串行数据输出（FPGA 输入）
    output reg         cs_n,       // ADC_CS_N：片选/转换启动
    output reg         sclk,       // ADC_SCLK：串行时钟（空闲低电平）
    output reg         din,        // ADC_DIN ：串行控制字输出
    output reg  [11:0] data,       // 最近一次转换的 12bit 结果
    output reg  [2:0]  ch_id,      // 帧中携带的通道号（应为 000，用于自检）
    output reg         dv,         // 数据有效脉冲（data/ch_id 更新时刻）
    output wire [15:0] dbg_frame   // 原始 16bit 帧内容（调试用）
);

    // 状态机
    localparam ST_IDLE = 3'd0,   // 上电空闲
               ST_CONV = 3'd1,   // CS 拉低：等待上一帧转换完成
               ST_BIT  = 3'd2,   // 移位 16 bit（上升沿采样）
               ST_END  = 3'd3,   // CS 拉高，锁存结果并启动下一帧转换
               ST_GAP  = 3'd4;   // 帧间隔（CS 高，等待转换完成）

    reg [2:0]  state;
    reg [7:0]  cnt;         // 通用等待计数器
    reg [4:0]  bit_i;       // 位计数 0..15
    reg [15:0] shreg;       // DOUT 移位寄存器（16bit 帧）
    reg [7:0]  sdi_shift;   // DIN 移位寄存器（6bit 控制字 + 2bit 填充）
    reg        half;        // 0：SCLK 低半周期；1：SCLK 高半周期

    // DOUT 输入先经两级寄存器同步（抑制亚稳态）
    reg  [1:0] dout_sync;
    wire       dout_s = dout_sync[1];

    wire [7:0] sdi_word = {CFG_WORD, 2'b00};   // MSB 先行移出

    assign dbg_frame = shreg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= ST_IDLE;
            cs_n      <= 1'b1;
            sclk      <= 1'b0;
            din       <= 1'b0;
            data      <= 12'd0;
            ch_id     <= 3'd0;
            dv        <= 1'b0;
            cnt       <= 8'd0;
            bit_i     <= 5'd0;
            shreg     <= 16'd0;
            sdi_shift <= 8'd0;
            half      <= 1'b0;
            dout_sync <= 2'b00;
        end else begin
            dout_sync <= {dout_sync[0], dout};
            dv        <= 1'b0;
            case (state)
                //------------------------------------------------------------
                // 空闲：CS 高、SCLK 低，随后进入帧循环
                //------------------------------------------------------------
                ST_IDLE: begin
                    cs_n  <= 1'b1;
                    sclk  <= 1'b0;
                    din   <= 1'b0;
                    cnt   <= 8'd0;
                    state <= ST_CONV;
                end
                //------------------------------------------------------------
                // CS 拉低（CONVST 有效）：上一帧转换此时已完成，
                // 帧首数据出现在 DOUT 上；SCLK 保持低，等待后开始移位
                //------------------------------------------------------------
                ST_CONV: begin
                    cs_n <= 1'b0;
                    sclk <= 1'b0;
                    din  <= sdi_word[7];            // S/D 位：第一个上升沿锁存
                    if (cnt == CONV_WAIT - 1) begin
                        cnt       <= 8'd0;
                        bit_i     <= 5'd0;
                        half      <= 1'b0;
                        sdi_shift <= sdi_word;
                        shreg     <= 16'd0;
                        state     <= ST_BIT;
                    end else begin
                        cnt <= cnt + 8'd1;
                    end
                end
                //------------------------------------------------------------
                // 16 个 SCLK 脉冲：
                //   低半周期结束 -> SCLK 拉高（上升沿）：采样 DOUT、芯片锁存 DIN
                //   高半周期结束 -> SCLK 拉低（下降沿）：芯片移出下一位，
                //                   FPGA 更新 DIN 为下一位
                //------------------------------------------------------------
                ST_BIT: begin
                    if (!half) begin
                        if (cnt == SCLK_HALF - 1) begin
                            cnt   <= 8'd0;
                            half  <= 1'b1;
                            sclk  <= 1'b1;                       // 上升沿
                            shreg <= {shreg[14:0], dout_s};      // 采样 DOUT
                        end else begin
                            cnt <= cnt + 8'd1;
                        end
                    end else begin
                        if (cnt == SCLK_HALF - 1) begin
                            cnt       <= 8'd0;
                            half      <= 1'b0;
                            sclk      <= 1'b0;                   // 下降沿
                            sdi_shift <= {sdi_shift[6:0], 1'b0};
                            din       <= sdi_shift[6];           // 下一位 DIN
                            if (bit_i == 5'd15) begin
                                state <= ST_END;
                            end else begin
                                bit_i <= bit_i + 5'd1;
                            end
                        end else begin
                            cnt <= cnt + 8'd1;
                        end
                    end
                end
                //------------------------------------------------------------
                // CS 拉高：锁存解析结果 {前导0, ch[2:0], data[11:0]}，
                // 同时（CONVST 上升沿）启动下一帧转换
                //------------------------------------------------------------
                ST_END: begin
                    cs_n  <= 1'b1;
                    sclk  <= 1'b0;
                    din   <= 1'b0;
                    data  <= shreg[11:0];
                    ch_id <= shreg[14:12];
                    dv    <= 1'b1;
                    cnt   <= 8'd0;
                    state <= ST_GAP;
                end
                //------------------------------------------------------------
                // 帧间隔：CS 高电平 ≥ tCONV，等待下一帧转换完成
                //------------------------------------------------------------
                ST_GAP: begin
                    if (cnt == CS_HIGH - 1) begin
                        cnt   <= 8'd0;
                        state <= ST_CONV;
                    end else begin
                        cnt <= cnt + 8'd1;
                    end
                end
                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
