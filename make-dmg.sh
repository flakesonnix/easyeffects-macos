#!/usr/bin/env bash
# Assemble EasyEffectsMac.dmg from the current build outputs:
# staged EasyEffects tree + PipeWireMac prefix/runtime + LSP bundle +
# launcher scripts. This is a prototype DMG for machines with the same
# dependency layout (~/ee-conda, Homebrew libs in /usr/local) — binaries
# carry absolute rpaths to those locations and are ad-hoc signed only.
# A self-contained, notarized .app (bundled dylibs) is future work.
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
ee_src="${EE_SRC:-$project/../easyeffects-src}"
ee_src="$(cd "$ee_src" 2>/dev/null && pwd -P || echo "$ee_src")"
stage="${EE_STAGE:-$ee_src/destdir$ee_src/install-ee}"
pw_prefix_src="${PW_PREFIX:-$HOME/pwmac-prefix}"
pipewiremac_dir="${PIPEWIREMAC_DIR:-$project/../PipeWireMac}"
lsp_bundle="${LSP_BUNDLE:-$HOME/Library/Audio/Plug-Ins/LV2/lsp-plugins.lv2}"
out="${1:-$project/dist/EasyEffectsMac.dmg}"

[[ -x "$stage/bin/easyeffects" ]] || { echo "staged easyeffects not found at $stage - run ./build.sh first" >&2; exit 1; }
[[ -e "$pw_prefix_src/lib/pkgconfig/libpipewire-0.3.pc" ]] || { echo "PipeWireMac prefix not found at $pw_prefix_src" >&2; exit 1; }
[[ -x "$pipewiremac_dir/pw-mac" ]] || { echo "pw-mac not found in $pipewiremac_dir" >&2; exit 1; }

work="$(mktemp -d "${TMPDIR:-/tmp}/ee-dmg.XXXXXX")"
trap 'rm -rf "$work"' EXIT
root="$work/EasyEffectsMac"
mkdir -p "$root/easyeffects" "$root/pipewiremac/build" "$root/lsp"

cp -a "$stage/." "$root/easyeffects/"
cp -a "$pw_prefix_src" "$root/pipewiremac/build/prefix"
cp -a "$pipewiremac_dir/pw-mac" "$root/pipewiremac/pw-mac"
[[ -e "$lsp_bundle" ]] && cp -a "$lsp_bundle" "$root/lsp/" || echo "warning: LSP bundle not found at $lsp_bundle (EQ plugin missing in DMG)" >&2
cp -a "$project/eq-system.sh" "$project/audio-dev.swift" "$root/"
if [[ -e "$project/icon/EasyEffects.icns" ]]; then
  cp -a "$project/icon/EasyEffects.icns" "$root/.VolumeIcon.icns"
  cp -a "$project/icon/EasyEffects.icns" "$root/EasyEffects.icns"
fi

cat > "$root/README.txt" <<'EOF'
EasyEffects for macOS — prototype DMG
=====================================

Contents
  easyeffects/     staged EasyEffects install tree (bin/ + share/)
  pipewiremac/     pw-mac launcher + build/prefix runtime (PipeWire daemon,
                   WirePlumber, pw-coreaudio bridge)
  lsp-plugins.lv2  LSP plugin bundle (EQ/dynamics) — copy to
                   ~/Library/Audio/Plug-Ins/LV2/ if it is not there
  eq-system.sh     one-command system-wide EQ chain launcher
  audio-dev.swift  helper to list/get/set the default output device

Requirements (this prototype is built for a machine with them)
  - macOS 15, Intel x86_64
  - BlackHole 2ch:  brew install --cask blackhole-2ch  (then reboot or
    `sudo killall coreaudiod`)
  - dependency prefix ~/ee-conda (conda-forge GTK stack) and Homebrew
    libraries in /usr/local — binaries reference these by absolute rpath.
    On a fresh machine, build from source instead:
    https://github.com/flakesonnix/easyeffects-macos (./build.sh)

Run the EQ chain
  1. cp -a lsp-plugins.lv2 ~/Library/Audio/Plug-Ins/LV2/   (once)
  2. EE_STAGE="$PWD/easyeffects" PW_MAC="$PWD/pipewiremac/pw-mac" ./eq-system.sh
  3. Ctrl-C stops the chain and restores your previous default output.

Unsigned prototype: if macOS blocks first launch, use "Open Anyway" in
System Settings > Privacy & Security, or run:
  xattr -dr com.apple.quarantine <extracted-folder>
EOF

mkdir -p "$(dirname "$out")"
# APFS DMGs pick up the volume icon from .VolumeIcon.icns in the root.
hdiutil create -volname "EasyEffectsMac" -srcfolder "$root" -ov -format UDZO "$out"
echo "Created: $out"
ls -lh "$out"
