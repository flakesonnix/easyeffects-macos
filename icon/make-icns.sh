#!/usr/bin/env bash
# Regenerate EasyEffects.icns from source.png (1024x1024) with sips+iconutil.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf EasyEffects.iconset
mkdir EasyEffects.iconset
for s in 16 32 64 128 256 512 1024; do
  sips -z $s $s source.png --out EasyEffects.iconset/icon_${s}x${s}.png >/dev/null
done
cp EasyEffects.iconset/icon_32x32.png   EasyEffects.iconset/icon_16x16@2x.png
cp EasyEffects.iconset/icon_64x64.png   EasyEffects.iconset/icon_32x32@2x.png
cp EasyEffects.iconset/icon_256x256.png EasyEffects.iconset/icon_128x128@2x.png
cp EasyEffects.iconset/icon_512x512.png EasyEffects.iconset/icon_256x256@2x.png
cp EasyEffects.iconset/icon_1024x1024.png EasyEffects.iconset/icon_512x512@2x.png
iconutil -c icns EasyEffects.iconset -o EasyEffects.icns
rm -rf EasyEffects.iconset
echo "Built EasyEffects.icns"
