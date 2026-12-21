#!/usr/bin/env python3
"""Generate launch wordmark geometry from a real font (Inter Bold).

Extracts the filled outlines of "OpenCode" from Inter-Bold, flattens them
to polygons, and writes:
  * lib/ui/launch_splash_paths.dart  (Flutter: fill paths + trace polylines)
  * tooling/launch_geometry.json     (Python preview renderer)

The trace polyline for each letter is its outline flattened in order, so
the comet rides the true letter edge. The solid word is the font outline
itself (fill), not a stroke of a centreline.
"""
import json, math, os
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import RecordingPen

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT_PATH = os.path.join(ROOT, "assets", "fonts", "Inter-Bold.ttf")
WORD = "OpenCode"
TARGET_H = 200.0   # cap height in design units
TRACKING = 6.0     # extra advance between letters (design units)

def load_bold():
    t = TTFont(FONT_PATH)
    if "fvar" in t:
        from fontTools.varLib.instancer import instantiateVariableFont
        instantiateVariableFont(t, {"wght": 700, "opsz": 32}, inplace=True)
    return t

def flatten(recording, steps=12):
    """RecordingPen ops -> list of polygons (each a list of (x,y))."""
    polys, cur = [], None
    def quad(p0,p1,p2,n):
        pts=[]
        for i in range(1,n+1):
            u=i/n; v=1-u
            pts.append((v*v*p0[0]+2*v*u*p1[0]+u*u*p2[0], v*v*p0[1]+2*v*u*p1[1]+u*u*p2[1]))
        return pts
    def cubic(p0,p1,p2,p3,n):
        pts=[]
        for i in range(1,n+1):
            u=i/n; v=1-u
            pts.append((v**3*p0[0]+3*v*v*u*p1[0]+3*v*u*u*p2[0]+u**3*p3[0],
                        v**3*p0[1]+3*v*v*u*p1[1]+3*v*u*u*p2[1]+u**3*p3[1]))
        return pts
    def quad(p0,p1,p2,n):
        pts=[]
        for i in range(1,n+1):
            u=i/n; v=1-u
            pts.append((v*v*p0[0]+2*v*u*p1[0]+u*u*p2[0], v*v*p0[1]+2*v*u*p1[1]+u*u*p2[1]))
        return pts
    for op, args in recording.value:
        if op == "moveTo":
            if cur and len(cur)>1: polys.append(cur)
            cur=[args[0]]; start=args[0]
        elif op == "lineTo":
            cur.append(args[0])
        elif op == "curveTo":
            p1,p2,p3=args; cur+=cubic(cur[-1],p1,p2,p3,steps)
        elif op == "qCurveTo":
            pts = list(args)
            if pts[-1] is None:
                pts = pts[:-1]
                start = ((pts[-1][0] + pts[0][0]) / 2, (pts[-1][1] + pts[0][1]) / 2)
                cur = [start] if cur is None else cur + [start]
                prev = start
                n = len(pts)
                for j in range(n):
                    ctrl = pts[j]
                    nxt = pts[(j + 1) % n]
                    mid = ((ctrl[0] + nxt[0]) / 2, (ctrl[1] + nxt[1]) / 2)
                    cur += quad(prev, ctrl, mid, steps)
                    prev = mid
            else:
                end = pts[-1]
                offs = pts[:-1]
                prev = cur[-1]
                if not offs:
                    cur.append(end)
                else:
                    for j, ctrl in enumerate(offs):
                        nxt = offs[j + 1] if j + 1 < len(offs) else end
                        mid = ((ctrl[0] + nxt[0]) / 2, (ctrl[1] + nxt[1]) / 2)
                        cur += quad(prev, ctrl, mid, steps)
                        prev = mid
                    cur.append(end)
        elif op == "closePath":
            if cur and len(cur)>1: polys.append(cur)
            cur=None
        elif op == "endPath":
            if cur and len(cur)>1: polys.append(cur)
            cur=None
    if cur and len(cur)>1: polys.append(cur)
    return polys

def build():
    font = load_bold()
    upm = font["head"].unitsPerEm
    gs = font.getGlyphSet()
    hmtx = font["hmtx"]
    cmap = font.getBestCmap()
    # cap height from 'O' bbox height
    def glyph_polys(ch):
        pen = RecordingPen(); gs[cmap[ord(ch)]].draw(pen)
        return flatten(pen)
    o_polys = glyph_polys("O")
    o_h = max(y for poly in o_polys for _,y in poly) - min(y for poly in o_polys for _,y in poly)
    scale = TARGET_H / o_h
    letters = []
    cursor = 0.0
    for ch in WORD:
        gname = cmap[ord(ch)]
        polys = glyph_polys(ch)
        adv = hmtx[gname][0] * scale
        norm = []
        for poly in polys:
            norm.append([[round(x*scale+cursor,3), round(200.0-y*scale,3)] for x,y in poly])
        letters.append({"char": ch, "x": round(cursor,3), "adv": round(adv,3), "polys": norm})
        cursor += adv + TRACKING
    allpts=[p for L in letters for poly in L["polys"] for p in poly]
    minx=min(p[0] for p in allpts); maxx=max(p[0] for p in allpts)
    miny=min(p[1] for p in allpts); maxy=max(p[1] for p in allpts)
    pad=10.0
    view={"minX":minx-pad,"minY":miny-pad,"maxX":maxx+pad,"maxY":maxy+pad}
    return {"font":"Inter-Bold","fontFile":"assets/fonts/Inter-Bold-static.ttf",
            "upm":upm,"fontScale":scale,"baseline":200.0,"capHeight":200.0,
            "strokeWidth":0.0,"viewBox":view,"letters":letters}

def write_dart(data, path):
    L=[]
    L.append("// GENERATED by tooling/gen_launch_geometry.py — do not edit by hand.")
    L.append("// Real Inter Bold outlines for the OpenCode launch wordmark.")
    L.append("import 'dart:ui';")
    L.append("")
    L.append("const double kLaunchStrokeWidth = 0.0;")
    for k,key in [("kLaunchViewMinX","minX"),("kLaunchViewMinY","minY"),("kLaunchViewMaxX","maxX"),("kLaunchViewMaxY","maxY")]:
        L.append(f"const double {k} = {repr(float(data['viewBox'][key]))};")
    L.append("")
    L.append("// Per letter: list of filled outline polygons (design coords).")
    L.append("const List<List<List<Offset>>> kLaunchLetterPolys = <List<List<Offset>>>[")
    for letter in data["letters"]:
        L.append(f"  // {letter['char']}")
        L.append("  <List<Offset>>[")
        for poly in letter["polys"]:
            L.append("    <Offset>[")
            chunk=[]
            for x,y in poly:
                chunk.append(f"Offset({repr(float(x))}, {repr(float(y))})")
                if len(chunk)==6:
                    L.append("      "+", ".join(chunk)+","); chunk=[]
            if chunk: L.append("      "+", ".join(chunk)+",")
            L.append("    ],")
        L.append("  ],")
    L.append("];")
    L.append("")
    open(path,"w").write("\n".join(L))

def main():
    data=build()
    jp=os.path.join(ROOT,"tooling","launch_geometry.json")
    json.dump(data, open(jp,"w"), separators=(",",":"))
    dp=os.path.join(ROOT,"lib","ui","launch_splash_paths.dart")
    write_dart(data, dp)
    v=data["viewBox"]
    print("viewBox",{k:round(x,2) for k,x in v.items()},"w",round(v["maxX"]-v["minX"],2),"h",round(v["maxY"]-v["minY"],2))
    for L in data["letters"]:
        pts=[p for poly in L["polys"] for p in poly]
        print(f"  {L['char']} polys={len(L['polys'])} pts={len(pts)} x=[{min(p[0] for p in pts):.1f},{max(p[0] for p in pts):.1f}] y=[{min(p[1] for p in pts):.1f},{max(p[1] for p in pts):.1f}]")
    print("wrote",jp); print("wrote",dp)

if __name__=="__main__":
    main()
