// ============================================================================
// edge_shape.v —— 数字阈值整形 + 迟滞比较 + 上升沿检测
// ----------------------------------------------------------------------------
// 将 12bit ADC 采样值整形为 1bit 方波：
//   data >= THRESH+HYS -> 判为高；data <= THRESH-HYS -> 判为低。
// 迟滞区间 (THRESH-HYS, THRESH+HYS) 内保持原状态，可有效抑制噪声毛刺。
// 方波上升沿输出 1 个时钟周期的 rise 脉冲，供周期测频模块使用。
// ============================================================================
module edge_shape #(
    parameter [11:0] THRESH = 12'd2048,  // 判决阈值（0~4.096V 量程中点 ≈ 2.048V）
    parameter [11:0] HYS    = 12'd32     // 迟滞区间半宽（32 code ≈ 64mV）
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        dv,               // ADC 数据有效脉冲
    input  wire [11:0] data,             // 12bit 采样值
    output reg         rise              // 整形后方波上升沿脉冲
);

    reg level;                           // 整形后的方波电平

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            level <= 1'b0;
            rise  <= 1'b0;
        end else begin
            rise <= 1'b0;
            if (dv) begin
                if (!level && (data >= THRESH + HYS)) begin
                    level <= 1'b1;
                    rise  <= 1'b1;               // 检测到上升沿
                end else if (level && (data <= THRESH - HYS)) begin
                    level <= 1'b0;               // 检测到下降沿
                end
            end
        end
    end

endmodule
