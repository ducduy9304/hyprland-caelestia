"""LED chips of this PC: Gigabyte motherboard (case), ENE RAM sticks and Gainward GPU.

Registers and packets follow OpenRGB's GigabyteRGBFusion2USBController, ENESMBusController
and PalitGPUv2Controller. Nothing is written to flash, so a reboot restores the defaults.

Every device has show(color), where color(position) gives the RGB color of one LED,
forget() to send everything again on the next show(), off() to go dark, and close() to
hand the LEDs back to the chip. A missing or unexpected chip raises OSError.
"""
import ctypes
import fcntl
import glob
import os
import struct
import time

# Positions passed to color(): RAM is 0 to about 1.1, the case starts at CASE
GPU, CASE = 1.5, 2


def find_hidraw(usb_id, descriptor=b""):
    """Return the hidraw device with this VENDOR:PRODUCT ID and bytes in its report descriptor."""
    vendor, product = usb_id.split(":")
    for path in sorted(glob.glob("/sys/class/hidraw/hidraw*/device")):
        with open(f"{path}/uevent") as f:
            if f"0000{vendor}:0000{product}" not in f.read().lower():
                continue
        with open(f"{path}/report_descriptor", "rb") as f:
            if descriptor in f.read():
                return "/dev/" + path.split("/")[-2]
    raise OSError(f"USB device {usb_id} not found")


class Case:
    """Motherboard controller with a color for each LED on the ARGB headers.

    All 7 fans and the CPU cooler ring hang on the second header (0x59) through a hub that
    sends every fan the same data: colors can differ within a fan, not between fans.
    """
    REPORT_ID, SIZE = 0xCC, 64
    HIDIOCSFEATURE = 3 << 30 | SIZE << 16 | ord("H") << 8 | 0x06
    HIDIOCGFEATURE = 3 << 30 | SIZE << 16 | ord("H") << 8 | 0x07
    HEADERS = (0x58, 0x59, 0x62)
    USED_HEADERS = (0x59,)  # the others stay black: sending one header takes 12 ms
    HEADER_LEDS, LEDS_PER_PACKET = 120, 19
    RGB_ZONES = ((0x20, 0x01), (0x22, 0x04), (0x24, 0x10))  # register and zone bit, one color each
    ALL_ZONES = 0x07FF
    STATIC, COLOR_CYCLE = 1, 4
    CYCLE_COLORS, CYCLE_MS = 7, 2000  # the chip's own cycle, shown while led-sync is stopped

    RESET = (b"\xCC\x31\x00", b"\xCC\x48\x00")  # no audio beat mode, no lamp array mode
    LED_COUNT = b"\xCC\x34\x22\x22\x02"  # up to 256 LEDs on every ARGB header
    CLEAR = tuple(bytes([0xCC, register]) for register in (*range(0x20, 0x28), *range(0x90, 0x93)))  # zone effects
    APPLY = b"\xCC\x28\xFF\x07"

    def __init__(self, brightness):
        self.scale = brightness / 100
        self.fd = os.open(find_hidraw("048d:5711", bytes([0x85, self.REPORT_ID])), os.O_RDWR)
        self.identify()
        # After a cold boot the chip runs the BIOS effect, so stop that before taking over every LED
        self.configure([*self.stop_effects(), *self.direct_setup(), *self.black()])

    @classmethod
    def packet(cls, *data):
        return bytes([cls.REPORT_ID, *data])

    def effect(self, register, zones, kind, level=0, color=(0, 0, 0)):
        r, g, b = color
        return struct.pack("<BBIIBBBBI", self.REPORT_ID, register, zones, 0, 0, kind, level, 0, r << 16 | g << 8 | b)

    def stop_effects(self):
        """Packets that clear every zone while the chip still drives the LEDs."""
        return [*self.RESET, self.packet(0x32, 0), self.LED_COUNT, *self.CLEAR]

    def direct_setup(self):
        """Packets that hand every LED to us, in OpenRGB's order."""
        return [*self.RESET, *self.CLEAR, self.APPLY, self.packet(0x32, 0x7B), self.LED_COUNT]

    def builtin(self, effect):
        """Packets that let the chip run one of its own effects."""
        return [*self.stop_effects(), effect, self.APPLY]

    def strip(self, header, leds):
        for start in range(0, len(leds), self.LEDS_PER_PACKET):
            data = bytes(c for r, g, b in leds[start:start + self.LEDS_PER_PACKET] for c in (g, r, b))
            yield struct.pack("<BBHB", self.REPORT_ID, header, start * 3, len(data)) + data

    def black(self):
        return [packet for header in self.HEADERS for packet in self.strip(header, [(0, 0, 0)] * self.HEADER_LEDS)]

    def send(self, packet):
        fcntl.ioctl(self.fd, self.HIDIOCSFEATURE, packet.ljust(self.SIZE, b"\0"))

    def configure(self, packets):
        for packet in packets:
            self.send(packet)
            time.sleep(0.02)

    def identify(self):
        """Ask the chip for its name, as OpenRGB does first.

        After a reboot from Windows the fans ignored all colors, even black, until this was sent.
        """
        self.configure([self.packet(0x60)])
        fcntl.ioctl(self.fd, self.HIDIOCGFEATURE, bytearray(self.packet().ljust(self.SIZE, b"\0")))

    def forget(self):
        pass  # every show() sends everything

    def show(self, color):
        # Sent even when nothing changed: the fan hub may fall back to its own effect without a steady signal
        for index, (header, (register, zone)) in enumerate(zip(self.HEADERS, self.RGB_ZONES)):
            count = self.HEADER_LEDS if header in self.USED_HEADERS else 1
            leds = [[round(c * self.scale) for c in color(CASE + index * 0.7 + led / 12)] for led in range(count)]
            if header in self.USED_HEADERS:
                for packet in self.strip(header, leds):
                    self.send(packet)
            self.send(self.effect(register, zone, self.STATIC, 255, leds[0]))
        self.send(self.packet(0x28, 0x15))

    def off(self):
        # The fans stay lit unless every LED gets black data before the static black effects
        self.configure([*self.direct_setup(), *self.black()])
        for register, zone, source in ((0x25, 0x20, 0x7A), (0x26, 0x40, 0x78), (0x27, 0x80, 0x70), (0x20, 0x01, None),
                                       (0x22, 0x04, None), (0x24, 0x10, None), (0x91, 0x200, 0x50)):
            if source is not None:
                self.send(self.packet(0x32, source))
            self.configure([self.effect(register, zone, self.STATIC)])
        self.configure([self.packet(0x28, 0xF5, 0x02)])
        self.configure(self.builtin(self.effect(0x20, self.ALL_ZONES, self.STATIC)))

    def close(self):
        timing = struct.pack("<IHHHHB", 0, self.CYCLE_MS, self.CYCLE_MS - 200, 0, 0, self.CYCLE_COLORS)
        level = max(1, round(self.scale * 255))
        self.configure(self.builtin(self.effect(0x20, self.ALL_ZONES, self.COLOR_CYCLE, level) + timing))


class SmbusArgs(ctypes.Structure):
    _fields_ = [("read_write", ctypes.c_uint8), ("command", ctypes.c_uint8),
                ("size", ctypes.c_uint32), ("data", ctypes.c_void_p)]


class SmbusDevice:
    """Chip on an I2C bus. Bus writes cost the most CPU time, so only changed values are sent."""
    I2C_SLAVE, I2C_SMBUS = 0x0703, 0x0720
    WRITE, READ = 0, 1
    BYTE, WORD, BLOCK = 2, 3, 5

    def __init__(self, adapter, address):
        for path in glob.glob("/sys/class/i2c-dev/i2c-*"):
            with open(f"{path}/device/name") as f:
                if f.read().startswith(adapter):
                    break
        else:
            raise OSError(f"{adapter} not found")
        self.last = {}
        self.fd = os.open("/dev/" + os.path.basename(path), os.O_RDWR)
        fcntl.ioctl(self.fd, self.I2C_SLAVE, address)

    def transfer(self, read_write, command, size, payload=b""):
        data = (ctypes.c_uint8 * 34)(*payload)
        fcntl.ioctl(self.fd, self.I2C_SMBUS, SmbusArgs(read_write, command, size, ctypes.addressof(data)))
        return data[0]

    def forget(self):
        self.last.clear()

    def changed(self, key, value):
        if self.last.get(key) == value:
            return False
        self.last[key] = value
        return True


class Gpu(SmbusDevice):
    ADDRESS = 0x49
    CONTROL, RED, GREEN, BLUE, BRIGHTNESS, MODE = 0x60, 0x6C, 0x6D, 0x6E, 0x6F, 0xE0
    MIN_CHANGE = 4  # of 255; smaller steps are hard to see, and the NVIDIA driver burns CPU on every write

    def __init__(self, brightness):
        super().__init__("NVIDIA i2c adapter 1 at ", self.ADDRESS)
        # Same signature check as OpenRGB: register 0x00 is 0 and mode is below 5
        if self.get(0x00) != 0 or self.get(self.MODE) >= 5:
            raise OSError(f"unexpected chip at {self.ADDRESS:#x}")
        self.saved = {register: self.get(register) for register in
                      (self.RED, self.GREEN, self.BLUE, self.BRIGHTNESS, self.CONTROL, self.MODE)}
        self.set(self.BRIGHTNESS, max(1, round(brightness)))
        self.set(self.MODE, 0)
        self.set(self.CONTROL, 1)

    def get(self, register):
        return self.transfer(self.READ, register, self.BYTE)

    def set(self, register, value):
        self.transfer(self.WRITE, register, self.BYTE, [value])

    def show(self, color):
        new = dict(zip((self.RED, self.GREEN, self.BLUE), color(GPU)))
        if self.last and all(abs(value - self.last[register]) < self.MIN_CHANGE for register, value in new.items()):
            return
        for register, value in new.items():
            if self.changed(register, value):
                self.set(register, value)

    def off(self):
        self.set(self.CONTROL, 0)

    def close(self):
        for register, value in self.saved.items():
            self.set(register, value)


class Ram(SmbusDevice):
    NAME, LED_COUNT, COLORS, DIRECT, APPLY = 0x1000, 0x1C02, 0x8100, 0x8020, 0x80A0

    def __init__(self, address, start, brightness):
        super().__init__("SMBus I801 adapter", address)
        self.start, self.scale = start, brightness / 100
        name = bytes(self.get(self.NAME + i) for i in range(16)).split(b"\0")[0]
        self.leds = self.get(self.LED_COUNT)
        # COLORS is the color block of this chip version only
        if name != b"AUDA0-E6K5-0101" or not 1 <= self.leds <= 10:
            raise OSError(f"unexpected chip at {address:#x}: {name!r}, {self.leds} LEDs")
        self.saved = self.get(self.DIRECT)
        self.set_direct(1)

    def select(self, register):
        self.transfer(self.WRITE, 0x00, self.WORD, [register >> 8, register & 0xFF])

    def get(self, register):
        self.select(register)
        return self.transfer(self.READ, 0x81, self.BYTE)

    def set_direct(self, value):
        for register, data in ((self.DIRECT, value), (self.APPLY, 1)):
            self.select(register)
            self.transfer(self.WRITE, 0x01, self.BYTE, [data])

    def show(self, color):
        for led in range(self.leds):
            r, g, b = (round(c * self.scale) for c in color(self.start + led / self.leds))
            if self.changed(led, (r, g, b)):
                self.select(self.COLORS + 3 * led)
                self.transfer(self.WRITE, 0x03, self.BLOCK, [3, r, b, g])

    def off(self):
        self.show(lambda position: (0, 0, 0))

    def close(self):
        self.set_direct(self.saved)


# Name and constructor of every device; each constructor takes the brightness in percent
DEVICES = {
    "case": Case,
    "RAM 1": lambda brightness: Ram(0x71, 0, brightness),
    "RAM 2": lambda brightness: Ram(0x73, 0.12, brightness),
    "GPU": Gpu,
}
