"""Python mirror of glow-garden/src/shared/Economy.luau.

Simulates a greedy player (always buys the best-payback upgrade) and prints how
many minutes of active play each Bloom takes. Run: python3 tools/simulate_economy.py
"""
import math

COST_GROWTH, COST_RATIO, RATE_RATIO = 1.15, 12, 4
BLOOM_BASE, BLOOM_GROWTH = 1_000_000, 8


def cost(i, level):
    return math.floor(10 * COST_RATIO ** (i - 1) * COST_GROWTH ** level)


def rate(i, level):
    return 0 if level <= 0 else 0.5 * RATE_RATIO ** (i - 1) * level * 2 ** (level // 25)


def minutes_to_bloom(blooms, cap_seconds=8 * 3600, step=5):
    levels, glow, t, earned = [0] * 6, 10, 0, 0
    mult = 1 + 0.5 * blooms
    threshold = BLOOM_BASE * BLOOM_GROWTH ** blooms
    while t < cap_seconds:
        per_sec = sum(rate(i + 1, levels[i]) for i in range(6)) * mult
        _, i = min((cost(i + 1, levels[i]) / ((rate(i + 1, levels[i] + 1) - rate(i + 1, levels[i])) * mult), i) for i in range(6))
        if glow >= cost(i + 1, levels[i]):
            glow -= cost(i + 1, levels[i])
            levels[i] += 1
            continue
        t += step
        glow += per_sec * step
        earned += per_sec * step
        if earned >= threshold:
            return round(t / 60)
    return None


if __name__ == "__main__":
    for b in range(4):
        m = minutes_to_bloom(b)
        print(f"Bloom {b + 1}: " + (f"~{m} min of active play" if m else "> 8 hours"))
