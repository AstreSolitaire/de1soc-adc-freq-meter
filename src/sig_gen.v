// ============================================================================
// sig_gen.v —— 板载测试方波信号发生器（独立 always 块实现）
// ----------------------------------------------------------------------------
// 用开关 SW[9:0] 设定半周期长度，输出方波到 JP1(GPIO0) 的一个引脚，
// 用杜邦线外接到 ADC 输入端 ADC_IN0，即可用"自己产生的方波"验证鉴频程序。
//
//   半周期 = (SW+1) * 2000 个 50MHz 时钟
//   频率   f = 50MHz / (2 * (SW+1) * 2000) = 12500 / (SW+1)  Hz
//
// 常用档位：SW=0 -> 12500Hz，1 -> 6250Hz，3 -> 3125Hz，4 -> 2500Hz，
//           11 -> 1042Hz，24 -> 500Hz，49 -> 250Hz，124 -> 100Hz，249 -> 50Hz
// ============================================================================
module sig_gen (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [9:0]  sw,
    output reg         sq_out
);

    wire [10:0] sw_p1 = sw + 11'd1;
    wire [31:0] half_full = sw_p1 * 32'd2000;      // 半周期时钟数（<=2.048e6）
    wire [20:0] half = half_full[20:0];

    reg [20:0] cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt    <= 21'd0;
            sq_out <= 1'b0;
        end else begin
            if (cnt >= half - 21'd1) begin
                cnt    <= 21'd0;
                sq_out <= ~sq_out;      // 独立的方波产生逻辑
            end else begin
                cnt <= cnt + 21'd1;
            end
        end
    end

endmodule
