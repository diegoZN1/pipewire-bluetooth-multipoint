#!/usr/bin/env bash
set -euo pipefail

# Install and apply PipeWire / WirePlumber (>= 0.5) Bluetooth multipoint fixes.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
SOURCE_CONF="${REPO_ROOT}/wireplumber/51-bluez-multipoint.conf"

WP_CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/wireplumber/wireplumber.conf.d"
TARGET_CONF="${WP_CONF_DIR}/51-bluez-multipoint.conf"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/pipewire-bluetooth-multipoint"
BACKUP_FILE="${STATE_DIR}/backup.env"

TIMEOUT=1
DISABLE_AUTOSWITCH="auto"
DISABLE_GNOME_SOUNDS="auto"
ASSUME_YES=0
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: install.sh [OPTIONS]

Configure PipeWire / WirePlumber (>= 0.5) and BlueZ mpris-proxy for smooth
Bluetooth multipoint switching between Linux and a phone.

Options:
  --timeout <seconds>     Idle suspend timeout for bluez_output.* (default: 1; never 0)
  --disable-autoswitch    Disable automatic A2DP -> HFP mic profile switching
  --keep-autoswitch       Keep automatic HFP profile switching enabled
  --disable-gnome-sounds  Disable GNOME system event sounds (prevents silent focus steals)
  --keep-gnome-sounds     Leave GNOME system event sounds unchanged
  -y, --yes               Non-interactive mode (applies recommended defaults)
  --dry-run               Print planned actions without modifying files or services
  -h, --help              Show this help message
EOF
}

log() {
  printf '[*] %s\n' "$*"
}

warn() {
  printf '[!] %s\n' "$*" >&2
}

die() {
  printf '[x] %s\n' "$*" >&2
  exit 1
}

run_cmd() {
  local msg="${1:-}"
  shift
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '[dry-run] %s\n' "$*"
  else
    "$@"
    [[ -z "$msg" ]] || log "$msg"
  fi
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --timeout)
        [[ $# -ge 2 ]] || die "--timeout requires a positive integer argument"
        TIMEOUT="$2"
        shift 2
        ;;
      --disable-autoswitch)
        DISABLE_AUTOSWITCH="yes"
        shift
        ;;
      --keep-autoswitch)
        DISABLE_AUTOSWITCH="no"
        shift
        ;;
      --disable-gnome-sounds)
        DISABLE_GNOME_SOUNDS="yes"
        shift
        ;;
      --keep-gnome-sounds)
        DISABLE_GNOME_SOUNDS="no"
        shift
        ;;
      -y|--yes)
        ASSUME_YES=1
        shift
        ;;
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "Unknown option: $1 (run with --help)"
        ;;
    esac
  done

  if ! [[ "$TIMEOUT" =~ ^[1-9][0-9]*$ ]]; then
    die "Invalid --timeout '$TIMEOUT'. Use a positive integer >= 1 (never 0)."
  fi
  if [[ "$TIMEOUT" -gt 5 ]]; then
    warn "Timeout ${TIMEOUT}s is higher than WirePlumber's default 5s and will slow multipoint switching."
  fi
}

check_wireplumber_version() {
  command -v wireplumber >/dev/null 2>&1 || die "wireplumber not found in PATH."
  command -v wpctl >/dev/null 2>&1 || die "wpctl not found in PATH."

  local wp_ver major minor
  wp_ver="$(wireplumber --version | awk '/Linked with libwireplumber/ {print $NF; exit}')"
  if [[ -n "$wp_ver" && "$wp_ver" =~ ^([0-9]+)\.([0-9]+) ]]; then
    major="${BASH_REMATCH[1]}"
    minor="${BASH_REMATCH[2]}"
    if [[ "$major" -eq 0 && "$minor" -lt 5 ]]; then
      die "Detected WirePlumber $wp_ver (< 0.5). This config uses WirePlumber >= 0.5 SPA-JSON format, not legacy Lua."
    fi
    log "Detected WirePlumber $wp_ver"
  else
    warn "Could not parse WirePlumber version; continuing assuming >= 0.5."
  fi
}

prompt_yes_no() {
  local prompt="$1"
  local reply
  if [[ "$ASSUME_YES" -eq 1 || ! -t 0 ]]; then
    return 0
  fi
  printf '%s [Y/n]: ' "$prompt"
  read -r reply
  [[ -z "$reply" || "$reply" =~ ^[Yy]$ ]]
}

resolve_optional_choices() {
  if [[ "$DISABLE_AUTOSWITCH" == "auto" ]]; then
    if prompt_yes_no "Disable automatic HFP/headset mic autoswitch (prevents browser/Electron apps from locking phone media; manual profile switch still works)?"; then
      DISABLE_AUTOSWITCH="yes"
    else
      DISABLE_AUTOSWITCH="no"
    fi
  fi

  if [[ "$DISABLE_GNOME_SOUNDS" == "auto" ]]; then
    if command -v gsettings >/dev/null 2>&1 && gsettings writable org.gnome.desktop.sound event-sounds >/dev/null 2>&1; then
      if prompt_yes_no "Disable GNOME system alert sounds (prevents short notifications from hijacking multipoint back from your phone)?"; then
        DISABLE_GNOME_SOUNDS="yes"
      else
        DISABLE_GNOME_SOUNDS="no"
      fi
    else
      DISABLE_GNOME_SOUNDS="no"
    fi
  fi
}

save_backup_once() {
  if [[ -f "$BACKUP_FILE" ]]; then
    log "Existing backup found at $BACKUP_FILE (keeping original pre-install state)"
    return
  fi

  local had_conf=0
  local prev_mpris="unknown"
  local prev_autoswitch_val=""
  local prev_gnome_sounds=""

  if [[ -f "$TARGET_CONF" ]]; then
    had_conf=1
    if [[ "$DRY_RUN" -eq 0 ]]; then
      mkdir -p "$STATE_DIR"
      cp -f "$TARGET_CONF" "${STATE_DIR}/51-bluez-multipoint.conf.preinstall"
    fi
  fi

  if command -v systemctl >/dev/null 2>&1 && systemctl --user cat mpris-proxy.service >/dev/null 2>&1; then
    prev_mpris="$(systemctl --user is-enabled mpris-proxy.service 2>/dev/null || echo "disabled")"
  fi

  prev_autoswitch_val="$(wpctl settings bluetooth.autoswitch-to-headset-profile 2>/dev/null | sed -n 's/^Value: \([^ ]*\).*/\1/p' || true)"

  if command -v gsettings >/dev/null 2>&1 && gsettings writable org.gnome.desktop.sound event-sounds >/dev/null 2>&1; then
    prev_gnome_sounds="$(gsettings get org.gnome.desktop.sound event-sounds 2>/dev/null || true)"
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '[dry-run] Would write backup state to %s\n' "$BACKUP_FILE"
    return
  fi

  mkdir -p "$STATE_DIR"
  cat >"$BACKUP_FILE" <<EOF
HAD_CONF=${had_conf}
PREV_MPRIS=${prev_mpris}
PREV_AUTOSWITCH=${prev_autoswitch_val}
PREV_GNOME_SOUNDS=${prev_gnome_sounds}
EOF
  log "Saved pre-install state to $BACKUP_FILE"
}

install_wireplumber_rule() {
  [[ -f "$SOURCE_CONF" ]] || die "Missing template config: $SOURCE_CONF"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '[dry-run] Would write %s with session.suspend-timeout-seconds = %s\n' "$TARGET_CONF" "$TIMEOUT"
    return
  fi

  mkdir -p "$WP_CONF_DIR"
  sed "s/session\.suspend-timeout-seconds = [0-9][0-9]*/session.suspend-timeout-seconds = ${TIMEOUT}/" \
    "$SOURCE_CONF" >"$TARGET_CONF"
  log "Installed $TARGET_CONF (session.suspend-timeout-seconds = ${TIMEOUT})"
}

enable_mpris_proxy() {
  if ! command -v systemctl >/dev/null 2>&1; then
    warn "systemctl not found; skipping mpris-proxy.service setup."
    return
  fi
  if ! systemctl --user cat mpris-proxy.service >/dev/null 2>&1; then
    warn "mpris-proxy.service unit not found (usually provided by bluez). Skipping."
    return
  fi

  run_cmd "Enabled and started mpris-proxy.service" systemctl --user enable --now mpris-proxy.service
}

apply_optional_settings() {
  if [[ "$DISABLE_AUTOSWITCH" == "yes" ]]; then
    run_cmd "Set bluetooth.autoswitch-to-headset-profile = false" wpctl settings --save bluetooth.autoswitch-to-headset-profile false
  else
    log "Keeping bluetooth.autoswitch-to-headset-profile unchanged"
  fi

  if [[ "$DISABLE_GNOME_SOUNDS" == "yes" ]]; then
    if command -v gsettings >/dev/null 2>&1 && gsettings writable org.gnome.desktop.sound event-sounds >/dev/null 2>&1; then
      run_cmd "Disabled GNOME event sounds (org.gnome.desktop.sound event-sounds = false)" gsettings set org.gnome.desktop.sound event-sounds false
    else
      warn "GNOME gsettings key org.gnome.desktop.sound event-sounds not writable; skipping."
    fi
  fi
}

restart_wireplumber() {
  if command -v systemctl >/dev/null 2>&1 && systemctl --user cat wireplumber.service >/dev/null 2>&1; then
    run_cmd "Restarted wireplumber.service" systemctl --user restart wireplumber.service
    if [[ "$DRY_RUN" -eq 0 ]]; then
      printf '\n'
      log "Done! If your earbuds switched to Hands-Free (HFP) during the WirePlumber restart,"
      log "disconnect and reconnect them once (or select A2DP in Sound settings) so A2DP reloads cleanly."
    fi
  else
    warn "Could not restart wireplumber.service automatically; restart WirePlumber or log out and back in."
  fi
}

main() {
  parse_args "$@"
  check_wireplumber_version
  resolve_optional_choices
  save_backup_once
  install_wireplumber_rule
  enable_mpris_proxy
  apply_optional_settings
  restart_wireplumber
}

main "$@"
