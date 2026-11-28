// ============================================================================
// ltc2308_model.v —— LTC2308 行为级仿真模型（仅用于仿真）
// ----------------------------------------------------------------------------
// 简化假设：
//   * 固定配置为 CH0 单端单极性（忽略 DIN 内容）；
//   * CS_N 下降沿锁存输入电压码 vcode（对应"CS 下降沿采样"）；
//   * 忽略 1.6us 转换延时（驱动器在 CS 低后等 1.8us 才开始移位，时序兼容）；
//   * 输出帧 {1'b0, 3'b000, vcode[11:0]}，SCLK 下降沿后更新下一位，
//     FPGA 在 SCLK 上升沿采样。
// ============================================================================
module ltc2308_model (
    input  wire        cs_n,
    input  wire        sclk,
    input  wire        din,       // 未使用
    input  wire [11:0] vcode,     // 虚拟输入电压对应的 12bit 码值
    output reg         dout
);

    reg [15:0] frame;
    reg [4:0]  idx;
    wire [4:0] bsel = (idx < 5'd15) ? (5'd14 - idx) : 5'd0;

    // CS 下降沿：采样并组帧，前导 0 立即有效（对应 1st SCLK 上升沿）
    always @(negedge cs_n) begin
        frame <= {1'b0, 3'b000, vcode};
        idx   <= 5'd0;
        dout  <= 1'b0;
    end

    // CS 上升沿：总线释放（Hi-Z，仿真中按 0 处理）
    always @(posedge cs_n) begin
        dout <= 1'b0;
    end

    // SCLK 下降沿：移出下一位
    always @(negedge sclk) begin
        if (!cs_n) begin
            idx  <= idx + 5'd1;
            dout <= frame[bsel];
        end
    end

endmodule
