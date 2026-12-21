#!/usr/bin/env python3
"""Render the OpenCode launch animation preview (clean Inter Bold edition).

Mirrors lib/ui/launch_splash.dart: same Inter Bold glyphs, same timeline,
same easing and layout. Filled letters are rasterised with FreeType via
Pillow; flattened outlines are used for the comet trace.
"""
import argparse
import json
import math
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GEOM = os.path.join(ROOT, "tooling", "launch_geometry.json")
ACCENT = (77, 163, 255)
WHITE = (255, 255, 255)
CORE_TARGET = (243, 248, 255)

W, H = 1080, 2400
FPS = 60
DURATION = 3.2
SR = 2

TRACE_STEP = 0.032
TRACE_SPAN = 0.30


def clamp01(x):
    return 0.0 if x < 0 else (1.0 if x > 1 else x)


def ramp(t, a, b):
    return clamp01((t - a) / (b - a))


def ease_in_out_cubic(t):
    return 4 * t ** 3 if t < 0.5 else 1 - ((-2 * t + 2) ** 3) / 2


def ease_out_cubic(t):
    return 1 - (1 - t) ** 3


def ease_out_expo(t):
    return 1.0 if t >= 1 else 1 - 2 ** (-10 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def lerp3(c0, c1, t):
    return tuple(lerp(c0[i], c1[i], t) for i in range(3))


def srgb(color):
    return np.asarray(color, np.float32) / 255.0


with open(GEOM) as f:
    DATA = json.load(f)

VIEW = DATA["viewBox"]
VIEW_W = VIEW["maxX"] - VIEW["minX"]
VIEW_H = VIEW["maxY"] - VIEW["minY"]
VIEW_CY = VIEW["minY"] + VIEW_H / 2
FONT_PATH = os.path.join(ROOT, DATA["fontFile"])
UPM = float(DATA["upm"])
FONT_SCALE = float(DATA["fontScale"])
BASELINE = float(DATA["baseline"])


class Letter:
    def __init__(self, d):
        self.char = d["char"]
        self.x = float(d["x"])
        self.polys = [np.asarray(poly, dtype=np.float64) for poly in d["polys"]]
        pts = []
        for poly in self.polys:
            pts.extend([tuple(q) for q in poly])
        self.pts = np.asarray(pts, dtype=np.float64)
        seg = np.linalg.norm(np.diff(self.pts, axis=0), axis=1)
        self.cum = np.concatenate([[0.0], np.cumsum(seg)])
        self.length = float(self.cum[-1]) if len(self.cum) else 0.0

    def _at(self, d):
        d = max(0.0, min(self.length, d))
        idx = int(np.searchsorted(self.cum, d, side="right") - 1)
        idx = max(0, min(idx, len(self.pts) - 2))
        seg = self.cum[idx + 1] - self.cum[idx]
        f = 0.0 if seg <= 1e-9 else (d - self.cum[idx]) / seg
        return self.pts[idx] + (self.pts[idx + 1] - self.pts[idx]) * f

    def slice(self, d0, d1):
        d0 = max(0.0, min(self.length, d0))
        d1 = max(d0, min(self.length, d1))
        out = [self._at(d0)]
        for j in range(len(self.pts)):
            if d0 < self.cum[j] < d1:
                out.append(self.pts[j])
        out.append(self._at(d1))
        if len(out) < 2:
            out.append(out[0])
        return out

    def point(self, d):
        return self._at(d)


LETTERS = [Letter(d) for d in DATA["letters"]]

_FONT_CACHE = {}


def font_for(px):
    key = int(round(px))
    if key not in _FONT_CACHE:
        _FONT_CACHE[key] = ImageFont.truetype(FONT_PATH, key)
    return _FONT_CACHE[key]


def add_mask(acc, mask, x0, y0, color, alpha):
    if alpha <= 0:
        return
    h, w = mask.shape
    x0 = int(round(x0))
    y0 = int(round(y0))
    x1, y1 = x0 + w, y0 + h
    cx0, cy0 = max(0, x0), max(0, y0)
    cx1, cy1 = min(W, x1), min(H, y1)
    if cx1 <= cx0 or cy1 <= cy0:
        return
    sub = mask[(cy0 - y0):(cy1 - y0), (cx0 - x0):(cx1 - x0)]
    acc[cy0:cy1, cx0:cx1] += sub[:, :, None] * srgb(color) * alpha


def add_radial(acc, cx, cy, radius, color, amount, stops):
    if amount <= 0.001:
        return
    x0 = max(0, int(cx - radius) - 2)
    x1 = min(W, int(cx + radius) + 3)
    y0 = max(0, int(cy - radius) - 2)
    y1 = min(H, int(cy + radius) + 3)
    if x1 <= x0 or y1 <= y0:
        return
    ys, xs = np.mgrid[y0:y1, x0:x1]
    r = np.sqrt((xs + 0.5 - cx) ** 2 + (ys + 0.5 - cy) ** 2) / radius
    pos, vals = zip(*stops)
    a = np.interp(r, pos, vals).astype(np.float32) * amount
    acc[y0:y1, x0:x1] += a[:, :, None] * srgb(color)


def add_dot(acc, cx, cy, scale, life):
    if life <= 0.001:
        return
    R = 36.0 * scale
    win = 2.8 * R
    x0 = max(0, int(cx - win) - 1)
    x1 = min(W, int(cx + win) + 2)
    y0 = max(0, int(cy - win) - 1)
    y1 = min(H, int(cy + win) + 2)
    if x1 <= x0 or y1 <= y0:
        return
    ys, xs = np.mgrid[y0:y1, x0:x1]
    dx = xs + 0.5 - cx
    dy = ys + 0.5 - cy
    r = np.sqrt(dx * dx + dy * dy)
    glow = 0.42 * np.exp(-(r / (0.40 * R)) ** 2) + 0.14 * np.exp(-(r / (0.85 * R)) ** 2)
    acc[y0:y1, x0:x1] += (glow.astype(np.float32) * life)[:, :, None] * srgb(ACCENT)
    hot = lerp3(ACCENT, WHITE, 0.78)
    for rad, col, a in [(6.4 * scale, hot, 0.90), (3.1 * scale, WHITE, 0.98)]:
        m = np.clip(rad - r + 0.5, 0, 1).astype(np.float32) * a * life
        acc[y0:y1, x0:x1] += m[:, :, None] * srgb(col)


def render_frame(t):
    top = np.array([8, 11, 17], np.float32) / 255.0
    mid = np.array([5, 7, 11], np.float32) / 255.0
    bot = np.array([2, 3, 5], np.float32) / 255.0
    g = np.linspace(0, 1, H, dtype=np.float32)[:, None]
    acc = np.where(g < 0.5, top + (mid - top) * (g * 2), mid + (bot - mid) * ((g - 0.5) * 2))
    acc = np.broadcast_to(acc[:, None, :], (H, W, 3)).astype(np.float32).copy()
    yy, xx = np.mgrid[0:H, 0:W]
    rr = np.sqrt(((xx - W / 2) / (W * 0.9)) ** 2 + ((yy - H / 2) / (H * 0.9)) ** 2)
    vig = 1 - np.clip((rr - 0.60) / 0.45, 0, 1) * 0.55
    acc *= vig[:, :, None].astype(np.float32)

    cam = lerp(0.985, 1.0, ease_out_cubic(ramp(t, 0.0, 0.72)))
    scale0 = W * 0.84 / VIEW_W
    center_y = H * 0.452
    origin_x = (W - VIEW_W * scale0) / 2 - VIEW["minX"] * scale0
    origin_y = center_y - VIEW_CY * scale0
    cx_c = W / 2
    scale = scale0 * cam
    origin_xp = cx_c + (origin_x - cx_c) * cam
    origin_yp = center_y + (origin_y - center_y) * cam

    fill_global = ease_out_cubic(ramp(t, 0.50, 0.78))
    core_color = lerp3(ACCENT, CORE_TARGET, fill_global)
    hot_color = lerp3(ACCENT, WHITE, 0.78)
    thin_color = lerp3(ACCENT, WHITE, 0.45)

    bloom_p = ease_out_cubic(ramp(t, 0.48, 0.82))
    if bloom_p > 0:
        add_radial(acc, cx_c, center_y, W * 0.58, ACCENT, 0.10 * bloom_p,
                   [(0.0, 1.0), (0.45, 0.4), (1.0, 0.0)])
    if t > 0.86:
        breathe = 0.5 + 0.5 * math.sin((t - 0.86) / 0.14 * math.pi)
        add_radial(acc, cx_c, center_y, W * 0.58, ACCENT, 0.05 + 0.02 * breathe,
                   [(0.0, 1.0), (0.45, 0.4), (1.0, 0.0)])

    all_x = [origin_xp + p[0] * scale for letter in LETTERS for p in letter.pts]
    all_y = [origin_yp + p[1] * scale for letter in LETTERS for p in letter.pts]
    pad = int(math.ceil(62 * scale)) + 10
    rx0 = max(0, int(math.floor(min(all_x))) - pad)
    rx1 = min(W, int(math.ceil(max(all_x))) + pad)
    ry0 = max(0, int(math.floor(min(all_y))) - pad)
    ry1 = min(H, int(math.ceil(max(all_y))) + pad)
    rw, rh = rx1 - rx0, ry1 - ry0

    def to_local(px, py):
        return ((origin_xp + px * scale - rx0) * SR, (origin_yp + py * scale - ry0) * SR)

    def draw_poly(img, pts, width_px):
        d = ImageDraw.Draw(img)
        seq = [to_local(p[0], p[1]) for p in pts]
        wpx = max(1, int(round(width_px)))
        r = max(0.6, width_px / 2.0)
        for i in range(len(seq) - 1):
            d.line([seq[i], seq[i + 1]], fill=255, width=wpx)
        for (px, py) in seq:
            d.ellipse([px - r, py - r, px + r, py + r], fill=255)

    font = font_for(UPM * FONT_SCALE * scale * SR)
    union = np.zeros((rh, rw), np.float32)

    for i, letter in enumerate(LETTERS):
        ts = i * TRACE_STEP
        trace_i = ease_in_out_cubic(ramp(t, ts, ts + TRACE_SPAN))
        fs_ = ts + TRACE_SPAN - 0.07
        fill_i = ease_out_expo(ramp(t, fs_, fs_ + 0.20))
        fill_a = ramp(t, fs_, fs_ + 0.08)
        skel_life = clamp01(1 - ramp(t, fs_ + 0.04, fs_ + 0.20))

        if skel_life > 0.001 and trace_i > 0.001:
            dist = min(letter.length, max(0.0, trace_i * letter.length))
            if dist > 0.4:
                seg = letter.slice(0, dist)
                img = Image.new("L", (rw * SR, rh * SR), 0)
                draw_poly(img, seg, 5.0 * scale * SR)
                add_mask(acc, np.asarray(img.resize((rw, rh), Image.LANCZOS), np.float32) / 255.0,
                         rx0, ry0, ACCENT, 0.35 * skel_life)
                img = Image.new("L", (rw * SR, rh * SR), 0)
                draw_poly(img, seg, 1.8 * scale * SR)
                add_mask(acc, np.asarray(img.resize((rw, rh), Image.LANCZOS), np.float32) / 255.0,
                         rx0, ry0, thin_color, 0.85 * skel_life)

        if fill_a > 0.001:
            img = Image.new("L", (rw * SR, rh * SR), 0)
            d = ImageDraw.Draw(img)
            lx, ly = to_local(letter.x, BASELINE)
            d.text((lx, ly), letter.char, font=font, fill=255, anchor="ls")
            m = np.asarray(img.resize((rw, rh), Image.LANCZOS), np.float32) / 255.0
            union = np.maximum(union, m * fill_a)

        head_life = ramp(t, ts, ts + 0.035) * (1 - ramp(t, ts + TRACE_SPAN - 0.045, ts + TRACE_SPAN + 0.01))
        if head_life > 0.001 and trace_i > 0.001:
            dist = min(letter.length, max(0.0, trace_i * letter.length))
            for seg_len, width_u, alpha in [(90.0, 2.6, 0.16), (45.0, 4.2, 0.34)]:
                if dist < 0.5:
                    continue
                img = Image.new("L", (rw * SR, rh * SR), 0)
                draw_poly(img, letter.slice(max(0.0, dist - seg_len), dist), width_u * scale * SR)
                add_mask(acc, np.asarray(img.resize((rw, rh), Image.LANCZOS), np.float32) / 255.0,
                         rx0, ry0, hot_color, alpha * head_life)
            p = letter.point(dist)
            add_dot(acc, origin_xp + p[0] * scale, origin_yp + p[1] * scale, scale, head_life)

    if union.max() > 0.001:
        blur = Image.fromarray((np.clip(union, 0, 1) * 255).astype(np.uint8)).filter(
            ImageFilter.GaussianBlur(7.0 * SR))
        glow_m = np.asarray(blur, np.float32) / 255.0
        add_mask(acc, glow_m, rx0, ry0, ACCENT, 0.50)
        add_mask(acc, union, rx0, ry0, core_color, 1.0)

        sweep = ramp(t, 0.60, 0.86)
        band = lerp(-0.25, 1.25, sweep)
        ys, xs = np.mgrid[0:rh, 0:rw]
        bx0 = origin_xp + VIEW["minX"] * scale
        word_w = VIEW_W * scale
        u = (xs + rx0 + 0.5 - bx0) / word_w
        sheen = np.exp(-((u - band) / 0.16) ** 2).astype(np.float32) * 0.45
        add_mask(acc, union * sheen, rx0, ry0, lerp3(core_color, WHITE, 0.85), 1.0)

    sub_p = ramp(t, 0.74, 0.92)
    if sub_p > 0:
        rise = ease_out_cubic(sub_p)
        word_bottom = origin_yp + VIEW["maxY"] * scale
        rule_y = word_bottom + W * 0.045 + (1 - rise) * W * 0.012
        sub_cy = rule_y + W * 0.038 + (1 - rise) * W * 0.014
        rule_half = VIEW_W * scale * 0.16 * ease_out_cubic(ramp(t, 0.70, 0.88))
        if rule_half > 1:
            x0 = max(0, int(cx_c - rule_half))
            x1 = min(W, int(cx_c + rule_half))
            xs_row = np.arange(x0, x1, dtype=np.float32)
            fall = np.clip(1 - np.abs(xs_row - cx_c) / max(rule_half, 1), 0, 1).astype(np.float32)
            y0 = max(0, int(rule_y - 1))
            y1 = min(H, int(rule_y + 2))
            acc[y0:y1, x0:x1] += (fall[None, :] * 0.55 * sub_p)[:, :, None] * srgb(ACCENT)

        fs = W * 0.030
        ssr = 3
        key = int(round(fs * ssr))
        if key not in _SUB_CACHE:
            fnt = ImageFont.truetype(FONT_PATH, int(key))
            chars = list("FOR ANDROID")
            sp = fs * 0.42 * ssr
            widths = [fnt.getlength(c) for c in chars]
            total = sum(widths) + sp * (len(chars) - 1)
            asc, desc = fnt.getmetrics()
            hh = asc + desc
            pdx = int(fs * ssr)
            img = Image.new("L", (int(math.ceil(total)) + 8 + 2 * pdx, hh + 8 + 2 * pdx), 0)
            dd = ImageDraw.Draw(img)
            x = pdx + 4.0
            for c, wd in zip(chars, widths):
                dd.text((x, pdx + 4), c, font=fnt, fill=255, anchor="la")
                x += wd + sp
            _SUB_CACHE[key] = np.asarray(
                img.resize((img.width // ssr, img.height // ssr), Image.LANCZOS), np.float32) / 255.0
        sprite = _SUB_CACHE[key]
        sh, sw = sprite.shape
        px = int(round(cx_c - sw / 2))
        py = int(round(sub_cy - sh / 2))
        add_mask(acc, sprite, px, py, lerp3(WHITE, ACCENT, 0.12), 0.62 * sub_p)

    np.clip(acc, 0.0, 1.0, out=acc)
    return (acc * 255.0 + 0.5).astype(np.uint8)


_SUB_CACHE = {}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--contact", action="store_true")
    ap.add_argument("--times", default="")
    ap.add_argument("--out", default="/root/workspace/launch_splash_preview.mp4")
    args = ap.parse_args()

    if args.contact:
        times = [0.02, 0.12, 0.22, 0.32, 0.42, 0.52, 0.62, 0.72, 0.82, 0.90, 0.98]
        if args.times:
            times = [float(x) for x in args.times.split(",")]
        thumbs = []
        for tt in times:
            thumbs.append(Image.fromarray(render_frame(tt)).resize((W // 3, H // 3), Image.LANCZOS))
            print("contact frame", tt, flush=True)
        cols = 6 if len(thumbs) > 5 else len(thumbs)
        rows = (len(thumbs) + cols - 1) // cols
        tw, th = thumbs[0].size
        sheet = Image.new("RGB", (cols * tw, rows * th), (0, 0, 0))
        for i, im in enumerate(thumbs):
            sheet.paste(im, ((i % cols) * tw, (i // cols) * th))
        sheet.save("/root/workspace/launch_contact_sheet.png")
        print("wrote contact sheet")
        return

    n = int(round(DURATION * FPS))
    ffmpeg = "/opt/python/lib/python3.12/site-packages/imageio_ffmpeg/binaries/ffmpeg-linux-aarch64-v9.0.2"
    cmd = [
        ffmpeg, "-y", "-loglevel", "error",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
        "-an", "-vcodec", "libx264", "-pix_fmt", "yuv420p",
        "-preset", "slow", "-crf", "16", "-movflags", "+faststart",
        args.out,
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for i in range(n):
        t = i / FPS
        frame = render_frame(t)
        proc.stdin.write(frame.tobytes())
        if i % 12 == 0:
            print(f"frame {i}/{n}  t={t:.2f}", flush=True)
    proc.stdin.close()
    proc.wait()
    if proc.returncode != 0:
        sys.exit("ffmpeg failed")

    poster = Image.fromarray(render_frame(0.97))
    poster.save("/root/workspace/launch_splash_poster.png")
    print("wrote", args.out)
    print("wrote poster")


if __name__ == "__main__":
    main()
