# PipeWire Bluetooth Multipoint Fix

> [Leer en Español](README.es.md)

Fix "sticky" or unresponsive **Bluetooth multipoint switching** on Linux (**PipeWire + WirePlumber ≥ 0.5 + BlueZ**), tested on Fedora Workstation with **Huawei FreeBuds Pro 3** (and applicable to any non-preemptive multipoint earbuds/headphones such as Sony, Bose, Soundcore, Jabra, etc.).

![Fedora Linux Bluetooth Multipoint: Before vs. After](assets/fedora-bluetooth-multipoint.jpg)

## Why Linux Feels "Stuck" Compared to Windows

Bluetooth multipoint arbitration happens inside your headphones' firmware, not in a universal Bluetooth SIG standard. Strict multipoint headphones (like Huawei FreeBuds Pro 3) enforce two rules:

1. **No media-to-media hijacking:** pressing Play on your phone will **not** take over audio if your PC still appears to be streaming A2DP.
2. **Calls / HFP strictly outrank media:** if the PC opens a Hands-Free (HFP/SCO) microphone channel, the phone cannot pull media focus.

Windows releases idle A2DP streams aggressively and couples playback state directly via **SMTC → AVRCP**. Out of the box on Linux, four defaults often combine to keep your headphones locked to the PC:

| Root Cause | What Happens on Linux | Fix Included |
| :--- | :--- | :--- |
| **5-second A2DP hold** | WirePlumber's `suspend-node.lua` waits **5 s** after playback pauses before suspending `bluez_output.*`. Until then, PipeWire keeps BlueZ `MediaTransport1` `"active"` (`AVDTP STREAMING`). | Lower `session.suspend-timeout-seconds` to **`1`** (or `2`) on `~bluez_output.*`. |
| **Missing AVRCP state** | Without `mpris-proxy`, BlueZ has no `MediaPlayer1` object and never sends AVRCP `Playing` / `Paused` status updates from apps like Chrome, Firefox, or Spotify. | Enable and start `mpris-proxy.service`. |
| **Hidden HFP mic locks** | `bluetooth.autoswitch-to-headset-profile` defaults to `true`, so browsers, WebRTC tabs, or desktop audio meters can silently switch the headset to HFP/mSBC. | Disable autoswitch (`false`) — you can still pick HFP manually in Sound settings when needed. |
| **Notification wakeups** | Short desktop alert sounds (even muted ones — PipeWire issue `#2900`) re-acquire `MediaTransport1` (`AVDTP_START`) and steal focus back from your phone. | Optionally disable GNOME system event sounds (`event-sounds = false`). |

---

## Quick Start

Requires **WirePlumber ≥ 0.5** (uses modern `.conf` SPA-JSON rules, not legacy 0.4 `.lua` scripts).

```bash
git clone https://github.com/diegoZN1/pipewire-bluetooth-multipoint.git
cd pipewire-bluetooth-multipoint

# Optional: preview what will change without touching your system
./scripts/install.sh --dry-run

# Interactive install (asks before changing HFP autoswitch & GNOME event sounds)
./scripts/install.sh

# Or non-interactive install with recommended defaults
./scripts/install.sh --yes
```

Verify your live state at any time with the read-only diagnostic tool:

```bash
./scripts/diagnose.sh
```

### Manual Installation (Without Script)

1. Copy [`wireplumber/51-bluez-multipoint.conf`](wireplumber/51-bluez-multipoint.conf) to `~/.config/wireplumber/wireplumber.conf.d/51-bluez-multipoint.conf`.
2. Enable `mpris-proxy`:
   ```bash
   systemctl --user enable --now mpris-proxy.service
   ```
3. *(Optional — recommended if you don't rely on automatic headset mic switching for PC calls)*:
   ```bash
   wpctl settings --save bluetooth.autoswitch-to-headset-profile false
   ```
4. *(Optional — GNOME)* Disable desktop alert chimes:
   ```bash
   gsettings set org.gnome.desktop.sound event-sounds false
   ```
5. Restart WirePlumber:
   ```bash
   systemctl --user restart wireplumber.service
   ```

---

## Tuning & Trade-offs

* **`1` second vs `2` seconds (`session.suspend-timeout-seconds`):**
  * `1` gives near-instant handoff to your phone after pausing on Linux.
  * If you notice the very first ~200–400 ms of audio getting clipped when resuming playback on the PC, edit `~/.config/wireplumber/wireplumber.conf.d/51-bluez-multipoint.conf` and change `1` to `2` (or run `./scripts/install.sh --timeout 2 --yes`), then restart `wireplumber.service`.
* **Using the headset microphone on Linux:**
  * With `bluetooth.autoswitch-to-headset-profile = false`, apps won't accidentally force HFP mode. When you genuinely want to use the earbuds' mic on your PC, switch the device profile manually to **Handsfree (HFP)** in your desktop Sound settings (or `pavucontrol`) and switch back to **A2DP** afterwards.
* **Huawei AI Life (Phone App):**
  * Ensure **Dual-device connection** is enabled. If multipoint handoffs still stutter when your Linux host negotiates **LDAC**, try setting AI Life to **Prioritise connection quality** (or switching the profile codec in Linux Sound settings to **AAC** / **SBC**).

---

## What NOT to Do (Common Bad Advice Online)

* **Do NOT set `session.suspend-timeout-seconds = 0`** on Bluetooth outputs. A value of `0` disables idle suspension entirely, keeping `MediaTransport1` `"active"` forever and breaking multipoint switching.
* **Do NOT enable `bluez5.dummy-avrcp-player = true`.** PipeWire's dummy AVRCP player statically broadcasts `"Playing"` continuously even when audio is paused, confusing headset multipoint arbitration and conflicting with `mpris-proxy`.

---

## Troubleshooting Edge Cases

* **An app keeps the channel open even when paused:** Run `pw-top` or `pactl list sink-inputs` while paused. Some Electron apps, games, browser tabs with active WebAudio contexts, or audio filter chains (e.g., EasyEffects) keep an uncorked silent stream open, preventing `bluez_output.*` from entering idle/suspend.
* **Dual-boot Windows + Linux on the same machine:** If both OSes share the same Bluetooth adapter MAC address without synced Link Keys (e.g., via `bt-dualboot`), reconnecting across OSes causes pairing-key mismatches and stuck handoffs.

---

## Uninstall / Revert

The installer backs up your original pre-install state in `~/.local/state/pipewire-bluetooth-multipoint/backup.env`. To revert cleanly:

```bash
./scripts/uninstall.sh
```

## License

[MIT](LICENSE)
