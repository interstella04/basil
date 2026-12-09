/*
* ------------------------------------------------------------
* Copyright (c) All rights reserved
* SiLab, Institute of Physics, University of Bonn
* ------------------------------------------------------------
*/
`timescale 1ps / 1ps
`default_nettype none

module adc_core #(
    parameter integer ABUSWIDTH = 16
) (
    input  wire                 BUS_CLK,
    input  wire                 BUS_RST,
    input  wire [ABUSWIDTH-1:0] BUS_ADD,
    input  wire [          7:0] BUS_DATA_IN,
    input  wire                 BUS_RD,
    input  wire                 BUS_WR,
    output reg  [          7:0] BUS_DATA_OUT,

    output wire [          2:0] NTC_MUX
);

    localparam integer VERSION = 1;
    reg soft_rst;

    wire [15:0] drp_do;
    wire        drp_drdy;
    wire        jtag_locked;
    wire        xadc_eos;
    reg         drp_den;
    reg  [ 6:0] drp_addr;

    // Channel sequencer in continuous mode: temperature, VCCINT, VCCAUX, VCCBRAM, VP/VN
    // ADCCLK = BUS_CLK / 120 = 156.25 MHz / 120 = 1.302 MHz
    // Sample rate = ADCCLK / 26 = 50.08 kSPS, shared between all channels in the sequence
    XADC #(
        .INIT_40(16'h1000), // Averaging of 16 samples
        .INIT_41(16'h2FAF), // Continuous sequence, alarms disabled, ADC and supply sensor calibration enabled
        .INIT_42(16'h7800), // DCLK divider = 120
        .INIT_48(16'h4F01), // Sequence: calibration, temperature, VCCINT, VCCAUX, VP/VN, VCCBRAM
        .INIT_49(16'h0000), // No auxiliary channels
        .INIT_4A(16'h4F00), // Averaging enabled for temperature, VCCINT, VCCAUX, VP/VN, VCCBRAM
        .INIT_4B(16'h0000), // No averaging on auxiliary channels
        .INIT_4C(16'h0000), // VP/VN unipolar
        .INIT_4D(16'h0000), // Auxiliary channels unipolar
        .INIT_4E(16'h0000), // No extended acquisition time
        .INIT_4F(16'h0000)  // No extended acquisition time on auxiliary channels
    ) inst_xadc (
        .DCLK (BUS_CLK),
        .RESET(BUS_RST | soft_rst),

        // DRP is only used to read the status registers
        .DEN  (drp_den),
        .DWE  (1'b0),
        .DADDR(drp_addr),
        .DI   (16'b0),
        .DO   (drp_do),
        .DRDY (drp_drdy),

        // VP/VN are dedicated pins hardwired to the XADC. Connecting them to top level ports
        // makes placement fail, since regular IO can not be placed on the XADC sites.
        .VP   (),
        .VN   (),
        .VAUXP(16'b0),
        .VAUXN(16'b0),

        .CONVST   (1'b0),
        .CONVSTCLK(1'b0),

        .ALM         (),
        .OT          (),
        .BUSY        (),
        .CHANNEL     (),
        .EOC         (),
        .EOS         (xadc_eos),
        .JTAGBUSY    (),
        .JTAGLOCKED  (jtag_locked),
        .JTAGMODIFIED(),
        .MUXADDR     ()
    );

    // Continuously copy the XADC status registers to shadow registers, since a DRP read
    // takes several clock cycles and a bus read has to return after one
    reg [11:0] channel_data [0:4];
    reg  [2:0] channel_idx;
    reg        drp_busy;
    reg  [3:0] drp_holdoff;

    always @(*) begin: drp_address
        case (channel_idx)
            0: drp_addr = 7'h00; // Temperature
            1: drp_addr = 7'h01; // VCCINT
            2: drp_addr = 7'h02; // VCCAUX
            3: drp_addr = 7'h06; // VCCBRAM
            default: drp_addr = 7'h03; // VP/VN
        endcase
    end: drp_address

    always @(posedge BUS_CLK) begin: drp_read
        drp_den <= 1'b0;
        if (BUS_RST | soft_rst) begin
            drp_busy <= 1'b0;
            channel_idx <= 3'd0;
            // A read may still be in flight, wait for it to end before starting a new one
            drp_holdoff <= 4'hF;
        end else if (drp_holdoff != 4'd0) begin
            drp_holdoff <= drp_holdoff - 4'd1;
        end else if (!drp_busy) begin
            // DRP is not accessible while locked by JTAG
            if (!jtag_locked) begin
                drp_den <= 1'b1;
                drp_busy <= 1'b1;
            end
        end else if (drp_drdy) begin
            channel_data[channel_idx] <= drp_do >> 4;
            drp_busy <= 1'b0;
            channel_idx <= (channel_idx == 4) ? 3'd0 : channel_idx + 3'd1;
        end
    end: drp_read

    // adc_ready is cleared by an NTC_MUX change and set again after NUM_SETTLE_SEQUENCES
    // full XADC sequences have finished. Writing the current NTC_MUX value does not clear it.
    reg adc_ready;
    localparam integer NUM_SETTLE_SEQUENCES = 2;
    reg [7:0] settle_count;

    // NTC multiplexer control signals
    reg [2:0] ntc_mux;
    assign NTC_MUX = ntc_mux;

    wire ntc_mux_change = BUS_WR && BUS_ADD == 11 && BUS_DATA_IN[2:0] != ntc_mux;

    always @(posedge BUS_CLK) begin: adc_settle
        if (BUS_RST | soft_rst | ntc_mux_change) begin
            adc_ready <= 1'b0;
            settle_count <= 0;
        end else if (xadc_eos && !adc_ready) begin
            if (settle_count == NUM_SETTLE_SEQUENCES - 1) begin
                adc_ready <= 1'b1;
            end else begin
                settle_count <= settle_count + 1'b1;
            end
        end
    end: adc_settle

    // ADC/MUX data registers, each channel is 16 bit with the ADC code in the lower 12 bit.
    // Reading the low byte latches the high byte, so the low byte must be read first.
    //   0: VERSION (write: soft reset)
    //   1,  2: Temperature
    //   3,  4: VCCINT
    //   5,  6: VCCAUX
    //   7,  8: VCCBRAM
    //   9, 10: VP/VN
    //  11: NTC_MUX (read/write)
    //  12: STATUS (read only), bit 0: adc_ready
    reg [7:0] data_high;

    always @(posedge BUS_CLK) begin: rbcp_write
        if (BUS_RST | soft_rst) begin
            ntc_mux <= 3'd0;
        end else if (BUS_WR && BUS_ADD == 11) begin
            ntc_mux <= BUS_DATA_IN[2:0];
        end
    end: rbcp_write

    always @(posedge BUS_CLK) begin: rbcp_read
        if (BUS_RD) begin
            case (BUS_ADD)
                0: BUS_DATA_OUT <= VERSION;
                1: {data_high, BUS_DATA_OUT} <= {4'h0, channel_data[0]};
                3: {data_high, BUS_DATA_OUT} <= {4'h0, channel_data[1]};
                5: {data_high, BUS_DATA_OUT} <= {4'h0, channel_data[2]};
                7: {data_high, BUS_DATA_OUT} <= {4'h0, channel_data[3]};
                9: {data_high, BUS_DATA_OUT} <= {4'h0, channel_data[4]};
                2, 4, 6, 8, 10: BUS_DATA_OUT <= data_high;
                11: BUS_DATA_OUT <= {5'b0, ntc_mux};
                12: BUS_DATA_OUT <= {7'b0, adc_ready};
                default: BUS_DATA_OUT <= 8'h00;
            endcase
        end
    end: rbcp_read

    // Reset when writing to ADD == 0
    always @(posedge BUS_CLK) begin: soft_reset
        if (BUS_ADD == 0 && BUS_WR)
            soft_rst <= 1'b1;
        else
            soft_rst <= 1'b0;
    end: soft_reset

endmodule
