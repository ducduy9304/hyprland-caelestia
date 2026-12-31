#!/usr/bin/env python3
"""Drive the case, RAM and GPU LEDs together, in the mode saved by the `leds` command.

The chips have separate clocks, so this computes the colors and sends them to all of them.
It has to keep running: when it stops, the case goes back to its own color cycle and the RAM
and GPU to the state they had before.
"""
import argparse
import os
import signal
import sys
import time

from devices import DEVICES
from effects import EFFECTS

FPS = 10
MODE_FILE = os.path.expanduser("~/.local/state/leds-mode")
MODE_CHECK = 1  # seconds
RECONNECT = 1  # seconds between attempts to open a missing device, e.g. the GPU before login grants access
REFRESH = 2  # seconds between full updates, in case a chip lost its colors (suspend)


def read_mode():
    try:
        with open(MODE_FILE) as f:
            mode = f.read().strip()
    except FileNotFoundError:
        mode = ""
    return mode if mode in EFFECTS else "cycle"


def every(seconds):
    """Return due(t), which is true on the first call and then once per this many seconds."""
    due_at = 0

    def due(t):
        nonlocal due_at
        if t < due_at:
            return False
        due_at = t + seconds
        return True
    return due


def connect(connected, failed, brightness):
    for name, device in DEVICES.items():
        if name in connected:
            continue
        try:
            connected[name] = device(brightness)
            print(f"{name}: connected", flush=True)
        except OSError as error:
            if name not in failed:
                print(f"{name}: not available, continuing without it: {error}", flush=True)
            failed.add(name)


def run(brightness):
    connected, failed, mode = {}, set(), None
    reconnect_due, mode_due, refresh_due = every(RECONNECT), every(MODE_CHECK), every(REFRESH)
    begin = time.monotonic()
    try:
        while True:
            t = time.monotonic() - begin
            if len(connected) < len(DEVICES) and reconnect_due(t):
                connect(connected, failed, brightness)
            if mode_due(t) and (new_mode := read_mode()) != mode:
                mode = new_mode
                print(f"Mode: {mode}", flush=True)
            refresh = refresh_due(t)
            color = EFFECTS[mode](t)
            for device in connected.values():
                if refresh:
                    device.forget()
                device.show(color)
            time.sleep(max(0, begin + t + 1 / FPS - time.monotonic()))
    finally:
        for name, device in connected.items():
            try:
                device.close()
            except OSError as error:
                print(f"{name}: not restored: {error}", file=sys.stderr)


def turn_off():
    failed = False
    for name, device in DEVICES.items():
        try:
            device(100).off()
        except OSError as error:
            print(f"{name}: not turned off: {error}", file=sys.stderr)
            failed = True
    return failed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--brightness", type=float, default=50, help="percent, 1 to 100 (default 50)")
    parser.add_argument("--off", action="store_true", help="turn the LEDs off and exit; stop led-sync.service first")
    args = parser.parse_args()
    if not 1 <= args.brightness <= 100:
        parser.error("brightness out of range")
    if args.off:
        sys.exit(turn_off())
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    run(args.brightness)


if __name__ == "__main__":
    main()
