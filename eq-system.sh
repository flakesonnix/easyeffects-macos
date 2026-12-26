#!/usr/bin/env bash
# System-wide EQ chain:
#   macOS apps -> BlackHole (default output) -> pw-mac bridge (bh.capture)
#   -> EasyEffects sink/chain -> hw.playback (real hardware)
# Stopping this script (Ctrl-C) restores your previous default output.
set -euo pipefail

project="$(cd "$(dirname "$0")" && pwd)"
ee_src="${EE_SRC:-$project/../easyeffects-src}"
ee_src="$(cd "$ee_src" 2>/dev/null && pwd -P || echo "$ee_src")"
stage="${EE_STAGE:-$ee_src/destdir$ee_src/install-ee}"
pw_mac="${PW_MAC:-$project/../PipeWireMac/pw-mac}"
conda="${CONDA_ENV:-$HOME/ee-conda}"
audio_dev="${AUDIO_DEV_BIN:-$HOME/.local/bin/audio-dev}"
xdg="${EE_EQ_XDG:-$HOME/.config/easyeffects-mac}"
bh_uid="${BH_UID:-BlackHole2ch_UID}"
hw_name="${HW_NAME:-Built-in Output}"

# --- audio-dev helper (list/get/set default output by UID) ---
if [[ ! -x "$audio_dev" ]]; then
  mkdir -p "$(dirname "$audio_dev")"
  swiftc -O -o "$audio_dev" "$project/audio-dev.swift"
elif [[ -z "${AUDIO_DEV_BIN:-}" && "$project/audio-dev.swift" -nt "$audio_dev" ]]; then
  swiftc -O -o "$audio_dev" "$project/audio-dev.swift"
fi
[[ -x "$pw_mac" ]] || { echo "pw-mac not found at $pw_mac (set PW_MAC)" >&2; exit 1; }
[[ -x "$stage/bin/easyeffects" ]] || { echo "easyeffects not found at $stage/bin (run ./build.sh first)" >&2; exit 1; }
"$audio_dev" list | grep -q "$bh_uid" || { echo "BlackHole not found - install: brew install --cask blackhole-2ch (then reboot or: sudo killall coreaudiod)" >&2; exit 1; }
hw_uid="$("$audio_dev" list | awk -F '\t' -v n="$hw_name" '$3==n{print $2; exit}')"
[[ -n "$hw_uid" ]] || { echo "Output device '$hw_name' not found (set HW_NAME)" >&2; exit 1; }
saved_uid="$("$audio_dev" get-default-output)"

export GSETTINGS_BACKEND=keyfile
export XDG_CONFIG_HOME="$xdg"
export XDG_DATA_DIRS="$stage/share:$conda/share:/usr/local/share"
export GSETTINGS_SCHEMA_DIR="$stage/share/glib-2.0/schemas"
export PIPEWIRE_RUNTIME_DIR="$(getconf DARWIN_USER_TEMP_DIR)/pw-mac"
export PIPEWIRE_REMOTE="pipewire-0"

# Seed a flat 3-band EQ on first run only; later runs keep your settings.
keyfile="$xdg/glib-2.0/settings/keyfile"
if [[ ! -e "$keyfile" ]]; then
  gs="$conda/bin/gsettings"
  "$gs" set com.github.wwmm.easyeffects.streamoutputs plugins "['equalizer']"
  "$gs" set "com.github.wwmm.easyeffects.equalizer:/com/github/wwmm/easyeffects/streamoutputs/equalizer/0/" num-bands 3
  for ch in leftchannel rightchannel; do
    p="com.github.wwmm.easyeffects.equalizer.channel:/com/github/wwmm/easyeffects/streamoutputs/equalizer/0/$ch/"
    "$gs" set "$p" band0-frequency 125.0
    "$gs" set "$p" band1-frequency 500.0
    "$gs" set "$p" band2-frequency 2000.0
  done
  echo "Seeded flat EQ (bands 125/500/2000 Hz, gain 0) in $keyfile"
fi

pw_pid="" ee_pid=""
cleanup() {
  [[ -n "${cleaned:-}" ]] && return
  cleaned=1
  [[ -n "$ee_pid" ]] && kill "$ee_pid" 2>/dev/null || true
  [[ -n "$pw_pid" ]] && kill -INT "$pw_pid" 2>/dev/null || true
  sleep 1
  [[ -n "$ee_pid" ]] && kill -9 "$ee_pid" 2>/dev/null || true
  [[ -n "$pw_pid" ]] && kill -9 "$pw_pid" 2>/dev/null || true
  "$audio_dev" set-default-output "$saved_uid" >/dev/null 2>&1 || true
  echo "Stopped. Default output restored to $saved_uid"
}
trap cleanup EXIT INT TERM

wait_node() {
  local name="$1" tries=40
  while (( tries-- > 0 )); do
    if "$pw_mac" pw-dump 2>/dev/null | grep -q "\"node.name\": \"$name\""; then
      return 0
    fi
    sleep 0.5
  done
  echo "Timed out waiting for PipeWire node $name" >&2
  return 1
}

"$audio_dev" set-default-output "$bh_uid" >/dev/null
echo "Default output -> BlackHole ($bh_uid); hardware output -> $hw_name ($hw_uid)"

"$pw_mac" start \
  --input-device="$bh_uid" --input-name=bh.capture --input-description="BlackHole Capture" \
  --output-device="$hw_uid" --output-name=hw.playback --output-description="Hardware Playback" &
pw_pid=$!
wait_node bh.capture
wait_node hw.playback

if [[ "${EE_GUI:-0}" == "1" ]]; then
  "$stage/bin/easyeffects" &
else
  "$stage/bin/easyeffects" --hide-window &
fi
ee_pid=$!
wait_node easyeffects_sink

"$pw_mac" pw-metadata -n default 0 set default.audio.sink '{"name":"easyeffects_sink"}'
"$pw_mac" pw-link -w bh.capture:capture_FL easyeffects_sink:playback_FL
"$pw_mac" pw-link -w bh.capture:capture_FR easyeffects_sink:playback_FR

echo "EQ chain running: system audio -> bh.capture -> EasyEffects -> $hw_name"
echo "Adjust EQ live, e.g.:"
echo "  GSETTINGS_BACKEND=keyfile XDG_CONFIG_HOME=$xdg $conda/bin/gsettings set \"com.github.wwmm.easyeffects.equalizer.channel:/com/github/wwmm/easyeffects/streamoutputs/equalizer/0/leftchannel/\" band1-gain 6.0"
echo "Ctrl-C to stop (restores default output)."

# Poll instead of `wait $ee $pw`: `wait` with multiple PIDs only returns
# when *all* have exited, so quitting the EE GUI would hang forever here
# (pw-mac keeps running). Exit trap performs the teardown.
while kill -0 "$ee_pid" 2>/dev/null && kill -0 "$pw_pid" 2>/dev/null; do
  sleep 0.5
done
