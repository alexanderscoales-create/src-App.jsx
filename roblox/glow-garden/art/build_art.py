"""Glow Garden store art as SVG: thumbnail (1920x1080) and icon (512x512).
Run: python3 build_art.py && node render_art.js"""
import math
import random

random.seed(11)
PODS = ["#78FFAA", "#6ED2FF", "#BE8CFF", "#FF8CD2", "#FFC864", "#FFFFFF"]


def defs():
    g = ['<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0b0a24"/>'
         '<stop offset="0.6" stop-color="#2a1b5e"/><stop offset="1" stop-color="#5a2c7a"/></linearGradient>',
         '<linearGradient id="hill" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#143a34"/><stop offset="1" stop-color="#081a1c"/></linearGradient>',
         '<linearGradient id="hill2" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1d2a55"/><stop offset="1" stop-color="#0d1330"/></linearGradient>',
         '<linearGradient id="streak" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0"/><stop offset="1" stop-color="#fff5c8"/></linearGradient>',
         '<filter id="soft" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="6"/></filter>']
    for i, c in enumerate(PODS):
        g.append(f'<radialGradient id="glow{i}"><stop offset="0" stop-color="{c}" stop-opacity="0.95"/>'
                 f'<stop offset="0.35" stop-color="{c}" stop-opacity="0.45"/><stop offset="1" stop-color="{c}" stop-opacity="0"/></radialGradient>')
        g.append(f'<radialGradient id="orb{i}" cx="0.38" cy="0.32"><stop offset="0" stop-color="#ffffff"/>'
                 f'<stop offset="0.45" stop-color="{c}"/><stop offset="1" stop-color="{c}" stop-opacity="0.85"/></radialGradient>')
    return "<defs>" + "".join(g) + "</defs>"


def stars(w, h, n):
    out = []
    for _ in range(n):
        x, y, r = random.uniform(0, w), random.uniform(0, h * 0.62), random.uniform(0.8, 2.6)
        out.append(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{r:.1f}" fill="#fff" opacity="{random.uniform(0.35, 0.95):.2f}"/>')
    return "".join(out)


def streaks(w, h, n, scale=1.0):
    out = []
    for _ in range(n):
        x, y, L = random.uniform(w * 0.05, w * 0.95), random.uniform(0, h * 0.45), random.uniform(120, 300) * scale
        out.append(f'<g transform="translate({x:.0f} {y:.0f}) rotate(28)"><rect x="{-L:.0f}" y="-3" width="{L:.0f}" height="{6 * scale:.0f}" rx="3" fill="url(#streak)"/>'
                   f'<circle r="{9 * scale:.0f}" fill="#fff8d8"/><circle r="{22 * scale:.0f}" fill="#fff2b0" opacity="0.35"/></g>')
    return "".join(out)


def pod(x, ground, i, size, stem):
    cy = ground - stem
    sway = 14 if i % 2 else -14
    return (f'<path d="M {x} {ground} Q {x + sway} {ground - stem / 2} {x} {cy + size * 0.6}" stroke="#2f7a5c" stroke-width="{max(6, size * 0.12):.0f}" fill="none" stroke-linecap="round"/>'
            f'<path d="M {x} {ground - stem * 0.45} q {-size * 0.9} {-size * 0.2} {-size * 1.1} {-size * 0.8} q {size * 0.9} {0} {size * 1.1} {size * 0.8}Z" fill="#2f7a5c"/>'
            f'<circle cx="{x}" cy="{cy}" r="{size * 3.2}" fill="url(#glow{i})"/>'
            f'<circle cx="{x}" cy="{cy}" r="{size}" fill="url(#orb{i})"/>'
            f'<ellipse cx="{x - size * 0.3}" cy="{cy - size * 0.35}" rx="{size * 0.28}" ry="{size * 0.18}" fill="#fff" opacity="0.8"/>'
            f'<ellipse cx="{x}" cy="{ground + 6}" rx="{size * 2.2}" ry="{size * 0.4}" fill="{PODS[i]}" opacity="0.18"/>')


def thumbnail():
    w, h = 1920, 1080
    hills = (f'<path d="M0 720 Q 380 560 760 680 T 1500 640 T 1920 700 L1920 1080 L0 1080Z" fill="url(#hill2)"/>'
             f'<path d="M0 840 Q 480 720 960 800 T 1920 790 L1920 1080 L0 1080Z" fill="url(#hill)"/>')
    xs = [250, 520, 800, 1120, 1400, 1670]
    sizes = [44, 52, 62, 70, 60, 84]
    stems = [150, 190, 230, 270, 210, 330]
    pods = "".join(pod(x, 860 + (i % 3) * 22, i, sizes[i], stems[i]) for i, x in enumerate(xs))
    title = ('<g style="font-family:\'Inter Display\',Inter,Arial,sans-serif;font-weight:900;letter-spacing:-0.02em" text-anchor="middle">'
             '<text x="960" y="300" font-size="230" fill="#7cf7c0" opacity="0.5" filter="url(#soft)">GLOW GARDEN</text>'
             '<text x="960" y="300" font-size="230" fill="#ffffff">GLOW GARDEN</text>'
             '<text x="960" y="400" font-size="74" fill="#ffd77a" style="letter-spacing:0.12em">★ STARFALL ★</text></g>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}">{defs()}'
            f'<rect width="{w}" height="{h}" fill="url(#sky)"/>{stars(w, h, 170)}{streaks(w, h, 9)}{hills}{pods}{title}</svg>')


def icon():
    w = h = 512
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}">{defs()}'
            f'<rect width="{w}" height="{h}" fill="url(#sky)"/>{stars(w, h, 40)}{streaks(w, h, 3, 0.55)}'
            f'<path d="M0 400 Q 256 330 512 400 L512 512 L0 512Z" fill="url(#hill)"/>'
            f'{pod(150, 420, 0, 46, 120)}{pod(256, 430, 3, 78, 210)}{pod(372, 420, 1, 52, 140)}</svg>')


open("thumbnail.svg", "w").write(thumbnail())
open("icon.svg", "w").write(icon())
print("wrote thumbnail.svg and icon.svg")
