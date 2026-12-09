# ------------------------------------------------------------
# SiTCP throughput test
# Reads data for a couple of seconds and displays the data rate
#
# Copyright (c) All rights reserved
# SiLab, Physics Institute, University of Bonn
# ------------------------------------------------------------
#
import logging
import time

import numpy as np

from basil.dut import Dut
import yaml

from colorama import Fore, Back, Style
import re

from dataclasses import dataclass, field

from collections import Counter

from typing import Callable


class AdcMax11645():
    """ADC MAX11645

    Read current and voltage (GPAC).
    """

    MAX11644_ADD = 0x6C  # slave address
    # setup register
    MAX11644_SETUP = 0x80  # defines setup register access
    MAX11644_EXT_REF = 0x20  # select external reference (2.048V)
    MAX11644_INT_REF = 0x50  # select internal reference (4.096V)
    MAX11644_EXT_CLK = 0x08  # select external clock (SCL)
    # configuration register
    MAX11644_SCAN_SINGLE = 0x60  # convertGet selected channel only
    MAX11644_SCAN_SINGLE8 = 0x20  # convert selected channel 8 times
    MAX11644_SCAN = 0x00  # convert channel 0 - CS0 (default)
    MAX11644_CS0 = 0x02  # set scan range to channel 1
    MAX11644_SGL = 0x01  # sets single-ended mode conversion

    ADC_CONF = MAX11644_SCAN | MAX11644_SGL | MAX11644_CS0  # single-ended inputs, conversion of both channels in a scan

    def _setup_adc(self, flags):
        """Initialize ADC"""
        self.chip['i2c'].write(self._base_addr + self.MAX11644_ADD, array("B", pack("B", flags | self.MAX11644_SETUP)))

    def _get_adc_value(self, average=None):
        def read_data():
            self.chip['i2c'].write(
                self._base_addr + self.MAX11644_ADD, array("B", pack("B", self.ADC_CONF))
            )  # single-ended inputs, conversion of both channels in a scan

            data = self.chip['i2c'].read(self._base_addr + self.MAX11644_ADD | 1, size=4)
            raw = unpack_from(">HH", data)
            return raw[0] & 0xFFF, raw[1] & 0xFFF  # ch0, ch1

        if average:
            raw_ch0 = 0
            raw_ch1 = 0
            for _ in range(average):
                tmp_raw_ch0, tmp_raw_ch1 = read_data()
                raw_ch0 += tmp_raw_ch0
                raw_ch1 += tmp_raw_ch1
            raw_ch0 /= average
            raw_ch1 /= average
        else:
            raw_ch0, raw_ch1 = read_data()

        return raw_ch0, raw_ch1


@dataclass#(frozen=True)
class LoopCase:
    out_reg: str
    out_field: str
    in_reg: str
    in_field: str
    size: int
    values: list
    bit_names_out: dict = field(default_factory=dict)
    bit_names_in: dict = field(default_factory=dict)
    errors: Counter = field(default_factory=Counter)
    settle_time: float = 0.0   # seconds to wait between write and read
    write_fn: Callable = None     # (value) -> None
    read_fn: Callable = None      # () -> int
    compare_fn: Callable = None   # (case, value, readout) -> None

class LoopBackTest():

    def __init__(self, chip):
        self.chip = chip

    def write(self, register: str, field: str, value: int):
        """ Write access.

        :rtype: None
        """

        self.chip[register][field] = value
        self.chip[register].write()

    def read(self, register: str, field: str):
        """ Read access.

        :rtype: int
        """

        self.chip[register].read()
        readout = self.chip[register][field].tovalue()

        return readout

    def compare(self, case: LoopCase, value: int, readout: int):
        for i in range(case.size):
            if self.check_nth_bit(value, i) != self.check_nth_bit(readout, i):
                self.errormessage(case, value, i)

    def errormessage(self, case: LoopCase, value: int, bit: int):
        """ Prints Error Message for each kind of test. With correct mapping on where the error happened.
        """
        raise NotImplementedError
                
    def registers(self):
        """Return an iterable of test cases.
        Each case: (write_register, write_field, read_register, read_field, values)
        """
        raise NotImplementedError

    def summary(self, case: LoopCase, bit: int):
        """ Prints summary of Errors that occured during a test for a specific case.
        """
        raise NotImplementedError

    def loop(self):
        cases = self.registers()

        for case in cases:
            # Defines which function will be evaluated depending on the Loopcase
            write = case.write_fn or (lambda v, c=case: self.write(c.out_reg, c.out_field, v))
            read = case.read_fn or (lambda c=case: self.read(c.in_reg, c.in_field))
            compare = case.compare_fn or self.compare

            for value in case.values:
                write(value)
                if case.settle_time:
                    time.sleep(case.settle_time)
                readout = read()
                compare(case, value, readout)

        for case in cases:
            print(f"-------------------{case.out_field} to {case.in_field}-------------------")
            self.summary(case)

        print("Simple Loopback Check complete!")

    def check_nth_bit(self, num: int, n: int):
        return (num>>n)&1

class BDAQCoreTest(LoopBackTest):

    def __init__(self):
        self.chip = Dut("bdaq_core.yaml")
        self.chip.init()
        print("Chip initialized !")
        with open("bdaq_core.yaml", "r") as f:
            dict = yaml.safe_load(f)
        
        self.conf = dict["registers"]
        
        super().__init__(self.chip)

        self.MAX_ADDR = 0x6C   # 8-bit write address

        self.handlers = {
            "read":    {"i2c_read": self.i2c_read},
            "write":   {},
            "compare": {},
        }

    def i2c_read(self, cfg):
        if "config" in cfg:
            self.chip['i2c'].write(cfg["addr"], cfg["config"])
        def read():
            self.chip['i2c'].write(cfg["addr"], [cfg["reg"]])
            return (self.chip['i2c'].read(cfg["addr"], 1)[0] >> cfg["bit"]) & 1
        return read

    def build(self, kind, cfg):
        return self.handlers[kind][cfg["use"]](cfg)

    def parameters(self, size):
        """ Returns test range for given register size
        """
        return range(2**size)
        
    def errormessage(self, case: LoopCase, value: int, bit: int):
        """ Constructs Error message. And counts errors for one loop field
        """
        out_label = case.bit_names_out.get(bit, f"{case.out_field}[{bit}]")
        in_label = case.bit_names_in.get(bit, f"{case.in_field}[{bit}]")
        expected = self.check_nth_bit(value, bit)
        print(Fore.GREEN + f"ERROR: {out_label} -> {in_label}: "
              f"wrote {expected} ({'HIGH' if expected else 'LOW'}), read {1 - expected}" + Style.RESET_ALL)

        case.errors[bit] += 1
        # If bit not existent in errors dict with Counter() objects, the Counter Class is not raising a KeyError but instead starting to count for this bit 

    def summary(self, case: LoopCase):
        for bit, count in sorted(case.errors.items()):
            out_label = case.bit_names_out.get(bit, f"{case.out_field}[{bit}]")
            in_label = case.bit_names_in.get(bit, f"{case.in_field}[{bit}]")
            print(Fore.RED
                + f"ERROR summary: {out_label} -> {in_label}: "
                f"failed on {count} of {len(case.values)} values"
                + Style.RESET_ALL)

    def bit_names(self, reg, fld, size):
        """ Small helper function to make registers() more readable
        """
        names = self.wiring.get(f"{reg}.{fld}", [])
        if names and len(names) != size:
            raise ValueError(f"{reg}.{fld}: {len(names)} names for a {size}-bit field")
        return dict(enumerate(names))

    def registers(self):
        """ Returns list with entries like
        (out_name, field_out, in_name, field_in, parameters, size)
        """

        with open("board_connections.yaml") as f:
            self.wiring = yaml.safe_load(f)

        regs = {r["name"]: r for r in self.conf} # 
        cases = []

        settle_times = self.wiring.get("settle_time", {})

        for name, out_reg in regs.items():
            m = re.fullmatch(r"OUT(\d+)", name) # See if name matches OUTn pattern if not, m is None and loop continues 
            if not m:
                continue

            in_name = f"IN{m.group(1)}" # returns \d from match
            if in_name not in regs:
                raise KeyError(f"{name} has no matching {in_name} in the YAML")
            in_reg = regs[in_name]

            out_fields = sorted(out_reg["fields"], key=lambda f: f["offset"])
            in_fields = sorted(in_reg["fields"], key=lambda f: f["offset"]) # Sorts fields by offset, to avoid the matching of the GPIO slots being dependant of the order in which they are in the yaml
            assert len(out_fields) == len(in_fields), \
                f"{name} and {in_name} have a different number of fields"
                # test if same number of fields are in IN and OUT, if not then something is missing

            for fo, fi in zip(out_fields, in_fields):
                assert fo["size"] == fi["size"], \
                    f"size mismatch: {name}.{fo['name']} vs {in_name}.{fi['name']}"
                    # Fields must have same size, otherwise something was typed in wrongly
                
                # Gets Special test scenario functions, if no entry for field and register, then read, write, compare is default from parent class
                spec = self.wiring.get("specials", {}).get(f"{name}.{fo['name']}", {})
                fns = {k: (self.build(k, spec[k]) if k in spec else None) for k in ("read", "write", "compare")}

                cases.append(LoopCase(
                    out_reg=name, out_field=fo["name"],
                    in_reg=in_name, in_field=fi["name"],
                    size=fo["size"], values=self.parameters(fo["size"]),
                    bit_names_out=self.bit_names(name, fo["name"], fo["size"]),
                    bit_names_in=self.bit_names(in_name, fi["name"], fi["size"]),
                    settle_time=settle_times.get(f"{name}.{fo['name']}", 0.0), read_fn=fns["read"], write_fn=fns["write"], compare_fn=fns["compare"],
                ))
        return cases

    def adc_read_raw(self):
        """Returns (raw_ch0, raw_ch1), 12 bit each.
        VREF / 4096 = 0.5 mV
        raw = V_pin / 0.5 mV
        V_board = raw × 0.5 mV × 2 = raw / 1000
        """
        self.chip['i2c'].write(self.MAX_ADDR, [0x80 | 0x50])  # setup byte
        self.chip['i2c'].write(self.MAX_ADDR, [0x03])         # config: scan AIN0..AIN1, single-ended
        d = self.chip['i2c'].read(self.MAX_ADDR, 4)
        ch0 = ((d[0] << 8) | d[1]) & 0xFFF
        ch1 = ((d[2] << 8) | d[3]) & 0xFFF
        return ch0, ch1

    def check_adc(self):
        """Reads AIN0/AIN1 of the MAX11645 and compares with the expected board voltages."""
        VREF = 2.048        # V, internal reference
        DIVIDER = 2         
        TOL = 0.05          # 5 %
        channels = [("AIN0", 3.3/DIVIDER), ("AIN1", 2.5/DIVIDER)] 
        raw = self.adc_read_raw()
        print("-------------------ADC MAX11645-------------------")
        for (name, expected), r in zip(channels, raw):
            measured = r / 4096 * VREF
            deviation = (measured - expected) / expected
            if abs(deviation) <= TOL:
                print(f"OK: {name}: measured {measured:.3f} V, expected {expected} V ({deviation:+.1%})")
            else:
                print(Fore.RED + f"ERROR: {name}: measured {measured:.3f} V, expected {expected} V "
                      f"({deviation:+.1%}, limit ±{TOL:.0%})" + Style.RESET_ALL)

bdaq = BDAQCoreTest()
bdaq.loop()   
bdaq.check_adc() 

bdaq.chip['adc'].set_ntc_mux(1)
channel = bdaq.chip['adc'].get_ntc_mux()
voltage = bdaq.chip['adc'].get_voltage()

v1 = bdaq.chip['adc'].get_vccint()
v2 = bdaq.chip['adc'].get_vccaux()
v3 = bdaq.chip['adc'].get_vccbram()

print(v1, v2, v3)

def RX(R1, R2, R3, V_S, V_G):
    return (R2*V_S - (R1+R2)*V_G)/(R1*V_S + (R1+R2)*V_G)*R3

for ch in range(8):
    bdaq.chip['adc'].set_ntc_mux(ch)
    time.sleep(0.01)                      
    print(ch, bdaq.chip['adc'].get_voltage())
    print(ch, RX(R1 = 4.75e3, R2 = 10e3, R3 = 39.2e3, V_S = 3.3 ,V_G = bdaq.chip['adc'].get_voltage()))
