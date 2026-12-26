#!/usr/bin/env bash
# Build LSP plugins (LV2 only) from source on macOS and install to
# ~/Library/Audio/Plug-Ins/LV2. Needed for EasyEffects' EQ/compressor/
# limiter (they are LSP LV2 plugins). Gotchas encoded here, all learned
# the hard way on macOS 15 (Intel):
#  - build in a path WITHOUT spaces (LSP makefiles break on "Default Project")
#  - iconv: objects reference system _iconv_open, but -liconv would pick
#    conda's GNU libiconv (_libiconv_open) via -L. Link the SDK libiconv.tbd
#    directly through compiler wrappers appended to every invocation.
#  - host build tools need DYLD_FALLBACK_LIBRARY_PATH (not DYLD_LIBRARY_PATH,
#    which would shadow /usr/lib/libiconv.2.dylib with conda's).
set -euo pipefail

src="${LSP_SRC:-$HOME/lsp-plugins-src}"
conda="${CONDA_ENV:-$HOME/ee-conda}"
install_root="${LSP_INSTALL:-$HOME/lsp-install}"
mm="${MICROMAMBA:-$HOME/ee-conda/bin/micromamba}"
[[ -x "$mm" ]] || mm="$HOME/.local/share/mamba/bin/micromamba"
[[ -x "$mm" ]] || { echo "micromamba not found (set MICROMAMBA or build ../PipeWireMac first)" >&2; exit 1; }

[[ -d "$src/.git" ]] || git clone --depth 1 https://github.com/lsp-plugins/lsp-plugins "$src"

if [[ ! -x "$conda/bin/gmake" || ! -x "$conda/bin/php" ]]; then
  "$mm" install -y -p "$conda" -c conda-forge php make
fi

sdk="$(xcrun --show-sdk-path)"
mkdir -p "$src/.wrap"
for n in g++ c++ clang++ cc clang gcc; do
  printf '#!/bin/sh\nexec /usr/bin/%s "$@" %s/usr/lib/libiconv.tbd\n' "$n" "$sdk" > "$src/.wrap/$n"
  chmod +x "$src/.wrap/$n"
done

export PATH="$src/.wrap:/usr/local/bin:$conda/bin:$PATH"
export PKG_CONFIG_PATH="$conda/lib/pkgconfig:/usr/local/lib/pkgconfig"
export DYLD_FALLBACK_LIBRARY_PATH="$conda/lib:/usr/local/lib"
unset DYLD_LIBRARY_PATH || true

cd "$src"
gmake clean
gmake config FEATURES="lv2"
gmake fetch
gmake -j"$(sysctl -n hw.ncpu)"
gmake install DESTDIR="$install_root"

mkdir -p "$HOME/Library/Audio/Plug-Ins/LV2"
cp -a "$install_root/Library/Audio/Plug-Ins/LV2/lsp-plugins.lv2" "$HOME/Library/Audio/Plug-Ins/LV2/"
echo "Installed LSP LV2 bundle to ~/Library/Audio/Plug-Ins/LV2/lsp-plugins.lv2"
lv2ls 2>/dev/null | grep -c "^http://lsp-plug.in" | sed 's/^/LSP plugins visible to lilv: /'
