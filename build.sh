#!/usr/bin/env bash
# Build EasyEffects (wwmm/easyeffects, gtk4-legacy branch) on macOS against
# a locally built PipeWireMac prefix. See README.md for the full story.
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
ee_src="${EE_SRC:-$project/src-easyeffects}"
ee_branch="${EE_BRANCH:-gtk4-legacy}"
ee_commit="${EE_COMMIT:-0d95bc9b6f00c94fd29279efce60d818ab44fa82}"
conda_env="${CONDA_ENV:-$HOME/ee-conda}"
pw_prefix="${PW_PREFIX:-$HOME/pwmac-prefix}"
pipewiremac_dir="${PIPEWIREMAC_DIR:-$project/../PipeWireMac}"

for tool in git clang curl brew python3; do
  command -v "$tool" >/dev/null || { echo "Missing build tool: $tool" >&2; exit 1; }
done

# --- 1. EasyEffects source: clone pinned gtk4-legacy, apply port patches ---
if [[ ! -d "$ee_src/.git" ]]; then
  git clone --branch "$ee_branch" https://github.com/wwmm/easyeffects "$ee_src"
fi
git -C "$ee_src" checkout -q "$ee_commit"
if [[ ! -e "$ee_src/.ee-macos-patched" ]]; then
  for patch in "$project"/port/*.patch; do
    git -C "$ee_src" apply "$patch"
    echo "Applied $(basename "$patch")"
  done
  touch "$ee_src/.ee-macos-patched"
fi

# --- 2. Small DSP libraries Homebrew-side (conda-forge lacks these on macOS) -
brew install libebur128 libsamplerate libbs2b sound-touch lilv zita-convolver expat itstool

# --- 3. PipeWireMac prefix at a space-free path (paths with spaces break
#        pkg-config -L/-I splitting). Copy the sibling build if needed. ---
if [[ ! -e "$pw_prefix/lib/pkgconfig/libpipewire-0.3.pc" ]]; then
  src_prefix="$pipewiremac_dir/build/prefix"
  [[ -e "$src_prefix/lib/pkgconfig/libpipewire-0.3.pc" ]] || {
    echo "PipeWireMac prefix not found at $src_prefix - build ../PipeWireMac first (see README)." >&2
    exit 1
  }
  rm -rf "$pw_prefix"
  cp -a "$src_prefix" "$pw_prefix"
  echo "Copied PipeWireMac prefix to $pw_prefix"
fi

# --- 4. conda-forge environment for GTK4 stack (Homebrew has no Intel bottles
#        and gtk4's dart-sass dep needs full Xcode; conda-forge osx-64 works).
mm="$pipewiremac_dir/build/mm/bin/micromamba"
if [[ ! -x "$mm" ]]; then
  mm="$project/.mm/bin/micromamba"
  if [[ ! -x "$mm" ]]; then
    case "$(uname -m)" in
      arm64) mm_arch=osx-arm64 ;;
      *) mm_arch=osx-64 ;;
    esac
    mkdir -p "$project/.mm"
    curl --fail -L --show-error --retry 2 -o "$project/.mm/micromamba.tar.bz2" \
      "https://micro.mamba.pm/api/micromamba/$mm_arch/latest"
    tar -xjf "$project/.mm/micromamba.tar.bz2" -C "$project/.mm"
  fi
fi
if [[ ! -e "$conda_env/lib/pkgconfig/gtk4.pc" ]]; then
  "$mm" create -y -p "$conda_env" -c conda-forge \
    gtk4 libadwaita meson pkgconf glib libsigcpp fftw speexdsp \
    nlohmann_json fmt gsl tbb libsndfile
fi
# Shims: conda-forge ships no zlib.pc / nlohmann_json.pc; ladspa.h is a
# single header (brew ladspa-sdk is Linux-only).
if [[ ! -e "$conda_env/lib/pkgconfig/zlib.pc" ]]; then
  printf 'prefix=%s\nexec_prefix=${prefix}\nlibdir=${exec_prefix}/lib\nincludedir=${prefix}/include\n\nName: zlib\nDescription: zlib compression library (shim; conda-forge ships no zlib.pc)\nVersion: 1.3.2\nLibs: -L${libdir} -lz\nCflags: -I${includedir}\n' \
    "$conda_env" > "$conda_env/lib/pkgconfig/zlib.pc"
fi
if [[ ! -e "$conda_env/lib/pkgconfig/nlohmann_json.pc" ]]; then
  printf 'prefix=%s\nincludedir=${prefix}/include\n\nName: nlohmann_json\nDescription: JSON for Modern C++ (shim; conda ships header only)\nVersion: 3.11.3\nCflags: -I${includedir}\n' \
    "$conda_env" > "$conda_env/lib/pkgconfig/nlohmann_json.pc"
fi
[[ -e "$conda_env/include/ladspa.h" ]] || \
  curl --fail -L --show-error -o "$conda_env/include/ladspa.h" \
    https://raw.githubusercontent.com/swh/ladspa/master/ladspa.h

# --- 5. Library farm for meson find_library('tbb' / 'zita-convolver') -------
farm="$project/.ee-findlib"
mkdir -p "$farm/inc" "$farm/lib"
ln -sf "$conda_env/include/ladspa.h" "$farm/inc/ladspa.h"
ln -sf "$conda_env"/lib/libtbb*.dylib "$farm/lib/"
ln -sf libtbb.12.dylib "$farm/lib/libtbb.dylib"
ln -sf /usr/local/lib/libzita-convolver.so "$farm/lib/libzita-convolver.so"
ln -sf /usr/local/lib/libzita-convolver.so "$farm/lib/libzita-convolver.dylib"

# --- 6. Configure + build ----------------------------------------------------
# Brew pkg-config must come first: conda pkgconf strips -I$PREFIX/include,
# which would hide nlohmann/json.hpp. Never put the whole conda lib dir in
# LIBRARY_PATH/CPATH: its libc++ would poison the system clang link.
export PATH="/usr/local/bin:$conda_env/bin:$PATH"
export PKG_CONFIG_PATH="$conda_env/lib/pkgconfig:/usr/local/opt/expat/lib/pkgconfig:/usr/local/lib/pkgconfig:$pw_prefix/lib/pkgconfig:$pw_prefix/libdata/pkgconfig"
export CPATH="$farm/inc:/usr/local/include:$pw_prefix/include"
export LIBRARY_PATH="$farm/lib"

"$conda_env/bin/meson" setup --wipe "$ee_src/build-ee" "$ee_src" \
  --prefix="$ee_src/install-ee" \
  -Denable-rnnoise=false -Denable-libcpp-workarounds=true \
  -Dc_link_args="-Wl,-rpath,$conda_env/lib -Wl,-rpath,/usr/local/lib -Wl,-rpath,$pw_prefix/lib" \
  -Dcpp_link_args="-Wl,-rpath,$conda_env/lib -Wl,-rpath,/usr/local/lib -Wl,-rpath,$pw_prefix/lib"
"$conda_env/bin/meson" compile -C "$ee_src/build-ee"
"$conda_env/bin/meson" install -C "$ee_src/build-ee" --destdir "$ee_src/destdir"
stage="$ee_src/destdir$ee_src/install-ee"
"$conda_env/bin/glib-compile-schemas" "$stage/share/glib-2.0/schemas"
echo "Built: $stage/bin/easyeffects"
echo "Run (after ./pw-mac start in ../PipeWireMac) with:"
echo "  XDG_DATA_DIRS=\"$stage/share:$conda_env/share:/usr/local/share\" \\"
echo "  GSETTINGS_SCHEMA_DIR=\"$stage/share/glib-2.0/schemas\" \\"
echo "  PIPEWIRE_RUNTIME_DIR=\"\$(getconf DARWIN_USER_TEMP_DIR)/pw-mac\" PIPEWIRE_REMOTE=pipewire-0 \\"
echo "  \"$stage/bin/easyeffects\" --hide-window"
