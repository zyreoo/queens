#!/usr/bin/env bash
# Regenerate every app icon and the splash image from one SVG.
#
# Usage: queens-gameplay/tools/make_icons.sh [path/to/icon.svg]   (default: icon.svg)
#        GODOT=/path/to/godot tools/make_icons.sh
#
# Needs: Godot (renders the SVG), python3 with Pillow; iconutil (macOS) for icon.icns.
# Writes:
#   export_icons/icon.ico, icon.icns, icon_1024.png     desktop (rounded corners)
#   export_icons/ios/icon_<size>.png                    opaque, square: iOS rounds them itself
#   export_icons/android/{main,foreground,background,monochrome}.png
#   assets/splash.png                                   boot splash (artwork without background)
#
# The SVG must be square. The element with id="bg" is the background: it is left out
# of the Android foreground, the monochrome icon and the splash. RADIUS = desktop corner
# radius at 1024 px (0 = square).
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$PROJECT_DIR/tools/_godot.sh"
SVG="${1:-$PROJECT_DIR/icon.svg}"
RADIUS="${RADIUS:-128}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
grep -q 'id="bg"' "$SVG" || { echo "$SVG needs an element with id=\"bg\" (the background)" >&2; exit 1; }

python3 -I - "$SVG" "$TMP/fg.svg" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
open(sys.argv[2], 'w').write(re.sub(r'<[a-z]+ [^>]*id="bg"[^>]*/>', '', s, count=1))
PY
printf 'config_version=5\n' > "$TMP/project.godot"   # without a project Godot opens its project manager
render() { "$GODOT" --headless --quit-after 200 --path "$TMP" -s "$PROJECT_DIR/tools/render_svg.gd" -- "$1" "$2" 1024 >/dev/null; }
render "$SVG" "$TMP/full.png"
render "$TMP/fg.svg" "$TMP/fg.png"

python3 -I - "$TMP" "$PROJECT_DIR" "$RADIUS" <<'PY'
import os, sys
from PIL import Image, ImageDraw
tmp, project, radius = sys.argv[1], sys.argv[2], int(sys.argv[3])
out = os.path.join(project, 'export_icons')
for d in ('ios', 'android'):
    os.makedirs(os.path.join(out, d), exist_ok=True)
os.makedirs(f'{tmp}/icon.iconset', exist_ok=True)
full = Image.open(f'{tmp}/full.png').convert('RGBA')
fg = Image.open(f'{tmp}/fg.png').convert('RGBA')
L = Image.LANCZOS

# Desktop
im = full.copy()
if radius > 0:
    mask = Image.new('L', im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, 1023, 1023), radius=radius, fill=255)
    im.putalpha(mask)
im.save(f'{out}/icon_1024.png')
im.save(f'{out}/icon.ico', sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
for s in (16, 32, 128, 256, 512):
    im.resize((s, s), L).save(f'{tmp}/icon.iconset/icon_{s}x{s}.png')
    im.resize((s * 2, s * 2), L).save(f'{tmp}/icon.iconset/icon_{s}x{s}@2x.png')

# iOS: no alpha channel at all (App Store Connect rejects it)
bg = full.getpixel((4, 4))[:3]
flat = Image.new('RGB', full.size, bg)
flat.paste(full, mask=full.getchannel('A'))
for s in (40, 58, 60, 76, 80, 87, 114, 120, 128, 136, 152, 167, 180, 192, 1024):
    flat.resize((s, s), L).save(f'{out}/ios/icon_{s}.png')

# Android: legacy 192 + adaptive layers (artwork inside the central 66% safe zone)
flat.resize((192, 192), L).save(f'{out}/android/main.png')
Image.new('RGB', (432, 432), bg).save(f'{out}/android/background.png')
art = fg.crop(fg.getbbox())
k = 250.0 / max(art.size)
small = art.resize((round(art.width * k), round(art.height * k)), L)
layer = Image.new('RGBA', (432, 432), (0, 0, 0, 0))
layer.paste(small, ((432 - small.width) // 2, (432 - small.height) // 2))
layer.save(f'{out}/android/foreground.png')
white = Image.new('RGBA', layer.size, (255, 255, 255, 0))
white.putalpha(layer.getchannel('A'))
white.save(f'{out}/android/monochrome.png')

# Splash: the artwork alone; the colour behind it is boot_splash/bg_color
k = 320.0 / max(art.size)
art.resize((round(art.width * k), round(art.height * k)), Image.NEAREST).save(f'{project}/assets/splash.png')
PY
if command -v iconutil >/dev/null 2>&1; then
  iconutil -c icns -o "$PROJECT_DIR/export_icons/icon.icns" "$TMP/icon.iconset"
else
  echo "iconutil not found: export_icons/icon.icns was not regenerated" >&2
fi
echo "Wrote export_icons/ (desktop, ios, android) and assets/splash.png"
