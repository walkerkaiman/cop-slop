#!/usr/bin/env bash
# Does the sun preset in scripts/art.gd agree with its HDRI?  bash art/probes/sun_check.sh <hdri_key>
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$(mktemp -d)"
GODOT="$(ls "$REPO"/tools/Godot* | head -1)"
( cd "$REPO" && timeout 90 xvfb-run -a -s "-screen 0 800x800x24" "$GODOT" --path . --resolution 800x800 --script res://art/probes/sun_probe.gd -- "$1" "$OUT" 2>&1 | grep -E "ERROR" )
python3 - "$OUT" <<'PY'
import sys, struct, zlib
def gray(path):
    d = open(path, "rb").read(); pos = 8; idat = b""
    while pos < len(d):
        n, t = struct.unpack(">I4s", d[pos:pos+8])
        if t == b"IHDR": w, h, depth, ctype = struct.unpack(">IIBB", d[pos+8:pos+18])
        if t == b"IDAT": idat += d[pos+8:pos+8+n]
        pos += 12 + n
    bpp = {2: 3, 6: 4}[ctype]; raw = zlib.decompress(idat); stride = w * bpp; rows = []; prev = bytearray(stride)
    for y in range(h):
        f = raw[y*(stride+1)]; line = bytearray(raw[y*(stride+1)+1:(y+1)*(stride+1)])
        for i in range(stride):
            a = line[i-bpp] if i >= bpp else 0; b = prev[i]; c = prev[i-bpp] if i >= bpp else 0
            if f == 1: line[i] = (line[i] + a) & 255
            elif f == 2: line[i] = (line[i] + b) & 255
            elif f == 3: line[i] = (line[i] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c; pa, pb, pc = abs(p-a), abs(p-b), abs(p-c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append([sum(line[x*bpp:x*bpp+3]) / 3 for x in range(w)]); prev = line
    return w, h, rows
w, h, sun = gray(sys.argv[1] + "/sun.png")
peak = max(max(r) for r in sun)
pts = [(x, y) for y in range(h) for x in range(w) if sun[y][x] >= peak - 1]
cx = sum(p[0] for p in pts) / len(pts) / w; cy = sum(p[1] for p in pts) / len(pts) / h
w, h, pole = gray(sys.argv[1] + "/pole.png")
flat = sorted(v for r in pole for v in r); med = flat[len(flat)//2]
dark = [(x, y) for y in range(h) for x in range(w) if pole[y][x] < med * 0.9]
sx = sum(p[0] for p in dark) / max(len(dark), 1) - w / 2; sy = sum(p[1] for p in dark) / max(len(dark), 1) - h / 2
ok = abs(cx - 0.5) < 0.06 and abs(cy - 0.5) < 0.06
print(f"sun disc at ({cx:.2f}, {cy:.2f}) of the frame aimed at the preset (want 0.50, 0.50); "
      f"pole shadow {len(dark)} px, offset ({sx:.0f}, {sy:.0f}) px  ->  {'OK' if ok else 'MISMATCH'}")
PY
rm -rf "$OUT"
