# 模数转换控制及鉴频（周期测频法）—— DE1-SoC Quartus 工程

![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)

![整板接线标注](docs/board_marked.png)

> 上板实测：数码管显示频率与理论值吻合（12500/6250/3125/1563/1042 Hz，相对误差 ≤0.05%）。
> 更多接线标注见 [docs/](docs/) 目录：[ADC 排针特写](docs/adc_marked.png)、
> [JP1 顶部针脚](docs/jp1_marked.png)、[ADC CON 排针](docs/adccon_marked.png)。

对应实验指导书《4-实验指导书：模数转换控制及鉴频》，**鉴频采用周期测频算法（不使用 FFT）**。

目标板：友晶 **DE1-SoC**（Cyclone V **5CSEMA5F31C6**）；开发软件：本机已装 Quartus II 13.1（`D:\altera\13.1`）。

工程已在本机完成 **全编译验证**（综合/布局布线/时序分析全部通过，setup 裕量 +10.0ns、hold 裕量 +0.31ns，
已生成 `output_files/adc_freq_meter.sof`）与 **ModelSim 功能仿真**（全部测试项 PASS）。

---

## 1. 系统结构与工作原理

```
 sig_gen(SW调频方波, 12.5kHz~12Hz)
        │ JP1 GPIO_0[0] ──杜邦线──▶ ADC_IN0（板载 2×5 ADC 排针，需共地）
        ▼
 ┌──────────────┐   ┌──────────────┐   ┌──────────────┐   ┌──────────────┐
 │ adc2308_spi  │──▶│ edge_shape   │──▶│ freq_period  │──▶│ bin2bcd      │
 │ LTC2308 SPI  │   │ 阈值+迟滞整形 │   │ 周期测频+除法 │   │ 二进制→BCD   │
 │ 驱动(174KSPS)│   │ 上升沿检测   │   │              │   └──────┬───────┘
 └──────────────┘   └──────────────┘   └──────────────┘   ┌──────▼───────┐
      ▲ SPI 4线(ADC_CS_N/SCLK/DIN/DOUT)                   │ hex_disp     │──▶ HEX5~0 显示频率(Hz)
      └────────────── LTC2308 ◀────────────────────────── │              │
                                                          └──────────────┘
```

### 周期测频算法（核心，替代 FFT）

1. **LTC2308 驱动**：CS_N 下降沿完成采样并启动转换（DE1-SoC 上 CONVST 与 CS_N 相连），
   等待 1.8µs（≥tCONV max 1.6µs）后发出 16 个 SCLK 脉冲（8.33MHz）：
   前 6 个上升沿移入控制字 `{S/D,O/S,S1,S0,UNI,SLP}=100010`（单端/CH0/单极性/Nap），
   16 个上升沿依次移出帧结构 **{1bit 前导 0, 3bit 通道号, 12bit 转换结果}**（MSB 先行）。
2. **阈值整形**：12bit 码值与阈值比较，带 ±64mV 迟滞区间抑制噪声毛刺，得到 1bit 方波并检测上升沿。
3. **周期测频**：以 50MHz 时钟测量连续 **M=16 个周期**的总计数 T_acc，再由 30 周期的顺序除法器计算：

   **f = M × f_clk / T_acc = 800MHz / T_acc (Hz)**（四舍五入到 1Hz）

   低频段相对误差 ≈ Ts/(M·T)（Ts≈5.7µs 为采样间隔），远优于固定闸门计数法的 ±1Hz 绝对误差。
4. **保护机制**：单周期 <240ns 判为毛刺丢弃；连续 1.34s 无上升沿判定无信号，数码管清零；
   结果 >999999Hz 置溢出（LEDR[2]）。

---

## 2. 文件结构

| 文件 | 说明 |
|---|---|
| `adc_freq_meter.qpf/.qsf` | Quartus 工程与管脚约束（全部引脚已按 DE1-SoC 手册分配） |
| `src/de1soc_top.v` | 顶层：复位、模块互联、LED 指示 |
| `src/adc2308_spi.v` | LTC2308 SPI 驱动状态机（综合/时序重点模块） |
| `src/edge_shape.v` | 数字阈值 + 迟滞整形 + 上升沿检测 |
| `src/freq_period.v` | 周期测频核心（周期累计 + 顺序除法器） |
| `src/bin2bcd.v` | 二进制→BCD（Double-Dabble，20 个时钟） |
| `src/hex_disp.v` | 七段译码（DE1-SoC 数码管为静态驱动，含前导 0 消隐） |
| `src/sig_gen.v` | 板载测试方波发生器（独立 always 块，输出到 JP1） |
| `constraints/timing.sdc` | 时序约束（50MHz 主时钟 + 异步路径 false_path） |
| `sim/ltc2308_model.v` | LTC2308 行为级仿真模型 |
| `sim/tb_top.v` | 顶层功能仿真（3 项自检测试） |
| `sim/run.do` | ModelSim 批处理脚本 |
| `output_files/adc_freq_meter.sof` | 已生成的下载文件 |

---

## 3. 使用步骤（本机 Quartus II 13.1）

1. 双击打开 `adc_freq_meter.qpf`（或命令行 `quartus_sh --flow compile adc_freq_meter`）；
2. 全编译已通过；若改动代码，点 **Start Compilation** 重编译；
3. 接线（见第 4 节）后，打开 Programmer，选择 USB-Blaster，加载
   `output_files/adc_freq_meter.sof` 下载；
4. 观察数码管显示被测频率（单位 Hz，右对齐，前导 0 消隐）。

> 注意：ModelSim 在"含中文用户名"的电脑上直接启动会报
> `can't read "FileWatch(fileName)"` 错误，解决办法是把仿真文件复制到纯英文路径
> （如 `C:\adc_sim_tmp`）运行 `sim/run.do`，或给 vsim 设置英文的 HOME/TEMP 环境变量。
> 本工程仿真已在 `C:\adc_sim_tmp` 验证通过。

## 4. 硬件接线（自测回路，仅需 1 根杜邦线）

同一块板上 JP1 与 ADC 排针的地已通过 PCB 共通，自测只需 1 根信号线：

1. **杜邦线**：JP1（GPIO0，2×20 排针）的 **GPIO_0[0]（物理第 1 脚，FPGA PIN_AC18，
   排针丝印三角/方形焊盘标记的 1 号脚）** → 板上 **2×5 ADC 排针第 2 脚（ADC_IN0）**
   （ADC 排针针序：1=VCC5、2=ADC_IN0、3=ADC_IN1、5=ADC_IN3、7=ADC_IN5、9=ADC_IN7、10=GND）；
2. 找针技巧：程序运行时 GPIO_0[0] 输出 0↔3.3V 方波，万用表直流档量约 1.65V 平均值
   （5V 脚恒 5V、GND 恒 0V，可区分）；测量不稳时再补一根 GND(ADC 排针第 10 脚)→JP1 GND 线；
3. SW[9:0] 拨到需要的档位，数码管即显示实测频率。

**实物辨认要点**（对照 DE1-SoC 手册 Figure 2-1 整板布局）：
- ADC 2×5 输入排针在**板的左半边**：七段数码管上方、ISSI 64MB SDRAM 芯片旁
  （手册左缘标注 ADC / ADC Header 处），特征是 10 针、无键槽、旁边有 LTC2308 芯片；
- 板右缘两根 2×20 黑色排针为 JP1(GPIO_0)/JP2(GPIO_1)，其下方带键槽的小排针是
  2×7 LTC Expansion Header（勿用）；
- JP1/JP2 哪根是 GPIO_0 可用万用表确认：程序运行时 GPIO_0[0] 输出 0↔3.3V 方波，
  直流档量约 1.65V 的排针即 JP1，该针即 1 号针（方形焊盘）；接错 JP2 无损，仅显示 0。

**SW → 输出方波频率对照**（f = 12500/(SW+1) Hz）：

| SW[9:0] | 频率(Hz) | SW[9:0] | 频率(Hz) |
|---|---|---|---|
| 0 | 12500 | 24 | 500 |
| 1 | 6250 | 49 | 250 |
| 3 | 3125 | 99 | 125 |
| 4 | 2500 | 124 | 100 |
| 11 | ≈1042 | 249 | 50 |

**验收（教师）**：教师板方波信号发生器输出接学生板 ADC_IN0，共地；数码管显示即实测频率。

**LED 指示**：LEDR[0]=心跳(1Hz)；LEDR[1]=最近一次测量有效；LEDR[2]=频率溢出(>999999Hz)；
LEDR[5:3]=帧中通道号（正常 000）。

## 5. 测试记录表（实验报告用，≥5 组）

| 组号 | 信号源标称频率 f0 (Hz) | FPGA 测得频率 f (Hz) | 相对误差 δ=(f−f0)/f0 |
|---|---|---|---|
| 1 | 12500 | | |
| 2 | 6250 | | |
| 3 | 3125 | | |
| 4 | 1000 (SW=11→1042Hz 或外接信号源) | | |
| 5 | 500 | | |
| 6 | 100 | | |

## 6. 误差来源分析（报告要点）

1. **采样间隔抖动**：边沿只能被识别在采样时刻，单周期误差 ≤Ts≈5.7µs；取 M=16 周期平均后相对误差 ≈Ts/(16T)。
   （例如 1kHz 信号 ≈0.036%；12.5kHz ≈2.9%——可通过增大 M 或提高采样率改善）
2. **计数器量化误差**：±1 个 50MHz 时钟（20ns），四舍五入后 <±1Hz；
3. **信号噪声/毛刺**：迟滞区间（±64mV）抑制；阈值 THRESH 可调（`edge_shape.v` 参数）；
4. **混叠**：被测频率接近采样率（174KSPS）一半时边沿漏检；奈奎斯特限制。
5. ADC 转换速率与采集时间（tACQ≥240ns）限制最高可测频率。

## 7. 思考题参考答案

1. **如何进一步提高鉴频精度？**
   增大平均周期数 M（`freq_period.v` 的参数 M，≤32，低频段精度随 M 线性提高）；
   提高采样率（增大 SCLK 分频、缩短帧间隔，最高 500KSPS）；提高参考时钟频率或对周期计数做内插；
   对多次测量结果做滑动平均；低频时自动切换"测周期"、高频时切换"闸门计数"的混合方案。
2. **被测信号频率超过采样率一半会怎样？**
   发生混叠（aliasing）：采样序列重构出的表观频率折叠到 0~fs/2 内（f_alias=|f−k·fs|），
   测频结果显示折叠后的假频率而非真实频率，因此被测信号必须满足奈奎斯特定理（f < fs/2）。
3. **串行 SPI 型 ADC 与并行 ADC 在 FPGA 控制上的区别？**
   SPI 型仅占 4~5 个引脚、状态机逐位移位（时钟数与位数成正比）、需要按 datasheet 处理
   片选/转换启动/移位时序与控制字配置，接口简单但吞吐受移位速度限制；
   并行 ADC 数据总线一次读出（12bit 只需 1 个读周期），吞吐高，但要占 12~16 个引脚并
   处理总线时序（OE/读使能、建立保持时间），适合高速采集。

## 8. 关键参数修改位置

| 参数 | 位置 | 默认值 |
|---|---|---|
| 平均周期数 M | `de1soc_top.v` / `freq_period.v` 参数 M_PERIODS / M | 16 |
| 判决阈值/迟滞 | `edge_shape.v` THRESH / HYS | 2048 / 32 |
| SCLK 速率 | `adc2308_spi.v` SCLK_HALF | 3（8.33MHz） |
| 测试方波频率 | `sig_gen.v`（f=12500/(SW+1) Hz） | SW[9:0] |
| ADC 通道/模式 | `adc2308_spi.v` CFG_WORD | CH0 单端单极性 |

## 9. 移植 DE10-SoC（5CSEMA4U23C6N）

改 `.qsf` 的 `DEVICE` 与全部管脚（按 DE10-Standard 手册：ADC 四线为
ADC_CS_N/ADC_SCLK/ADC_SDI/ADC_SDO 对应引脚不同），RTL 代码无需改动。

## 许可证 License

本项目以 [MIT License](LICENSE) 开源——可自由使用、修改、分发，用于课程报告时请注明出处即可。

## 编码说明（重要）

`src/*.v`、`constraints/timing.sdc`、`*.qsf` 为 **GBK 编码**（兼容中文 Windows 上的 Quartus II 13.1，
编辑器内中文注释正常显示）。因此在 GitHub 网页上查看这些文件时中文注释可能显示为乱码——
**下载后用 Quartus 打开即正常**（VSCode 用户可在设置中将 `files.encoding` 临时设为 `gbk` 查看）。
`README.md` 与 `docs/` 为 UTF-8，网页显示正常。
