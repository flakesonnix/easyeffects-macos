#!/usr/bin/env bash
# Assemble EasyEffects.app: a launchable bundle whose executable runs
# eq-system.sh (BlackHole -> PipeWireMac bridge -> EasyEffects GUI ->
# hardware output) with all runtime pieces inside Contents/Resources.
# Binaries still reference ~/ee-conda and /usr/local libraries by absolute
# rpath (prototype built for this machine's dependency layout) and are
# ad-hoc signed. See README.md.
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
out="${1:-$project/dist/EasyEffects.app}"
ee_src="${EE_SRC:-$project/../easyeffects-src}"
ee_src="$(cd "$ee_src" 2>/dev/null && pwd -P || echo "$ee_src")"
stage="${EE_STAGE:-$ee_src/destdir$ee_src/install-ee}"
pw_prefix_src="${PW_PREFIX:-$project/../PipeWireMac/build/prefix}"
pipewiremac_dir="${PIPEWIREMAC_DIR:-$project/../PipeWireMac}"
lsp_bundle="${LSP_BUNDLE:-$HOME/Library/Audio/Plug-Ins/LV2/lsp-plugins.lv2}"

[[ -x "$stage/bin/easyeffects" ]] || { echo "staged easyeffects not found at $stage - run ./build.sh first" >&2; exit 1; }
[[ -e "$pw_prefix_src/bin/pipewire" ]] || { echo "PipeWireMac prefix not found at $pw_prefix_src - build ../PipeWireMac first" >&2; exit 1; }
[[ -x "$pipewiremac_dir/pw-mac" ]] || { echo "pw-mac not found in $pipewiremac_dir" >&2; exit 1; }
case "$out" in
  *.app) ;;
  *) echo "output must be a .app path: $out" >&2; exit 1 ;;
esac

rm -rf "$out"
macos="$out/Contents/MacOS"
res="$out/Contents/Resources"
mkdir -p "$macos" "$res/stage/bin" "$res/pipewiremac/build"

cp -a "$stage/bin/easyeffects" "$res/stage/bin/easyeffects"
cp -a "$stage/share" "$res/stage/share"
cp -a "$pw_prefix_src" "$res/pipewiremac/build/prefix"
cp -a "$pipewiremac_dir/pw-mac" "$res/pipewiremac/pw-mac"
# pw-mac's DYLD_FALLBACK_LIBRARY_PATH includes build/conda/lib if present;
# wireplumber/pipewire need glib from there at runtime.
pw_conda_src="${PW_CONDA:-$(getconf DARWIN_USER_TEMP_DIR)/pwmac-conda-$(uname -m)}"
if [[ -d "$pw_conda_src/lib" ]]; then
  mkdir -p "$res/pipewiremac/build/conda/lib"
  # Only the glib closure wireplumber/pipewire actually link (the full
  # conda lib dir carries python/icu/openssl bulk we do not need).
  for pat in libglib-2.0* libgobject-2.0* libgio-2.0* libgmodule-2.0* \
             libintl* libiconv* libcharset* libpcre2-8* libffi* libz.*; do
    for f in "$pw_conda_src/lib"/$pat; do
      [[ -e "$f" ]] && cp -a "$f" "$res/pipewiremac/build/conda/lib/"
    done
  done
  if [[ -d "$pw_conda_src/share/glib-2.0" ]]; then
    mkdir -p "$res/pipewiremac/build/conda/share"
    cp -a "$pw_conda_src/share/glib-2.0" "$res/pipewiremac/build/conda/share/"
  fi
else
  echo "warning: PipeWireMac conda prefix not found at $pw_conda_src (glib missing in app)" >&2
fi
chmod +x "$res/pipewiremac/pw-mac"
cp -a "$project/eq-system.sh" "$project/audio-dev.swift" "$res/"
if [[ -e "$lsp_bundle" ]]; then
  mkdir -p "$res/lsp"
  cp -a "$lsp_bundle" "$res/lsp/"
else
  echo "warning: LSP bundle not found at $lsp_bundle (EQ plugin will be missing)" >&2
fi
[[ -e "$project/icon/EasyEffects.icns" ]] && cp -a "$project/icon/EasyEffects.icns" "$res/EasyEffects.icns"

# audio-dev helper binary (falls back to compiling in eq-system.sh if absent)
if command -v swiftc >/dev/null; then
  swiftc -O -o "$res/audio-dev" "$project/audio-dev.swift"
fi

# Thin launcher: the actual executable registered in Info.plist.
cat > "$macos/EasyEffects" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
res="$(dirname "$here")/Resources"
mkdir -p "$HOME/Library/Logs/EasyEffectsMac"
exec >>"$HOME/Library/Logs/EasyEffectsMac/launcher.log" 2>&1
echo "=== EasyEffects.app launch $(date) ==="
if [[ -d "$res/lsp/lsp-plugins.lv2" && ! -e "$HOME/Library/Audio/Plug-Ins/LV2/lsp-plugins.lv2" ]]; then
  mkdir -p "$HOME/Library/Audio/Plug-Ins/LV2"
  cp -a "$res/lsp/lsp-plugins.lv2" "$HOME/Library/Audio/Plug-Ins/LV2/" || true
fi
export EE_STAGE="$res/stage"
export PW_MAC="$res/pipewiremac/pw-mac"
export AUDIO_DEV_BIN="$res/audio-dev"
export EE_GUI=1
exec "$res/eq-system.sh"
EOF
chmod +x "$macos/EasyEffects" "$res/eq-system.sh"

cat > "$out/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>EasyEffects</string>
	<key>CFBundleIdentifier</key>
	<string>com.flakesonnix.easyeffects-macos</string>
	<key>CFBundleName</key>
	<string>EasyEffects</string>
	<key>CFBundleDisplayName</key>
	<string>EasyEffects</string>
	<key>CFBundleIconFile</key>
	<string>EasyEffects</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>7.2.5</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>15.0</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.music</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSMicrophoneUsageDescription</key>
	<string>EasyEffects-macOS routes system audio through a local virtual device (BlackHole) into the PipeWire graph for EQ processing. Audio is processed locally only.</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$out"
echo "Built: $out"
