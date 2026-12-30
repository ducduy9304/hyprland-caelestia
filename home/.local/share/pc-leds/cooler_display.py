#!/usr/bin/env python3
"""Show live CPU stats on the CPU cooler display (USB HID 5131:2007).

Sends the CPU package temperature, CPU usage, fan RPM and pump RPM; the panel decides which
are visible. Frame layout: github.com/volcie/cooler-lcd-linux (docs/PROTOCOL.md).

The display goes dark when the frames stop, but stays lit if it never got one, so --off sends
a few empty frames. The vendor's shutdown frame (00 0F) has no effect on this unit.
"""
import glob
import os
import sys
import time

from devices import find_hidraw

SEND_INTERVAL = 0.2  # seconds; slower frames make the display go dark
SAMPLES = 4  # temperature readings averaged within each interval
USAGE_WINDOW = 1.0  # seconds; /proc/stat is too coarse for 0.2 s
FAN_CHIP = "it8696"  # motherboard sensor chip
FAN_INPUT, PUMP_INPUT = "fan1_input", "fan5_input"


def read(path):
    with open(path) as f:
        return f.read().strip()


def find_sensor():
    """Return the coretemp input file for the whole CPU package."""
    for label in glob.glob("/sys/class/hwmon/hwmon*/temp*_label"):
        if read(label) == "Package id 0":
            return label.replace("_label", "_input")
    sys.exit("CPU package temperature sensor not found")


def find_fan_dir():
    for name in glob.glob("/sys/class/hwmon/hwmon*/name"):
        if read(name).startswith(FAN_CHIP):
            return os.path.dirname(name)
    return ""


def read_rpm(fan_dir, fan_input):
    try:
        return int(read(os.path.join(fan_dir, fan_input)))
    except (OSError, ValueError):
        return 0


def sample_temp(sensor):
    """Average SAMPLES readings in degrees C, spread over one SEND_INTERVAL."""
    total = 0
    for _ in range(SAMPLES):
        total += int(read(sensor))
        time.sleep(SEND_INTERVAL / SAMPLES)
    return total / SAMPLES / 1000


class CpuUsage:
    """CPU usage in percent over the last USAGE_WINDOW seconds."""

    def __init__(self):
        self.percent = 0.0
        self.time = time.monotonic()
        self.idle, self.total = self.read_ticks()

    @staticmethod
    def read_ticks():
        with open("/proc/stat") as f:
            ticks = [int(x) for x in f.readline().split()[1:9]]
        return ticks[3] + ticks[4], sum(ticks)

    def get(self):
        now = time.monotonic()
        if now - self.time >= USAGE_WINDOW:
            idle, total = self.read_ticks()
            if total > self.total:
                self.percent = 100 * (1 - (idle - self.idle) / (total - self.total))
            self.time, self.idle, self.total = now, idle, total
        return self.percent


def build_frame(temp=0, usage=0, fan=0, pump=0):
    """65-byte report: ID 0, header 00 01 02, then the value slots."""
    slots = bytearray(61)
    slots[0] = max(0, min(99, round(temp)))  # the display has two digits
    slots[3] = max(0, min(100, round(usage)))
    slots[18], slots[19] = divmod(min(fan, 9999), 100)
    slots[20], slots[21] = divmod(min(pump, 9999), 100)
    return bytes([0, 0, 1, 2]) + slots


def open_display():
    return os.open(find_hidraw("5131:2007"), os.O_RDWR)


def turn_off():
    fd = open_display()
    for _ in range(5):
        os.write(fd, build_frame())
        time.sleep(SEND_INTERVAL)


def run():
    sensor, fan_dir, cpu_usage = find_sensor(), find_fan_dir(), CpuUsage()
    fd, last_error = None, None
    while True:
        frame = build_frame(sample_temp(sensor), cpu_usage.get(),
                            read_rpm(fan_dir, FAN_INPUT), read_rpm(fan_dir, PUMP_INPUT))
        try:
            if fd is None:
                fd = open_display()
                print("Display connected", flush=True)
                last_error = None
            os.write(fd, frame)
        except OSError as error:
            if str(error) != last_error:
                print(f"Display unavailable, retrying: {error}", flush=True)
                last_error = str(error)
            if fd is not None:
                os.close(fd)
                fd = None
            time.sleep(2)


if __name__ == "__main__":
    if sys.argv[1:] == ["--off"]:
        try:
            turn_off()
        except OSError as error:
            sys.exit(f"CPU cooler display: not turned off: {error}")
    else:
        run()
