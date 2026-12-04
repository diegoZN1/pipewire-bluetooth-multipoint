#!/usr/bin/env bash
set -euo pipefail

# Revert changes applied by install.sh using the saved pre-install backup when available.

WP_CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/wireplumber/wireplumber.conf.d"
TARGET_CONF="${WP_CONF_DIR}/51-bluez-multipoint.conf"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/pipewire-bluetooth-multipoint"
BACKUP_FILE="${STATE_DIR}/backup.env"
PREINSTALL_CONF="${STATE_DIR}/51-bluez-multipoint.conf.preinstall"

DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: uninstall.sh [OPTIONS]

Revert PipeWire / WirePlumber Bluetooth multipoint configuration changes.

Options:
  --dry-run   Print planned actions without modifying files or services
  -h, --help  Show this help message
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
}

restore_from_backup() {
  local had_conf=0
  local prev_mpris="disabled"
  local prev_autoswitch=""
  local prev_gnome_sounds=""

  if [[ -f "$BACKUP_FILE" ]]; then
    # Parse known keys safely rather than sourcing arbitrary shell code
    had_conf="$(awk -F= '/^HAD_CONF=/{print $2}' "$BACKUP_FILE" || echo 0)"
    prev_mpris="$(awk -F= '/^PREV_MPRIS=/{print $2}' "$BACKUP_FILE" || echo disabled)"
    prev_autoswitch="$(awk -F= '/^PREV_AUTOSWITCH=/{print $2}' "$BACKUP_FILE" || true)"
    prev_gnome_sounds="$(awk -F= '/^PREV_GNOME_SOUNDS=/{print $2}' "$BACKUP_FILE" || true)"
  else
    warn "No backup file found at $BACKUP_FILE; reverting to standard system defaults."
  fi

  if [[ "$had_conf" == "1" && -f "$PREINSTALL_CONF" ]]; then
    run_cmd "Restored previous $TARGET_CONF" cp -f "$PREINSTALL_CONF" "$TARGET_CONF"
  elif [[ -f "$TARGET_CONF" ]]; then
    run_cmd "Removed $TARGET_CONF" rm -f "$TARGET_CONF"
  fi

  if command -v wpctl >/dev/null 2>&1; then
    if [[ "$prev_autoswitch" == "true" || "$prev_autoswitch" == "false" ]]; then
      run_cmd "" wpctl settings --reset bluetooth.autoswitch-to-headset-profile
      if [[ "$prev_autoswitch" == "false" ]]; then
        run_cmd "" wpctl settings --save bluetooth.autoswitch-to-headset-profile false
      fi
      [[ "$DRY_RUN" -eq 1 ]] || log "Restored bluetooth.autoswitch-to-headset-profile (${prev_autoswitch})"
    else
      run_cmd "Reset bluetooth.autoswitch-to-headset-profile to default" wpctl settings --reset bluetooth.autoswitch-to-headset-profile
    fi
  fi

  if command -v systemctl >/dev/null 2>&1 && systemctl --user cat mpris-proxy.service >/dev/null 2>&1; then
    if [[ "$prev_mpris" == "disabled" ]]; then
      run_cmd "Disabled and stopped mpris-proxy.service" systemctl --user disable --now mpris-proxy.service
    else
      log "Leaving mpris-proxy.service state unchanged (was: $prev_mpris)"
    fi
  fi

  if [[ -n "$prev_gnome_sounds" ]] && command -v gsettings >/dev/null 2>&1 && gsettings writable org.gnome.desktop.sound event-sounds >/dev/null 2>&1; then
    run_cmd "Restored org.gnome.desktop.sound event-sounds = $prev_gnome_sounds" gsettings set org.gnome.desktop.sound event-sounds "$prev_gnome_sounds"
  fi

  if [[ "$DRY_RUN" -eq 0 && -d "$STATE_DIR" ]]; then
    rm -rf "$STATE_DIR"
    log "Cleaned up backup state at $STATE_DIR"
  elif [[ "$DRY_RUN" -eq 1 && -d "$STATE_DIR" ]]; then
    printf '[dry-run] Would remove %s\n' "$STATE_DIR"
  fi
}

restart_wireplumber() {
  if command -v systemctl >/dev/null 2>&1 && systemctl --user cat wireplumber.service >/dev/null 2>&1; then
    run_cmd "Restarted wireplumber.service" systemctl --user restart wireplumber.service
  fi
}

main() {
  parse_args "$@"
  restore_from_backup
  restart_wireplumber
}

main "$@"
