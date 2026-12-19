#!/usr/bin/env bash
# Regenerate export_icons/ (icon.ico, icon.icns, icon_1024.png) from an SVG (macOS only).
# Usage: queens-gameplay/tools/make_icons.sh [path/to/icon.svg]   (default: icon.svg)
# Needs: qlmanage + iconutil (built into macOS), python3 with Pillow.
# The SVG should be square; transparent corners are kept by a rounded-rect mask
# (QuickLook renders transparency as white). Edit RADIUS below (0 = square icon).
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SVG="${1:-$PROJECT_DIR/icon.svg}"
OUT="$PROJECT_DIR/export_icons"
RADIUS="${RADIUS:-128}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# Force a 1024x1024 render: keep the original size as viewBox if none is set.
python3 -I - "$SVG" "$TMP/big.svg" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r'<svg[^>]*>', s); tag = m.group(0)
w = re.search(r'\bwidth="([\d.]+)', tag); h = re.search(r'\bheight="([\d.]+)', tag)
new = re.sub(r'\s(width|height)="[^"]*"', '', tag)
if 'viewBox' not in new and w and h:
    new = new.replace('<svg', f'<svg viewBox="0 0 {w.group(1)} {h.group(1)}"', 1)
new = new.replace('<svg', '<svg width="1024" height="1024"', 1)
open(sys.argv[2], 'w').write(s.replace(tag, new, 1))
PY
qlmanage -t -s 1024 -o "$TMP" "$TMP/big.svg" >/dev/null 2>&1
mkdir -p "$OUT" "$TMP/icon.iconset"
python3 -I - "$TMP" "$OUT" "$RADIUS" <<'PY'
import os, sys
from PIL import Image, ImageDraw
tmp, out, radius = sys.argv[1], sys.argv[2], int(sys.argv[3])
im = Image.open(os.path.join(tmp, 'big.svg.png')).convert('RGBA').resize((1024, 1024))
if radius > 0:
    mask = Image.new('L', im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, 1023, 1023), radius=radius, fill=255)
    im.putalpha(mask)
im.save(os.path.join(out, 'icon_1024.png'))
im.save(os.path.join(out, 'icon.ico'), sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
for s in (16, 32, 128, 256, 512):
    im.resize((s, s), Image.LANCZOS).save(f'{tmp}/icon.iconset/icon_{s}x{s}.png')
    im.resize((s * 2, s * 2), Image.LANCZOS).save(f'{tmp}/icon.iconset/icon_{s}x{s}@2x.png')
PY
iconutil -c icns -o "$OUT/icon.icns" "$TMP/icon.iconset"
echo "Wrote $OUT/{icon.ico,icon.icns,icon_1024.png}"
