#!/usr/bin/env bash
# Assemble EasyEffectsMac.dmg: EasyEffects.app (see make-app.sh) plus a
# README, at the DMG root. Prototype image for machines with the same
# dependency layout (~/ee-conda, Homebrew libs in /usr/local) — binaries
# carry absolute rpaths to those locations and are ad-hoc signed only.
# A self-contained, notarized .app with bundled dylibs is future work.
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
out="${1:-$project/dist/EasyEffectsMac.dmg}"

work="$(mktemp -d "${TMPDIR:-/tmp}/ee-dmg.XXXXXX")"
trap 'rm -rf "$work"' EXIT
root="$work/EasyEffectsMac"
mkdir -p "$root"

"$project/make-app.sh" "$root/EasyEffects.app"

if [[ -e "$project/icon/EasyEffects.icns" ]]; then
  cp -a "$project/icon/EasyEffects.icns" "$root/.VolumeIcon.icns"
  cp -a "$project/icon/EasyEffects.icns" "$root/EasyEffects.icns"
fi

cat > "$root/README.txt" <<'EOF'
EasyEffects for macOS — prototype DMG
=====================================

Start
  Double-click EasyEffects.app. It starts the whole chain
    macOS sound -> BlackHole -> PipeWireMac bridge -> EasyEffects -> speakers
  and opens the EasyEffects window (add/adjust EQ plugins there).
  Quitting EasyEffects (Cmd-Q or closing the window) stops the chain and
  restores your previous default output device.
  Log: ~/Library/Logs/EasyEffectsMac/launcher.log

Requirements (built for a machine with these; see the repo to build your own)
  - macOS 15, Intel x86_64
  - BlackHole 2ch:  brew install --cask blackhole-2ch  (then reboot or
    `sudo killall coreaudiod`)
  - dependency prefix ~/ee-conda (conda-forge GTK stack) and Homebrew
    libraries in /usr/local — binaries reference these by absolute rpath.
    On a fresh machine, build from source instead:
    https://github.com/flakesonnix/easyeffects-macos (./build.sh, ./make-app.sh)
  - LSP plugins are inside the app and install to
    ~/Library/Audio/Plug-Ins/LV2 on first launch.

Unsigned prototype: if macOS blocks first launch, use "Open Anyway" in
System Settings > Privacy & Security, or run:
  xattr -dr com.apple.quarantine /path/to/EasyEffects.app
EOF

mkdir -p "$(dirname "$out")"
# APFS DMGs pick up the volume icon from .VolumeIcon.icns in the root.
hdiutil create -volname "EasyEffectsMac" -srcfolder "$root" -ov -format UDZO "$out"
echo "Created: $out"
ls -lh "$out"
