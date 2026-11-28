// ============================================================================
// freq_period.v —— 周期测频法鉴频模块（核心）
// ----------------------------------------------------------------------------
// 原理：测量被测信号连续 M 个周期的总时间（以 50MHz 时钟计数），
//       再做除法得到频率：
//           f = M * f_clk / T_acc = 800MHz / T_acc      （f_clk=50MHz, M=16）
// 相比"固定闸门+计数边沿"的测频法，测周期法在低频段量化误差更小：
//   闸门法误差 ~ 1Hz（满量程固定），周期法相对误差 ~ Ts/(M*T)（Ts 为采样间隔）。
//
// 流程：
//   1) 第一个上升沿只作为测量窗口起点（不累计）；
//   2) 之后每检测到一个上升沿，把该周期计数 cur_cnt 累加进 acc，直到累计 M 个周期；
//   3) 顺序除法器（移位相减，30 个时钟）计算 f = K/T_acc，并四舍五入；
//   4) 输出 freq_hz（Hz，20bit）+ valid 脉冲；超过 999999 置 overflow。
// 保护：
//   - 周期 < MIN_P 视为噪声毛刺，丢弃重新计时；
//   - 连续 TIMEOUT 个时钟（默认 1.34s）无上升沿 => 判定无信号，输出 0Hz。
// ============================================================================
module freq_period #(
    parameter integer M          = 16,          // 平均的周期个数（<=32）
    parameter [26:0]  TIMEOUT    = 27'd67_108_864, // 无信号超时（2^26 周期 ≈ 1.34s）
    parameter integer MIN_P      = 2000         // 最短有效周期（40us），边沿消隐滤毛刺
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        edge_in,       // 整形方波上升沿脉冲
    output reg  [19:0] freq_hz,       // 测量频率（单位 Hz）
    output reg         valid,         // 一次测量完成脉冲
    output reg         overflow       // 频率超过 999999Hz 指示
);

    // 分子 K = f_clk * M = 50MHz * 16 = 800MHz（Hz·周期/计数）
    localparam [31:0] K = 32'd50_000_000 * M;
    wire [31:0] K_w = K;               // 参数不能直接做变量位选，转为 wire

    localparam S_MEAS = 2'd0,          // 累计周期计数
               S_DIV  = 2'd1,          // 顺序除法
               S_OUT  = 2'd2;          // 输出结果

    reg [1:0]  state;
    reg        first_e;                // 窗口首个上升沿标志（只作起点，不累计）
    reg [26:0] cur_cnt;                // 当前周期时钟计数
    reg [30:0] acc;                    // M 个周期累计计数 T_acc（<=2^30）
    reg [4:0]  nper;                   // 已累计周期数

    // 顺序除法器：Q = K / den（30 次移位-相减，恢复余数法）
    reg [31:0] den;                    // 除数 = T_acc
    reg [31:0] rem;                    // 余数
    reg [29:0] quo;                    // 商
    reg [4:0]  dsel;                   // 当前处理位（K 的第 dsel 位）

    wire [32:0] rem_shift = {rem, K_w[dsel]};          // 余数左移带入 1bit 被除数
    wire [32:0] den_ext   = {1'b0, den};
    wire        ge        = (rem_shift >= den_ext);
    wire [32:0] rem_next  = ge ? (rem_shift - den_ext) : rem_shift;

    // 四舍五入：最终余数*2 >= 除数 则商 +1
    wire        rnd    = ({rem[30:0], 1'b0} >= {1'b0, den});
    wire [29:0] quo_r  = quo + (rnd ? 30'd1 : 30'd0);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= S_MEAS;
            first_e  <= 1'b1;
            cur_cnt  <= 27'd0;
            acc      <= 31'd0;
            nper     <= 5'd0;
            den      <= 32'd0;
            rem      <= 32'd0;
            quo      <= 30'd0;
            dsel     <= 5'd0;
            freq_hz  <= 20'd0;
            valid    <= 1'b0;
            overflow <= 1'b0;
        end else begin
            valid <= 1'b0;
            case (state)
                //------------------------------------------------------------
                // 周期累计
                //------------------------------------------------------------
                S_MEAS: begin
                    cur_cnt <= cur_cnt + 27'd1;
                    if (edge_in) begin
                        if (first_e) begin
                            first_e <= 1'b0;         // 窗口起点，不累计
                            cur_cnt <= 27'd0;
                        end else if (cur_cnt < MIN_P) begin
                            cur_cnt <= 27'd0;        // 毛刺：丢弃，重新计时
                        end else begin
                            cur_cnt <= 27'd0;
                            acc     <= acc + cur_cnt;
                            if (nper == M - 1) begin
                                den   <= acc + cur_cnt;   // T_acc
                                acc   <= 31'd0;
                                nper  <= 5'd0;
                                rem   <= 32'd0;
                                quo   <= 30'd0;
                                dsel  <= 5'd29;
                                state <= S_DIV;
                            end else begin
                                nper <= nper + 5'd1;
                            end
                        end
                    end
                    if (cur_cnt == TIMEOUT) begin    // 超时无信号 => 0Hz
                        cur_cnt  <= 27'd0;
                        acc      <= 31'd0;
                        nper     <= 5'd0;
                        first_e  <= 1'b1;
                        freq_hz  <= 20'd0;
                        overflow <= 1'b0;
                        valid    <= 1'b1;
                    end
                end
                //------------------------------------------------------------
                // 顺序除法：30 个时钟完成 K/den
                //------------------------------------------------------------
                S_DIV: begin
                    rem      <= rem_next[31:0];
                    quo[dsel]<= ge;
                    if (dsel == 5'd0) begin
                        state <= S_OUT;
                    end else begin
                        dsel <= dsel - 5'd1;
                    end
                end
                //------------------------------------------------------------
                // 结果输出
                //------------------------------------------------------------
                S_OUT: begin
                    if (quo_r > 20'd999999) begin
                        freq_hz  <= 20'd999999;
                        overflow <= 1'b1;
                    end else begin
                        freq_hz  <= quo_r[19:0];
                        overflow <= 1'b0;
                    end
                    valid    <= 1'b1;
                    acc      <= 31'd0;
                    cur_cnt  <= 27'd0;
                    nper     <= 5'd0;
                    first_e  <= 1'b1;
                    state    <= S_MEAS;
                end
                default: state <= S_MEAS;
            endcase
        end
    end

endmodule
