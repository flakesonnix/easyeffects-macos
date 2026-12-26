# EasyEffects for macOS (prototype)

EasyEffects built natively on macOS against
[PipeWireMac](https://github.com/flakesonnix/PipeWireMac) (PipeWire 1.6.12 +
WirePlumber 0.5.12 ported to Darwin with a CoreAudio bridge).

> **Modification notice (GPL §5a):** This is a modified fork of
> [wwmm/easyeffects](https://github.com/wwmm/easyeffects), `gtk4-legacy`
> branch at `0d95bc9b6f00c94fd29279efce60d818ab44fa82`, modified by
> flakesonnix in December 2026. Local changes live in [`port/`](port/) and
> are listed below; everything else is upstream code under GPL-3.0-or-later
> (see `LICENSE`, copied from upstream). This repository contains only the
> macOS build recipe and patches — `./build.sh` clones upstream at the
> pinned commit and applies `port/*.patch`.

## Status

- ✅ Builds and runs on macOS 15 (Intel x86_64, tested): EasyEffects nodes
  (`easyeffects_sink`, `easyeffects_source`, spectrum/level meters) appear
  in the PipeWire graph, and PipeWire clients routed into
  `easyeffects_sink` are processed and played back through the CoreAudio
  bridge (`pw-play → easyeffects_sink → ee_soe_spectrum →
  ee_soe_output_level → coreaudio.output`, verified Dec 2026).
- ✅ System-wide EQ verified end-to-end (Dec 2026): macOS apps → BlackHole
  (default output) → PipeWireMac bridge (`bh.capture`, explicit device
  binding) → EasyEffects `ee_soe_equalizer` (LSP para-EQ) → `hw.playback`.
  Measurement: a 440 Hz test tone lost exactly 24.0 dB (amp 2256 → 142)
  with a one-band −24 dB EQ at 440 Hz in the chain. `./eq-system.sh`
  runs the whole chain and restores the previous default output on exit.
- ✅ LSP plugins built from source for macOS (LV2 only, in
  `~/Library/Audio/Plug-Ins/LV2/lsp-plugins.lv2`) — EasyEffects finds
  199 LSP plugins via lilv, including `para_equalizer_x32_lr`.
- ⚠️ Calf LV2 plugins are Linux-only/dead and are not available; RNNoise
  is disabled in this build (`-Denable-rnnoise=false`). LSP plugins are
  built from source via `./lsp-build.sh` (LV2 only, installed to
  `~/Library/Audio/Plug-Ins/LV2`).

## macOS patches (`port/`)

| Patch | What it fixes |
|---|---|
| `0001-autogain-ulong-macos.patch` | `ulong` is a glibc typedef; use `unsigned long` (libebur128 call in `autogain.cpp`). |
| `0002-service-mode-hold.patch` | `--hide-window` service mode relies on Linux D-Bus activation setting `G_APPLICATION_IS_SERVICE` (→ `g_application_hold()`). macOS has no session bus, so the app quit immediately; hold explicitly in the `hide-window` command-line path. |

## Build

Prerequisites: macOS 15, Xcode Command Line Tools, Homebrew, and a built
[PipeWireMac](https://github.com/flakesonnix/PipeWireMac) next to this
directory (`../PipeWireMac`, `./build.sh` there first).

```
./build.sh
```

`build.sh` clones upstream at the pinned commit, applies `port/*.patch`,
installs the six small DSP libraries Homebrew-side (`lilv`, `libebur128`,
`libsamplerate`, `sound-touch`, `libbs2b`, `zita-convolver`, plus `expat`
and `itstool`), creates a conda-forge environment for the GTK4 stack
(Homebrew has no Intel bottles and gtk4’s `dart-sass` dep needs full
Xcode; conda-forge `osx-64` works), generates the `zlib.pc` /
`nlohmann_json.pc` / `ladspa.h` shims conda-forge lacks, then runs meson
with `-Denable-rnnoise=false -Denable-libcpp-workarounds=true` against
the PipeWireMac prefix (copied to a space-free path, since spaces in
`~/Documents/Default Project` break pkg-config `-L` splitting).

For the EQ/dynamics plugins themselves (LSP LV2), afterwards run:

```
./lsp-build.sh
```

## Run

```
# terminal 1: PipeWire daemon + WirePlumber + CoreAudio bridge
../PipeWireMac/pw-mac start

# terminal 2: the staged binary (build.sh prints the exact env)
XDG_DATA_DIRS="<src>/destdir<src>/install-ee/share:~/ee-conda/share:/usr/local/share" \
GSETTINGS_SCHEMA_DIR="<src>/destdir<src>/install-ee/share/glib-2.0/schemas" \
PIPEWIRE_RUNTIME_DIR="$(getconf DARWIN_USER_TEMP_DIR)/pw-mac" \
PIPEWIRE_REMOTE=pipewire-0 \
"<src>/destdir<src>/install-ee/bin/easyeffects" --hide-window
```

PipeWire-native clients then play through the EasyEffects chain by
pointing the PipeWire default sink at `easyeffects_sink`:

```
../PipeWireMac/pw-mac pw-metadata -n default 0 set default.audio.sink '{"name":"easyeffects_sink"}'
../PipeWireMac/pw-mac pw-play song.wav
```

## Daily use: EQ all macOS sound

Prerequisite: `brew install --cask blackhole-2ch`, then reboot or
`sudo killall coreaudiod` so the device appears.

Easiest: double-click **EasyEffects.app** — built by `./make-app.sh` into
`dist/` (and shipped at the DMG root). It runs the same chain as
`eq-system.sh` below but opens the EasyEffects window; quitting the
window stops the chain and restores your previous default output.
Log: `~/Library/Logs/EasyEffectsMac/launcher.log`.

From a terminal instead:

```
./eq-system.sh
```

This sets BlackHole as the macOS default output, starts PipeWireMac with
explicit device binding (`bh.capture` ← BlackHole, `hw.playback` → your
hardware output), starts EasyEffects in service mode, points the PipeWire
default sink at `easyeffects_sink`, and links `bh.capture` into it.
Ctrl-C stops everything and restores your previous default output.

EQ settings persist in `~/.config/easyeffects-mac` (GSettings keyfile
backend). On first run a flat 3-band EQ (125/500/2000 Hz, gain 0) is
seeded. Adjust live while the chain runs, e.g. a +6 dB shelf at 500 Hz
on the left channel:

```
GSETTINGS_BACKEND=keyfile XDG_CONFIG_HOME=~/.config/easyeffects-mac \
~/ee-conda/bin/gsettings set \
  "com.github.wwmm.easyeffects.equalizer.channel:/com/github/wwmm/easyeffects/streamoutputs/equalizer/0/leftchannel/" \
  band1-gain 6.0
```

(apply the same to `rightchannel/`; band frequencies/gains are
`band<N>-frequency` / `band<N>-gain` with `num-bands` on the
`.../equalizer/0/` path). Note: forcing 48 kHz disables some Bluetooth
HQ codecs, and everything (alerts, calls, browsers) goes through the
chain — volume keys affect the BlackHole loopback, so keep system volume
at 100% and control level in EasyEffects/hardware.

## DMG (prototype)

```
./make-dmg.sh   # -> dist/EasyEffectsMac.dmg (~15 MB)
```

Assembles `EasyEffects.app` (via `make-app.sh`, containing the staged
EasyEffects tree, the PipeWireMac runtime, the LSP bundle, and the
launcher scripts) plus a README into a DMG. This is a prototype image for machines with the same
dependency layout (`~/ee-conda`, Homebrew libs) — binaries carry absolute
rpaths to those locations and are ad-hoc signed only. A self-contained,
notarized `.app` with bundled dylibs is future work. The DMG is
gitignored; attach it to a GitHub Release to ship it:

```
gh release create v0.1.0 dist/EasyEffectsMac.dmg --title "EasyEffects macOS prototype" --notes "..."
```

## Layout

```
build.sh     # pinned clone + patches + conda/brew deps + meson build
make-app.sh  # assemble dist/EasyEffects.app (double-click chain launcher)
make-dmg.sh  # assemble dist/EasyEffectsMac.dmg (prototype, ad-hoc signed)
icon/        # app icon: source.png (1024) + EasyEffects.icns (DMG volume icon)
lsp-build.sh # build LSP LV2 plugins from source (needed for EQ/dynamics)
eq-system.sh # one-command system-wide EQ chain (BlackHole -> EE -> hardware)
audio-dev.swift # list/get/set macOS default output device by UID
port/        # macOS patches against wwmm/easyeffects gtk4-legacy
src-easyeffects/  # generated upstream clone (gitignored)
```

## License

GPL-3.0-or-later for the patched EasyEffects code (see `LICENSE`).
PipeWireMac, WirePlumber, epoll-shim, conda-forge and Homebrew packages
keep their own licenses.
