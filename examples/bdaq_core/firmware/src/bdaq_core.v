/**
 * ------------------------------------------------------------
 * Copyright (c) All rights reserved
 * SiLab, Physics Institute, University of Bonn
 * ------------------------------------------------------------
 */

`include "utils/fifo_32_to_8.v"
`include "utils/generic_fifo.v"
`include "utils/rgmii_io.v"
`include "utils/rbcp_to_bus.v"
`include "utils/bus_to_ip.v"
`include "gpio/gpio_core.v"
`include "gpio/gpio.v"

module bdaq_core_throughput_test(
        input wire clkin,

        output wire [3:0] rgmii_txd,
        output wire rgmii_tx_ctl,
        output wire rgmii_txc,
        input wire [3:0] rgmii_rxd,
        input wire rgmii_rx_ctl,
        input wire rgmii_rxc,
        output wire mdio_phy_mdc,
        inout wire mdio_phy_mdio,
        output wire phy_rst_n,

        output wire [7:0] LED,
        output wire [1:0] LEMO_TX,
        input wire [1:0] LEMO_RX,
        inout wire [3:0] PMOD,
        inout wire [21:0] CMOS,
        inout wire [23:0] LVDS_P,
        inout wire [23:0] LVDS_N,
        input wire [3:0] LANE_P,
        input wire [3:0] LANE_N,
        input wire AUX_N,
        input wire AUX_P,
        input wire [3:0] RJ45_N,
        input wire [3:0] RJ45_P,
        inout wire [7:0] LVCMOS,
        output wire RST0,
        input wire VDD_SNS_B,
        input wire TLU_CLK_TX_N, // TODO: won't work. Splits up to TLU_CLK_RX/TX_P/N
        input wire TLU_CLK_TX_P, // but TLU_CLK_RX_P/N doesn't go to FPGA
        input wire TLU_CONT_N,
        input wire TLU_CONT_P,
        input wire TLU_BUSY_N,
        input wire TLU_BUSY_P,
        input wire TLU_RESET_N,
        input wire TLU_RESET_P,
        input wire TLU_TRIG_N,
        input wire TLU_TRIG_P,
        input wire [2:0] TLU_SE,    
        inout wire I2C_SDA,
        inout wire I2C_SCL,
        output wire [2:0] NTC_MUX
    );

    wire RST;
    wire BUS_CLK_PLL, CLK125PLLTX, CLK125PLLTX90;
    wire PLL_FEEDBACK, LOCKED;

    PLLE2_BASE #(
        .BANDWIDTH("OPTIMIZED"),  // OPTIMIZED, HIGH, LOW
        .CLKFBOUT_MULT(10),       // Multiply value for all CLKOUT, (2-64)
        .CLKFBOUT_PHASE(0.0),     // Phase offset in degrees of CLKFB, (-360.000-360.000).
        .CLKIN1_PERIOD(10.000),      // Input clock period in ns to ps resolution (i.e. 33.333 is 30 MHz).

        .CLKOUT0_DIVIDE(7),     // Divide amount for CLKOUT0 (1-128)
        .CLKOUT0_DUTY_CYCLE(0.5), // Duty cycle for CLKOUT0 (0.001-0.999).
        .CLKOUT0_PHASE(0.0),      // Phase offset for CLKOUT0 (-360.000-360.000).

        .CLKOUT1_DIVIDE(4),     // Divide amount for CLKOUT0 (1-128)
        .CLKOUT1_DUTY_CYCLE(0.5), // Duty cycle for CLKOUT0 (0.001-0.999).
        .CLKOUT1_PHASE(0.0),      // Phase offset for CLKOUT0 (-360.000-360.000).

        .CLKOUT2_DIVIDE(8),     // Divide amount for CLKOUT0 (1-128)
        .CLKOUT2_DUTY_CYCLE(0.5), // Duty cycle for CLKOUT0 (0.001-0.999).
        .CLKOUT2_PHASE(0.0),      // Phase offset for CLKOUT0 (-360.000-360.000).

        .CLKOUT3_DIVIDE(8),     // Divide amount for CLKOUT0 (1-128)
        .CLKOUT3_DUTY_CYCLE(0.5), // Duty cycle for CLKOUT0 (0.001-0.999).
        .CLKOUT3_PHASE(90.0),      // Phase offset for CLKOUT0 (-360.000-360.000).

        .CLKOUT4_DIVIDE(8),     // Divide amount for CLKOUT0 (1-128)
        .CLKOUT4_DUTY_CYCLE(0.5), // Duty cycle for CLKOUT0 (0.001-0.999).
        .CLKOUT4_PHASE(-5.625),      // Phase offset for CLKOUT0 (-360.000-360.000).
        //-65 -> 0?; - 45 -> 39;  -25 -> 100; -5 -> 0;

        .DIVCLK_DIVIDE(1),        // Master division value, (1-56)
        .REF_JITTER1(0.0),        // Reference input jitter in UI, (0.000-0.999).
        .STARTUP_WAIT("FALSE")     // Delay DONE until PLL Locks, ("TRUE"/"FALSE")
    )
    PLLE2_BASE_inst (
        .CLKOUT0(BUS_CLK_PLL),
        .CLKOUT1(),
        .CLKOUT2(CLK125PLLTX),
        .CLKOUT3(CLK125PLLTX90),
        .CLKOUT4(),
        .CLKOUT5(),
        .CLKFBOUT(PLL_FEEDBACK),
        .LOCKED(LOCKED),
        .CLKIN1(clkin),
        .PWRDWN(1'b0),
        .RST(1'b0),            // changed: no reset pin any more
        .CLKFBIN(PLL_FEEDBACK)
    );

    wire BUS_CLK;
    BUFG BUFG_inst_BUS_CKL    (.O(BUS_CLK),     .I(BUS_CLK_PLL)   );

    wire CLK125TX, CLK125TX90, CLK125RX;
    BUFG BUFG_inst_CLK125TX   ( .O(CLK125TX),   .I(CLK125PLLTX)   );
    BUFG BUFG_inst_CLK125TX90 ( .O(CLK125TX90), .I(CLK125PLLTX90) );
    BUFG BUFG_inst_CLK125RX   ( .O(CLK125RX),   .I(rgmii_rxc)     );

    assign RST = !LOCKED; // TODO: CHANGED STUFF HERE RST = !RESET_N | !LOCKED


    wire   gmii_tx_en;
    wire  [7:0] gmii_txd;
    wire   gmii_tx_er;
    wire   gmii_crs;
    wire   gmii_col;
    wire   gmii_rx_dv;
    wire  [7:0] gmii_rxd;
    wire   gmii_rx_er;
    wire   mdio_gem_i;
    wire   mdio_gem_o;
    wire   mdio_gem_t;
    wire   link_status;
    wire  [1:0] clock_speed;
    wire   duplex_status;

    rgmii_io rgmii
    (
        .rgmii_txd(rgmii_txd),
        .rgmii_tx_ctl(rgmii_tx_ctl),
        .rgmii_txc(rgmii_txc),

        .rgmii_rxd(rgmii_rxd),
        .rgmii_rx_ctl(rgmii_rx_ctl),

        .gmii_txd_int(gmii_txd),      // Internal gmii_txd signal.
        .gmii_tx_en_int(gmii_tx_en),
        .gmii_tx_er_int(gmii_tx_er),
        .gmii_col_int(gmii_col),
        .gmii_crs_int(gmii_crs),
        .gmii_rxd_reg(gmii_rxd),   // RGMII double data rate data valid.
        .gmii_rx_dv_reg(gmii_rx_dv), // gmii_rx_dv_ibuf registered in IOBs.
        .gmii_rx_er_reg(gmii_rx_er), // gmii_rx_er_ibuf registered in IOBs.

        .eth_link_status(link_status),
        .eth_clock_speed(clock_speed),
        .eth_duplex_status(duplex_status),

        // Following are generated by DCMs
        .tx_rgmii_clk_int(CLK125TX),     // Internal RGMII transmitter clock.
        .tx_rgmii_clk90_int(CLK125TX90),   // Internal RGMII transmitter clock w/ 90 deg phase
        .rx_rgmii_clk_int(CLK125RX),     // Internal RGMII receiver clock

        .reset(!phy_rst_n)
    );


// Instantiate tri-state buffer for MDIO
    IOBUF i_iobuf_mdio(
        .O(mdio_gem_i),
        .IO(mdio_phy_mdio),
        .I(mdio_gem_o),
        .T(mdio_gem_t)
    );

    wire TCP_CLOSE_REQ;
    wire TCP_OPEN_ACK;
    wire RBCP_ACT, RBCP_WE, RBCP_RE;
    wire [7:0] RBCP_WD, RBCP_RD;
    wire [31:0] RBCP_ADDR;
    wire TCP_RX_WR;
    wire TCP_TX_WR;
    wire [7:0] TCP_RX_DATA;
    wire [7:0] TCP_TX_DATA;
    wire TCP_TX_FULL;
    wire RBCP_ACK;
    wire SiTCP_RST;
    reg [10:0] TCP_RX_WC_11B;


    WRAP_SiTCP_GMII_XC7K_32K sitcp(
        .CLK(BUS_CLK)               ,    // in    : System Clock >129MHz
        .RST(RST)                   ,    // in    : System reset
        // Configuration parameters
        .FORCE_DEFAULTn(1'b0)       ,    // in    : Load default parameters
        .EXT_IP_ADDR(32'hc0a80a10)  ,    // in    : IP address[31:0] //192.168.10.16
        .EXT_TCP_PORT(16'd24)       ,    // in    : TCP port #[15:0]
        .EXT_RBCP_PORT(16'd4660)    ,    // in    : RBCP port #[15:0]
        .PHY_ADDR(5'd3)             ,    // in    : PHY-device MIF address[4:0]
        // EEPROM
        .EEPROM_CS()                ,    // out    : Chip select
        .EEPROM_SK()                ,    // out    : Serial data clock
        .EEPROM_DI()                ,    // out    : Serial write data
        .EEPROM_DO(1'b0)            ,    // in    : Serial read data
        // user data, initial values are stored in the EEPROM, 0xFFFF_FC3C-3F
        .USR_REG_X3C()              ,    // out    : Stored at 0xFFFF_FF3C
        .USR_REG_X3D()              ,    // out    : Stored at 0xFFFF_FF3D
        .USR_REG_X3E()              ,    // out    : Stored at 0xFFFF_FF3E
        .USR_REG_X3F()              ,    // out    : Stored at 0xFFFF_FF3F
        // MII interface
        .GMII_RSTn(phy_rst_n)       ,    // out    : PHY reset
        .GMII_1000M(1'b1)           ,    // in    : GMII mode (0:MII, 1:GMII)
        // TX
        .GMII_TX_CLK(CLK125TX)      ,    // in    : Tx clock
        .GMII_TX_EN(gmii_tx_en)     ,    // out    : Tx enable
        .GMII_TXD(gmii_txd)         ,    // out    : Tx data[7:0]
        .GMII_TX_ER(gmii_tx_er)     ,    // out    : TX error
        // RX
        .GMII_RX_CLK(CLK125RX)      ,    // in    : Rx clock
        .GMII_RX_DV(gmii_rx_dv)     ,    // in    : Rx data valid
        .GMII_RXD(gmii_rxd)         ,    // in    : Rx data[7:0]
        .GMII_RX_ER(gmii_rx_er)     ,    // in    : Rx error
        .GMII_CRS(gmii_crs)         ,    // in    : Carrier sense
        .GMII_COL(gmii_col)         ,    // in    : Collision detected
        // Management IF
        .GMII_MDC(mdio_phy_mdc)     ,    // out    : Clock for MDIO
        .GMII_MDIO_IN(mdio_gem_i)   ,    // in    : Data
        .GMII_MDIO_OUT(mdio_gem_o)  ,    // out    : Data
        .GMII_MDIO_OE(mdio_gem_t)   ,    // out    : MDIO output enable
        // User I/F
        .SiTCP_RST(SiTCP_RST)       ,    // out    : Reset for SiTCP and related circuits
        // TCP connection control
        .TCP_OPEN_REQ(1'b0)         ,    // in    : Reserved input, shoud be 0
        .TCP_OPEN_ACK(TCP_OPEN_ACK) ,    // out    : Acknowledge for open (=Socket busy)
        .TCP_ERROR()                ,    // out    : TCP error, its active period is equal to MSL
        .TCP_CLOSE_REQ(TCP_CLOSE_REQ)    ,    // out    : Connection close request
        .TCP_CLOSE_ACK(TCP_CLOSE_REQ)    ,    // in    : Acknowledge for closing
        // FIFO I/F
        .TCP_RX_WC({5'b1,TCP_RX_WC_11B}) ,    // in    : Rx FIFO write count[15:0] (Unused bits should be set 1)
        .TCP_RX_WR(TCP_RX_WR)            ,    // out    : Write enable
        .TCP_RX_DATA(TCP_RX_DATA)   ,    // out    : Write data[7:0]
        .TCP_TX_FULL(TCP_TX_FULL)   ,    // out    : Almost full flag
        .TCP_TX_WR(TCP_TX_WR)       ,    // in    : Write enable
        .TCP_TX_DATA(TCP_TX_DATA)   ,    // in    : Write data[7:0]
        // RBCP
        .RBCP_ACT(RBCP_ACT)         ,    // out    : RBCP active
        .RBCP_ADDR(RBCP_ADDR)       ,    // out    : Address[31:0]
        .RBCP_WD(RBCP_WD)           ,    // out    : Data[7:0]
        .RBCP_WE(RBCP_WE)           ,    // out    : Write enable
        .RBCP_RE(RBCP_RE)           ,    // out    : Read enable
        .RBCP_ACK(RBCP_ACK)         ,    // in    : Access acknowledge
        .RBCP_RD(RBCP_RD)                // in    : Read data[7:0]
    );


    wire [31:0] BUS_ADD;
    wire [31:0] BUS_DATA;
    wire BUS_WR, BUS_RD, BUS_RST;
    assign BUS_RST = SiTCP_RST;

    rbcp_to_bus irbcp_to_bus(
        .BUS_RST(BUS_RST),
        .BUS_CLK(BUS_CLK),

        .RBCP_ACT(RBCP_ACT),
        .RBCP_ADDR(RBCP_ADDR),
        .RBCP_WD(RBCP_WD),
        .RBCP_WE(RBCP_WE),
        .RBCP_RE(RBCP_RE),
        .RBCP_ACK(RBCP_ACK),
        .RBCP_RD(RBCP_RD),

        .BUS_WR(BUS_WR),
        .BUS_RD(BUS_RD),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA)
    );


    wire fifo_empty, fifo_full, fifo_write;
    reg fifo_next;
    wire [31:0] FIFO_DATA;

    fifo_32_to_8 #(
        .DEPTH(128*1024)
    ) i_data_fifo (
        .RST(BUS_RST),
        .CLK(BUS_CLK),

        .WRITE(fifo_write),
        .READ(TCP_TX_WR),
        .DATA_IN(FIFO_DATA),
        .FULL(fifo_full),
        .EMPTY(fifo_empty),
        .DATA_OUT(TCP_TX_DATA)
    );

    wire [7:0] GPIO1;

    wire [7:0] OUT0;
    wire [7:0] IN0;

    wire [31:0] OUT1;
    wire [31:0] IN1;

    wire [31:0] OUT2;
    wire [31:0] IN2;

    bdaq_core_core i_bdaq_core_core(
        .RESET_N(1'b1),

        // clocks from PLL
        .BUS_CLK(BUS_CLK),
        .PLL_LOCKED(1'b1),

        .BUS_RST(BUS_RST),
        .BUS_ADD(BUS_ADD),
        .BUS_DATA(BUS_DATA),
        .BUS_RD(BUS_RD),
        .BUS_WR(BUS_WR),

        .FIFO_READY(!fifo_full && fifo_next),
        .FIFO_DATA(FIFO_DATA),
        .FIFO_VALID(fifo_write),

        .GPIO1(GPIO1),

        .OUT0(OUT0),
        .IN0(IN0),
        .OUT1(OUT1),
        .IN1(IN1),
        .OUT2(OUT2),
        .IN2(IN2),

        .I2C_SCL(I2C_SCL),
        .I2C_SDA(I2C_SDA),

        .NTC_MUX(NTC_MUX)
    );   
            
    assign LED[7:0] = ~GPIO1[7:0];  

    // Lemo Connector

    assign LEMO_TX[1:0] = OUT0[1:0];
    assign IN0[1:0] = LEMO_RX[1:0];

    // GPIO Connector

    assign PMOD[1] = OUT0[2];
    assign PMOD[3] = OUT0[3];
    assign IN0[2]  = PMOD[0]; // LOOP GPIO0/GPIO2
    assign IN0[3]  = PMOD[2]; // LOOP GPIO1/GPIO3

    // CMOS LOOP
    assign CMOS[10:0] = OUT1[10:0];
    assign IN1[10:0] = {CMOS[11], CMOS[12], CMOS[13], CMOS[14], CMOS[15], CMOS[16], CMOS[17], CMOS[18], CMOS[19], CMOS[20], CMOS[21]};

    // LVDS 14 -23 LOOP
    wire [4:0] LVDS_OUT;
    assign LVDS_OUT = OUT1[15:11];
    wire [4:0] LVDS_IN;

    genvar i;
    generate
        for (i = 0; i < 5; i = i + 1) begin : g_lvds_loop
            // Transmit on pair 14+i (14..18)
            OBUFDS #(
                .IOSTANDARD("LVDS_25")
            ) i_obufds (
                .O  (LVDS_P[14 + i]),
                .OB (LVDS_N[14 + i]),
                .I  (LVDS_OUT[i])
            );

            // Receive on pair 23-i (23..19)
            IBUFDS #(
                .IOSTANDARD("LVDS_25"),
                .DIFF_TERM("TRUE")      // 100 ohm termination inside the FPGA
            ) i_ibufds (
                .O  (LVDS_IN[i]),
                .I  (LVDS_P[23 - i]),
                .IB (LVDS_N[23 - i])
            );
        end
    endgenerate

    // Undo the P/N crossover of the cable/board so that bit i written comes back as bit i
    assign IN1[15:11] = ~LVDS_IN[4:0];


    // LVDS LANE and AUX LOOP

    wire [4:0] LVDS_LANE_OUT;
    assign LVDS_LANE_OUT = OUT1[20:16];
    wire [4:0] LVDS_LANE_IN;

    genvar j;
    generate
        for (j = 0; j < 4; j = j + 1) begin : g_lvds_lane_loop
            OBUFDS #(
                .IOSTANDARD("LVDS_25")
            ) i_obufds (
                .O  (LVDS_P[9 + ((j + 3) % 4)]),
                .OB (LVDS_N[9 + ((j + 3) % 4)]),
                .I  (LVDS_LANE_OUT[j])
            );

            // Receive on lane j
            IBUFDS #(
                .IOSTANDARD("LVDS_25"),
                .DIFF_TERM("TRUE")
            ) i_ibufds (
                .O  (LVDS_LANE_IN[j]),
                .I  (LANE_P[j]),
                .IB (LANE_N[j])
            );
        end
    endgenerate

    // Bit 4: pair LVDS_13 to AUX
    OBUFDS #(
        .IOSTANDARD("LVDS_25")
    ) i_obufds_aux (
        .O  (LVDS_P[13]),
        .OB (LVDS_N[13]),
        .I  (LVDS_LANE_OUT[4])
    );

    IBUFDS #(
        .IOSTANDARD("LVDS_25"),
        .DIFF_TERM("TRUE")
    ) i_ibufds_aux (
        .O  (LVDS_LANE_IN[4]),
        .I  (AUX_P),
        .IB (AUX_N)
    );

    assign IN1[20:16] = LVDS_LANE_IN[4:0];

    // LVDS RJ45 LOOP

    wire [3:0] LVDS_RJ45_OUT;
    assign LVDS_RJ45_OUT = OUT1[24:21];
    wire [3:0] LVDS_RJ45_IN;

    genvar k;
    generate
        for (k = 0; k < 4; k = k + 1) begin : g_lvds_rj45_loop
            OBUFDS #(
                .IOSTANDARD("LVDS_25")
            ) i_obufds (
                .O  (LVDS_P[k]),
                .OB (LVDS_N[k]),
                .I  (LVDS_RJ45_OUT[k])
            );

            // Receive on RJ45_(k+1)
            IBUFDS #(
                .IOSTANDARD("LVDS_25"),
                .DIFF_TERM("TRUE")
            ) i_ibufds (
                .O  (LVDS_RJ45_IN[k]),
                .I  (RJ45_P[k]),
                .IB (RJ45_N[k])
            );
        end
    endgenerate

    assign IN1[24:21] = LVDS_RJ45_IN;

    // LVDS TLU LOOP

    wire [4:0] TLU_N;
    assign TLU_N = {TLU_TRIG_N, TLU_RESET_N, TLU_BUSY_N, TLU_CONT_N, TLU_CLK_TX_N};
    wire [4:0] TLU_P;
    assign TLU_P = {TLU_TRIG_P, TLU_RESET_P, TLU_BUSY_P, TLU_CONT_P, TLU_CLK_TX_P};

    wire [4:0] LVDS_TLU_OUT;
    assign LVDS_TLU_OUT = OUT1[29:25];
    wire [4:0] LVDS_TLU_IN;

    genvar l;
    generate
        for (l = 0; l < 5; l = l + 1) begin : g_lvds_tlu_loop
            OBUFDS #(
                .IOSTANDARD("LVDS_25")
            ) i_obufds (
                .O  (LVDS_P[8-l]),
                .OB (LVDS_N[8-l]),
                .I  (LVDS_TLU_OUT[l])
            );

            // Receive on TLU_%_CON_P/N
            IBUFDS #(
                .IOSTANDARD("LVDS_25"),
                .DIFF_TERM("TRUE")
            ) i_ibufds (
                .O  (LVDS_TLU_IN[l]),
                .I  (TLU_P[l]),
                .IB (TLU_N[l])
            );
        end
    endgenerate

    assign IN1[29:25] = LVDS_TLU_IN;

    // LVCMOS LOOPs

    assign RST0 = OUT2[0];
    assign IN2[0] = ~LVCMOS[0]; // Inverted because of transistor

    assign LVCMOS[1] = OUT2[1];
    assign IN2[1] = ~VDD_SNS_B; // Inverted because of transistor

    assign LVCMOS[2] = OUT2[2];
    assign IN2[2] = TLU_SE[2];

    assign LVCMOS[3] = OUT2[3];
    assign IN2[3] = TLU_SE[1];

    assign LVCMOS[4] = OUT2[4];
    assign IN2[4] = TLU_SE[0];

    assign LVCMOS[5] = OUT2[5];
    assign IN2[5] = LVCMOS[6];

    /*-------------------------------------------------------------------------*/
    /*I2C Loopback*/

    assign LVCMOS[7] = OUT2[6];

    /*-------------------------------------------------------------------------*/

    assign TCP_TX_WR = !TCP_TX_FULL && !fifo_empty;

    reg ETH_START_SENDING, ETH_START_SENDING_temp, ETH_START_SENDING_LOCK;


    /* -------  Main FSM  ------- */
    
    always @(posedge BUS_CLK)
    begin
        // wait for start condition
        ETH_START_SENDING <= GPIO1[0];    //TCP_OPEN_ACK;

        if(ETH_START_SENDING && !ETH_START_SENDING_temp)
            ETH_START_SENDING_LOCK <= 1;
        ETH_START_SENDING_temp <= ETH_START_SENDING;

        // RX FIFO word counter
        if(TCP_RX_WR) begin
            TCP_RX_WC_11B <= TCP_RX_WC_11B + 1;
        end
        else begin
            TCP_RX_WC_11B <= 11'd0;
        end

        // FIFO handshake
        if(ETH_START_SENDING_LOCK)
            fifo_next <= 1'b1;
        else
            fifo_next <= 1'b0;

        // stop, if connection is closed by host
        if(TCP_CLOSE_REQ || !GPIO1[0]) begin
            ETH_START_SENDING_LOCK <= 0;
        end
    end
    


endmodule
