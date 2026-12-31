"""Light effects. An effect takes the time in seconds and returns color(position), see devices.py."""
import colorsys
import math
import subprocess
import sys

import wallpaper_colors
from devices import CASE, GPU

ICE, COLD_WHITE, WHITE = (77, 216, 255), (221, 244, 255), (255, 255, 255)
CYAN = (0, 229, 255)
ORANGE, PINK, LIGHT_ORANGE = (255, 90, 0), (255, 32, 96), (255, 138, 48)
# LED-friendly aurora colors, from the most to the least common
AURORA = ((0, 255, 60), (0, 230, 150), (0, 110, 255), (150, 0, 255))


def blend(a, b, amount):
    return tuple(round(x + (y - x) * amount) for x, y in zip(a, b))


def there_and_back(a, b, phase):
    """Go from a to b and back once per unit of phase, without a seam."""
    return blend(a, b, 1 - abs(2 * (phase % 1) - 1))


def cycle(t):
    """Everything shows the same changing color."""
    color = tuple(round(c * 255) for c in colorsys.hsv_to_rgb(t / 14 % 1, 1, 1))
    return lambda position: color


def aurora(t):
    """Green, teal, blue and violet drifting slowly through the PC."""
    def color(position):
        # Sines with unrelated periods never repeat visibly
        hue = (math.sin(position * 1.7 + t * 0.31) + math.sin(position * 0.9 - t * 0.19 + 2)
               + math.sin(position * 3.1 + t * 0.13 + 4)) / 6 + 0.5
        glow = (math.sin(position * 2.3 - t * 0.47) + math.sin(position * 4.1 + t * 0.29 + 1)) / 4 + 0.5
        place = min(max(hue, 0), 1) ** 1.3 * (len(AURORA) - 1)
        index = min(int(place), len(AURORA) - 2)
        mix, level = place - index, 0.2 + 0.8 * glow
        return tuple(round((a + (b - a) * mix) * level) for a, b in zip(AURORA[index], AURORA[index + 1]))
    return color


def ice(t):
    return lambda position: ICE if position >= CASE else WHITE if position == GPU else COLD_WHITE


def sunset(t):
    def color(position):
        if position >= CASE:
            return there_and_back(ORANGE, PINK, position / 2 - t / 20)
        return PINK if position == GPU else LIGHT_ORANGE
    return color


def stealth(t):
    return lambda position: CYAN


class Wallpaper:
    """Colors of the desktop wallpaper, fading to the new ones when it changes."""
    CHECK, RETRY, FADE = 1, 10, 2  # seconds
    PERIOD = 10  # seconds for one run through the colors
    STEPS = 24  # samples of the color loop

    def __init__(self):
        self.path, self.next_check, self.fade_start = None, 0, 0
        self.old = self.new = [COLD_WHITE] * self.STEPS

    def loop(self, colors):
        """Sample a seamless run from the first color to the last and back."""
        if len(colors) == 1:  # a single color glows brighter and darker
            colors = [colors[0], blend((0, 0, 0), colors[0], 0.35)]
        samples = []
        for step in range(self.STEPS):
            place = (1 - abs(2 * step / self.STEPS - 1)) * (len(colors) - 1)
            index = min(int(place), len(colors) - 2)
            samples.append(blend(colors[index], colors[index + 1], place - index))
        return samples

    def current(self, t):
        if t >= self.fade_start + self.FADE:
            return self.new
        return [blend(a, b, (t - self.fade_start) / self.FADE) for a, b in zip(self.old, self.new)]

    def check(self, t):
        self.next_check = t + self.CHECK
        try:
            path = wallpaper_colors.current_wallpaper()
            if not path or path == self.path:
                return
            # In its own process, so the memory Pillow needs is freed again
            output = subprocess.run([sys.executable, "-B", wallpaper_colors.__file__, path], check=True,
                                    capture_output=True, text=True).stdout
            colors = [tuple(bytes.fromhex(word[1:])) for word in output.rsplit("\t", 1)[1].split()]
        except (OSError, ValueError, IndexError, subprocess.CalledProcessError) as error:
            print(f"Wallpaper not readable, keeping the colors: {error}", flush=True)
            self.next_check = t + self.RETRY
            return
        self.old, self.new = self.current(t), self.loop(colors)
        self.path, self.fade_start = path, t
        print("Wallpaper colors:", *("#%02X%02X%02X" % color for color in colors), flush=True)

    def __call__(self, t):
        if t >= self.next_check:
            self.check(t)
        colors, phase = self.current(t), t / self.PERIOD

        def color(position):
            place = (position / 2 - phase) % 1 * self.STEPS
            index = int(place)
            return blend(colors[index % self.STEPS], colors[(index + 1) % self.STEPS], place - index)
        return color


EFFECTS = {"cycle": cycle, "aurora": aurora, "ice": ice, "sunset": sunset, "stealth": stealth, "wallpaper": Wallpaper()}
