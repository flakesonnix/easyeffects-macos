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
- ✅ PipeWireMac supports explicit device binding
  (`--input-device`/`--output-device`), which is the missing piece for
  system-wide EQ: macOS apps → BlackHole (default output) → bridge input →
  EasyEffects chain → real hardware output. Wiring that last mile as a
  one-command setup is WIP.
- ⚠️ LSP/Calf LV2 plugins are not present on macOS by default, so most
  effect slots degrade to “plugin not available” until macOS LV2 builds
  (e.g. LSP from source) are installed. RNNoise is disabled in this build
  (`-Denable-rnnoise=false`).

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

## Layout

```
build.sh     # pinned clone + patches + conda/brew deps + meson build
port/        # macOS patches against wwmm/easyeffects gtk4-legacy
src-easyeffects/  # generated upstream clone (gitignored)
```

## License

GPL-3.0-or-later for the patched EasyEffects code (see `LICENSE`).
PipeWireMac, WirePlumber, epoll-shim, conda-forge and Homebrew packages
keep their own licenses.
