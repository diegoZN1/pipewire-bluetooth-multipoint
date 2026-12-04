#!/usr/bin/env bash
set -euo pipefail

# Read-only diagnostic check for PipeWire / WirePlumber / BlueZ multipoint readiness.

section() {
  printf '\n=== %s ===\n' "$1"
}

section "Versions"
if command -v pipewire >/dev/null 2>&1; then
  pipewire --version | tr '\n' ' '
  printf '\n'
else
  echo "pipewire: not found"
fi
if command -v wireplumber >/dev/null 2>&1; then
  wireplumber --version | tr '\n' ' '
  printf '\n'
else
  echo "wireplumber: not found"
fi

section "User Config & Anti-Pattern Check"
WP_USER_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/wireplumber"
if [[ -d "$WP_USER_DIR" ]]; then
  find "$WP_USER_DIR" -maxdepth 3 -type f | sort
  bad_matches="$(
    find "$WP_USER_DIR" -maxdepth 3 -type f -print0 \
      | xargs -0 -r awk '{
          line=$0
          sub(/#.*/, "", line)
          if (line ~ /session\.suspend-timeout-seconds[[:space:]]*=[[:space:]]*0([^0-9]|$)|bluez5\.dummy-avrcp-player[[:space:]]*=[[:space:]]*true/) {
            printf "%s:%d:%s\n", FILENAME, FNR, $0
          }
        }'
  )"
  if [[ -n "$bad_matches" ]]; then
    printf '%s\n' "$bad_matches"
    echo "[!] WARNING: Found uncommented settings above that break Bluetooth multipoint switching!"
  else
    echo "No multipoint-breaking overrides (timeout=0 or dummy-avrcp-player=true) found in $WP_USER_DIR."
  fi
else
  echo "No user WirePlumber config directory at $WP_USER_DIR."
fi

section "mpris-proxy Service & Active MPRIS Players"
if command -v systemctl >/dev/null 2>&1; then
  printf 'mpris-proxy enabled: %s\n' "$(systemctl --user is-enabled mpris-proxy.service 2>/dev/null || echo 'not-found/disabled')"
  printf 'mpris-proxy active : %s\n' "$(systemctl --user is-active mpris-proxy.service 2>/dev/null || echo 'inactive')"
fi
if command -v busctl >/dev/null 2>&1; then
  busctl --user list 2>/dev/null | grep -E 'org\.mpris\.MediaPlayer2' || echo "No active MPRIS players on session bus."
fi

section "WirePlumber Bluetooth Settings & GNOME Sounds"
if command -v wpctl >/dev/null 2>&1; then
  printf 'bluetooth.autoswitch-to-headset-profile: %s\n' \
    "$(wpctl settings bluetooth.autoswitch-to-headset-profile 2>/dev/null || echo 'unavailable')"
fi
if command -v gsettings >/dev/null 2>&1 && gsettings writable org.gnome.desktop.sound event-sounds >/dev/null 2>&1; then
  printf 'org.gnome.desktop.sound event-sounds: %s\n' \
    "$(gsettings get org.gnome.desktop.sound event-sounds 2>/dev/null || echo 'unknown')"
fi

section "Bluetooth Audio Sinks (PipeWire / Pulse)"
if command -v pactl >/dev/null 2>&1; then
  bt_sinks="$(pactl list sinks 2>/dev/null | awk '
    /^\tName: bluez_output\./ { in_bt=1; print $0; next }
    /^\tName: / { in_bt=0 }
    in_bt && /^\t*(State:|api\.bluez5\.(profile|codec)|node\.name|node\.pause-on-idle|session\.suspend-timeout-seconds)/ { print }
  ' || true)"
  if [[ -n "$bt_sinks" ]]; then
    printf '%s\n' "$bt_sinks"
  else
    echo "No Bluetooth audio sink (bluez_output.*) currently connected."
  fi
  printf '\nActive sink-inputs:\n'
  sink_inputs="$(pactl list short sink-inputs 2>/dev/null || true)"
  if [[ -n "$sink_inputs" ]]; then
    printf '%s\n' "$sink_inputs"
  else
    echo "(none)"
  fi
else
  echo "pactl not found (install pipewire-utils / pulseaudio-utils to inspect sink properties)."
fi

section "BlueZ MediaTransport1 & MediaControl1 Objects"
if command -v busctl >/dev/null 2>&1; then
  found_transport=0
  while IFS= read -r obj; do
    if [[ "$obj" =~ /fd[0-9]+$ ]]; then
      found_transport=1
      state="$(busctl get-property org.bluez "$obj" org.bluez.MediaTransport1 State 2>/dev/null || echo '?')"
      codec="$(busctl get-property org.bluez "$obj" org.bluez.MediaTransport1 Codec 2>/dev/null || echo '?')"
      printf 'Transport %s -> State=%s Codec=%s\n' "$obj" "$state" "$codec"
    elif [[ "$obj" =~ /dev_[^/]+$ ]]; then
      connected="$(busctl get-property org.bluez "$obj" org.bluez.Device1 Connected 2>/dev/null || echo 'b false')"
      if [[ "$connected" == "b true" ]]; then
        player="$(busctl get-property org.bluez "$obj" org.bluez.MediaControl1 Player 2>/dev/null || echo 'none')"
        printf 'Connected device %s -> MediaControl1.Player=%s\n' "$obj" "$player"
      fi
    fi
  done < <(busctl tree --list org.bluez 2>/dev/null || true)
  if [[ "$found_transport" -eq 0 ]]; then
    echo "No active MediaTransport1 object currently exposed by BlueZ."
  fi
fi
