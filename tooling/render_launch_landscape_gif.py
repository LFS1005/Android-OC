#!/usr/bin/env python3
"""Render the launch animation as a landscape GIF for the README."""
import argparse
import importlib.util
import os
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent


def load_renderer():
    spec = importlib.util.spec_from_file_location('render_launch_preview', ROOT / 'tooling' / 'render_launch_preview.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default=str(ROOT / 'docs' / 'launch_splash_landscape.gif'))
    ap.add_argument('--width', type=int, default=960)
    ap.add_argument('--height', type=int, default=540)
    ap.add_argument('--fps', type=int, default=30)
    ap.add_argument('--colors', type=int, default=96)
    args = ap.parse_args()

    m = load_renderer()
    m.W, m.H = args.width, args.height
    n = int(round(m.DURATION * args.fps))
    frames = []
    for i in range(n):
        t = i / args.fps
        rgb = Image.fromarray(m.render_frame(t))
        pal = rgb.convert('P', palette=Image.Palette.ADAPTIVE, colors=args.colors, dither=Image.Dither.FLOYDSTEINBERG)
        frames.append(pal)
        if i % 12 == 0:
            print(f'frame {i}/{n} t={t:.2f}', flush=True)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    frames[0].save(
        out,
        save_all=True,
        append_images=frames[1:],
        duration=int(round(1000 / args.fps)),
        loop=0,
        optimize=True,
        disposal=2,
    )
    print('wrote', out, f'{out.stat().st_size / 1024:.0f} KB', f'{args.width}x{args.height}@{args.fps}')


if __name__ == '__main__':
    main()
