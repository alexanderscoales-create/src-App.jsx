"""Python mirror of skyward-seed/src/shared/Course.luau + Rng.luau.

Checks that every jump in every daily tower is physically possible with default
character physics, and that platforms never overlap. Keep it in sync with the
Luau files when you change generation. Run: python3 tools/check_course.py
"""
import math

M = 0xFFFFFFFF


class Rng:
    def __init__(self, seed):
        self.st = int(math.floor(seed)) & M or 0x9E3779B9
        for _ in range(8):
            self.u()

    def u(self):
        x = self.st
        x ^= (x << 13) & M
        x ^= x >> 17
        x ^= (x << 5) & M
        self.st = x & M
        return self.st

    def f(self):
        return self.u() / 4294967296

    def r(self, a, b):
        return a + (b - a) * self.f()

    def c(self, p):
        return self.f() < p


def reach(rise):  # physical max edge gap (no safety margin)
    t = (50 + math.sqrt(max(0, 2500 - 392.4 * rise))) / 196.2
    return 16 * t + 1.5


def max_gap_for(rise):
    return 0.85 * reach(rise)


def pick(rng, d, prev):
    hc = 0.15 + 0.5 * d
    if prev not in ("normal", "checkpoint", "start") and d < 0.5:
        hc *= 0.4
    if not rng.c(hc):
        return "normal"
    r = rng.f()
    return "narrow" if r < .3 else "phase" if r < .55 else "crumble" if r < .8 else "bounce"


def generate(seed, count=100, every=10):
    rng = Rng(seed)
    out = []
    heading = rng.r(0, 2 * math.pi)
    prev = dict(i=0, kind="start", x=0, y=6, z=0, sx=16, sz=16, gap=0, rise=0)
    out.append(prev)
    for i in range(1, count + 1):
        d = min(max(i / count, 0), 1)
        kind = "summit" if i == count else "checkpoint" if i % every == 0 else pick(rng, d, prev["kind"])
        size = 9 - 4.5 * d + rng.r(-.5, .5)
        sx = sz = size
        if kind == "checkpoint":
            sx = sz = 12
        elif kind == "summit":
            sx = sz = 20
        elif kind == "narrow":
            sx, sz = 2, 10 + 4 * d
        heading += rng.r(-.9, .9)
        gap = 3 + (9 - 3) * (0.35 + 0.65 * d) * rng.r(.6, 1)
        rise = rng.r(1, 2 + (4.5 - 2) * d)
        if prev["kind"] == "bounce":
            rise, gap = 14, min(gap, 6)
        if kind in ("checkpoint", "summit"):
            gap = min(gap, 6)
        if prev["kind"] != "bounce":
            gap = min(gap, max_gap_for(rise))
        pr = prev["sz"] / 2 if prev["kind"] == "narrow" else max(prev["sx"], prev["sz"]) / 2
        dist = pr + gap + max(sx, sz) / 2
        p = dict(i=i, kind=kind, x=prev["x"] + math.cos(heading) * dist, y=prev["y"] + rise,
                 z=prev["z"] + math.sin(heading) * dist, sx=sx, sz=sz, gap=gap, rise=rise)
        out.append(p)
        prev = p
    return out


if __name__ == "__main__":
    days = range(20400, 20800)
    impossible = overlaps = 0
    for seed in days:
        c = generate(seed)
        for p in c[1:]:
            if c[p["i"] - 1]["kind"] != "bounce" and p["gap"] > reach(p["rise"]):
                impossible += 1
        for a in range(len(c)):
            for b in range(a + 2, len(c)):
                A, B = c[a], c[b]
                if abs(A["y"] - B["y"]) < 5 and math.hypot(A["x"] - B["x"], A["z"] - B["z"]) < (max(A["sx"], A["sz"]) + max(B["sx"], B["sz"])) / 2:
                    overlaps += 1
    print(f"{len(days)} days checked: {impossible} impossible jumps, {overlaps} overlapping platforms")
    raise SystemExit(1 if impossible or overlaps else 0)
