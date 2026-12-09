#
# ------------------------------------------------------------
# Copyright (c) All rights reserved
# SiLab, Institute of Physics, University of Bonn
# ------------------------------------------------------------
#

import math
import time

import numpy as np
from basil.HL.RegisterHardwareLayer import RegisterHardwareLayer

#from obelix import logger

#log = logger.setup_derived_logger("ADC Readout")

# NTC resistance / temperature characteristics from the datasheets: temperature in degree Celsius, resistance in Ω
# fmt: off
_TDK_NTCG163JF103FT1 = {
    "temp": [
        -40, -35, -30, -25, -20, -15, -10, -5, 0, 5, 10, 15,
        20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75,
        80, 85, 90, 95, 100, 105, 110, 115, 120, 125,
    ],
    "resistance": [r * 10e3 for r in [  # R(T) / R25
        18.85, 14.429, 11.133, 8.656, 6.779, 5.346, 4.245, 3.393, 2.728, 2.207, 1.796, 1.47,
        1.209, 1.0, 0.831, 0.694, 0.583, 0.491, 0.416, 0.354, 0.302, 0.259, 0.223, 0.192,
        0.167, 0.145, 0.127, 0.111, 0.0975, 0.086, 0.076, 0.0674, 0.0599, 0.0534,
    ]],
}
_SEMITEC_103KT1608T = {
    "temp": [-40, -30, -20, -10, 0, 10, 20, 25, 30, 40, 50, 60, 70, 80, 85, 90, 100, 110, 120, 125],
    "resistance": [r * 1e3 for r in [  # kΩ
        221.9, 125.1, 73.38, 44.72, 28.16, 18.25, 12.14, 10.00, 8.283, 5.781,
        4.120, 2.996, 2.214, 1.665, 1.451, 1.271, 0.9832, 0.7707, 0.6114, 0.5469,
    ]],
}
# fmt: on


class ADCReadout(RegisterHardwareLayer):
    """Implement ADC readout for FPGA and DUT analog values.

    The channel registers hold the raw 12 bit XADC codes. Use the getters to read them in physical units.
    """

    _registers = {
        "RESET": {"descr": {"addr": 0, "size": 8, "properties": ["writeonly"]}},
        "VERSION": {"descr": {"addr": 0, "size": 8, "properties": ["ro"]}},
        "TEMPERATURE": {"descr": {"addr": 1, "size": 16, "properties": ["ro"]}},
        "VCCINT": {"descr": {"addr": 3, "size": 16, "properties": ["ro"]}},
        "VCCAUX": {"descr": {"addr": 5, "size": 16, "properties": ["ro"]}},
        "VCCBRAM": {"descr": {"addr": 7, "size": 16, "properties": ["ro"]}},
        "VP_VN": {"descr": {"addr": 9, "size": 16, "properties": ["ro"]}},
        "NTC_MUX": {"descr": {"addr": 11, "size": 3, "offset": 0, "properties": ["rw"]}},
        "ADC_READY": {"descr": {"addr": 12, "size": 1, "offset": 0, "properties": ["ro"]}},
    }

    _require_version = "==1"

    # XADC transfer functions (UG480)
    ADC_CODES = 4096
    TEMPERATURE_SCALE = 503.975  # K, full scale with the on-chip reference
    TEMPERATURE_OFFSET = 273.15  # K -> degree Celsius
    SUPPLY_RANGE = 3.0  # V  TODO:Placeholder for now
    VP_VN_RANGE = 1.0  # V, unipolar TODO:Placeholder for now

    NTC_MUX_CHANNELS = 8
    NTC_VCC = 3.3  # V, supply voltage of the NTC readout circuit (VCC_3V3)
    NTC_TYPES = {
        "TDK_NTCG163JF103FT1": _TDK_NTCG163JF103FT1,
        "TDK_NTCG16H": _TDK_NTCG163JF103FT1,
        "Semitec_103KT1608T": _SEMITEC_103KT1608T,
    }

    def reset(self) -> None:
        """Reset the XADC and the readout logic. This also sets the NTC multiplexer to channel 0."""
        self.RESET = 0

    def is_done(self) -> bool:
        return bool(self.is_ready)

    @property
    def is_ready(self) -> bool:
        """ADC result is valid for the current NTC multiplexer channel."""
        return bool(self.ADC_READY)

    def set_ntc_mux(self, channel: int) -> None:
        """Select the NTC multiplexer channel.

        Changing the channel clears the ready flag, get_voltage waits for it to be set again.
        Selecting the current channel has no effect on the ready flag.

        Args:
            channel (int): Multiplexer channel (0-7).

        Raises:
            ValueError: If the channel is not an integer or out of range.
        """
        if not isinstance(channel, int) or not 0 <= channel < self.NTC_MUX_CHANNELS:
            raise ValueError(f"channel must be an integer between 0 and {self.NTC_MUX_CHANNELS - 1}.")
        self.NTC_MUX = channel

    def get_ntc_mux(self) -> int:
        """Get the selected NTC multiplexer channel.

        Returns:
            int: Multiplexer channel (0-7).
        """
        return self.NTC_MUX

    def get_temperature(self) -> float:
        """Get the FPGA die temperature.

        Returns:
            float: Temperature in degree Celsius.
        """
        return self.TEMPERATURE * self.TEMPERATURE_SCALE / self.ADC_CODES - self.TEMPERATURE_OFFSET

    def get_vccint(self) -> float:
        """Get the FPGA internal supply voltage.

        Returns:
            float: VCCINT in V.
        """
        return self.VCCINT * self.SUPPLY_RANGE / self.ADC_CODES

    def get_vccaux(self) -> float:
        """Get the FPGA auxiliary supply voltage.

        Returns:
            float: VCCAUX in V.
        """
        return self.VCCAUX * self.SUPPLY_RANGE / self.ADC_CODES

    def get_vccbram(self) -> float:
        """Get the FPGA block RAM supply voltage.

        Returns:
            float: VCCBRAM in V.
        """
        return self.VCCBRAM * self.SUPPLY_RANGE / self.ADC_CODES

    def get_voltage(self, timeout: float = 1.0) -> float:
        """Get the voltage on the dedicated analog input, once the ADC is ready.

        Args:
            timeout (float, optional): Maximum time to wait for the ADC in seconds. Defaults to 1.0.

        Returns:
            float: VP/VN differential voltage in V.

        Raises:
            TimeoutError: If the ADC does not become ready in time.
        """
        deadline = time.monotonic() + timeout
        while not self.is_ready:
            if time.monotonic() > deadline:
                raise TimeoutError(f"ADC not ready after {timeout} s.")
            time.sleep(0.001)
        return self.VP_VN * self.VP_VN_RANGE / self.ADC_CODES
