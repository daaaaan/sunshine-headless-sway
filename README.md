# Headless Sway + Sunshine Game Streaming

> **This repository is no longer maintained and has been archived (December 2026).**
> It still works as a starting point, but several forks have carried it further and fixed
> open issues here. Ones worth looking at:
>
> - [moedesux/sunshine-headless-sway](https://github.com/moedesux/sunshine-headless-sway) (Hyprland hosts, NVIDIA/uwsm fixes, audio isolation, Lutris and Heroic)
> - [benjcrich/sunshine-headless-sway](https://github.com/benjcrich/sunshine-headless-sway) (CachyOS + NVIDIA rework, display detection, uninstall script)
> - [phamaralbr/sunshine-headless-sway](https://github.com/phamaralbr/sunshine-headless-sway) (input isolation with a dedicated seat)
> - [linkion/steam-headless-sway](https://github.com/linkion/steam-headless-sway) (seat-tag input isolation, PipeWire routing, cursor scaling)
> - [akamamara/sunshine-headless-sway](https://github.com/akamamara/sunshine-headless-sway) (per-game systemd units, reworked installer)
> - [corporategoth/sunshine-headless-sway](https://github.com/corporategoth/sunshine-headless-sway) (clean session exit, Wine launcher support)
>
> Thanks to everyone who forked, filed issues and sent pull requests.

> **DISCLAIMER**: This is provided as-is with absolutely no warranty or guarantee. Use at your own risk. This may break your system, eat your configs, set your GPU on fire, or summon an elder god. The author(s) take no responsibility for anything that happens as a result of using this software. You have been warned.

![Architecture Diagram](diagram.svg)

Stream games from a headless Sway session using [Sunshine](https://github.com/LizardByte/Sunshine) and [Moonlight](https://moonlight-stream.org/), without disrupting your main desktop session.

This setup runs a separate headless Wayland compositor (Sway) dedicated to game streaming. Your primary desktop (GNOME, KDE, etc.) continues running normally — audio, display, and input are fully isolated.

## Why headless?

- Stream games without taking over your main display
- Dynamic resolution matching — the headless output adapts to your Moonlight client
- Game audio routes only to the stream, host audio is unaffected
- Works with NVIDIA GPUs using NVENC hardware encoding
- Minimal overhead when idle (~420MB RAM, negligible CPU)

## Requirements

- **OS**: Linux with systemd user services (tested on CachyOS/Arch and Ubuntu 25.10)
- **GPU**: NVIDIA with proprietary drivers (for NVENC)
- **Packages**: `sway`, `swaybg`, `pipewire`, `wireplumber`, `xdg-desktop-portal-wlr`
- **Sunshine**: [LizardByte Sunshine](https://github.com/LizardByte/Sunshine/releases) v2026.226+ (deb for Ubuntu, `sunshine` AUR package for Arch)
- **Client**: [Moonlight](https://moonlight-stream.org/) on any device

## Quick install

```bash
git clone https://github.com/daaaaan/sunshine-headless-sway.git
cd sunshine-headless-sway
./install.sh
```

The install script will:
- Install missing dependencies (`sway`, `swaybg`, `xdg-desktop-portal-wlr`) via pacman or apt
- Auto-detect your desktop environment (GNOME or KDE) for input isolation
- Auto-detect your Sunshine installation path
- Detect the correct Wayland display number and user ID
- Template all config files with your system's paths
- Install and enable the systemd services
- Preserve any existing Sunshine config you already have

## Manual setup

If you prefer to install manually, see the [manual setup guide](#manual-setup-guide) below.

## Architecture

```
┌─────────────────────────────────────────────────────┐
│  Main Desktop (GNOME/KDE)          wayland-0        │
│  └─ Normal apps, browser, etc.                      │
│  └─ Audio → your speakers/headphones                │
├─────────────────────────────────────────────────────┤
│  Headless Sway                     wayland-1        │
│  └─ Games launched via Sunshine                     │
│  └─ Audio → sink-sunshine-stereo → Moonlight stream │
│  └─ Video → wlr-screencopy → NVENC → Moonlight     │
└─────────────────────────────────────────────────────┘
```

Two systemd user services manage the stack:

1. **`sway-sunshine.service`** — runs a headless Sway compositor with no physical display
2. **`sunshine-headless.service`** — runs Sunshine pointed at the headless Sway session

## Adding games

Edit `~/.config/sunshine/apps.json` to add Steam games. Find the app ID on [SteamDB](https://steamdb.info/) and add an entry:

```json
{
  "name": "Game Name",
  "detached": [
    "swaymsg exec 'steam steam://rungameid/APP_ID'"
  ],
  "prep-cmd": [
    {
      "do": "~/.config/sway-sunshine/set-resolution.sh",
      "undo": ""
    }
  ]
}
```

Restart Sunshine after editing: `systemctl --user restart sunshine-headless.service`

## Running Wine-based launchers (Heroic, Lutris, Ubisoft Connect, etc.)

Native Linux launchers (Heroic, Lutris) generally work fine with a plain `cmd` entry pointed at the binary, same as any other app. Windows-only launchers run under Wine (e.g. Ubisoft Connect, GOG Galaxy) need two extra things this repo doesn't set up by default. `sway-sunshine/start-wine-launcher.sh` is a template covering both -- copy it and fill in your `WINEPREFIX` and executable path.

### The fake systray window

Wine's `explorer.exe` renders a fallback for any app using the Windows system tray API as its own tiny floating window, since there's no real host tray/`StatusNotifierWatcher` in this headless session for it to dock into. It shows up as a small (~164x79px), title-less, always-on-top window sitting over whatever's streaming, movable but with no visible way to close it. The `for_window [class="explorer.exe"] move to scratchpad` rule in `sway-sunshine/config` hides it. Killing the window instead of scratchpadding it isn't a good substitute -- `explorer.exe` backs other Wine shell services too.

### Capping the resolution a game can request

The headless Sway output has no real monitor behind it, so nothing stops a game from switching to a resolution larger than what Moonlight actually negotiated -- confirmed directly, a game switched itself to 4K from its own in-game display settings while the client had negotiated 1080p. `set-resolution.sh` only sets the output's size once, at session start; it isn't an enforced ceiling a game can't exceed later.

The fix is Wine's own explicit virtual desktop feature: `wine explorer /desktop=Default,WxH your-launcher.exe` runs the launcher (and anything it spawns, e.g. a game) inside a Wine-managed virtual desktop capped to `WxH`. This makes Wine's own emulated monitor report only that one size, so a game genuinely cannot see or request anything larger -- not just get denied after asking. `start-wine-launcher.sh` computes `WxH` by querying the headless output's current mode directly (`swaymsg -t get_outputs`) rather than trusting `SUNSHINE_CLIENT_WIDTH`/`HEIGHT` to be forwarded into the script's own environment, since `set-resolution.sh`'s prep-cmd is guaranteed to have already set it correctly moments earlier.

This is a per-launch CLI flag, not a registry setting Wine persists -- it has zero effect if the same launcher is ever run outside this setup (e.g. directly on your normal desktop), so there's no risk of a Moonlight session's resolution cap leaking into unrelated use of the same Wine prefix.

### Why this needs `wait-for-exit.sh`'s redraw nudge

A launcher that hands off to a game and later regains its own window (see [Ending sessions cleanly](#ending-sessions-cleanly-cmd-vs-detached)) can hit a Sunshine capture bug: the reclaimed window is completely healthy from Sway's own perspective (correct size, `visible: true`, `fullscreen_mode: 1`), but Sunshine's damage-tracked capture shows a stale black frame instead of it. The same toggle also fixes a separate, unrelated symptom seen on a plain first launch -- a stray client-side titlebar visible despite Sway already reporting the window as fullscreen. `wait-for-exit.sh` applies this nudge automatically on every window-set change, so a launcher entry using it gets this fix for free; no extra wiring needed in `start-wine-launcher.sh` itself.

## How it works

### NVIDIA + headless Sway renderer

The Sway service uses `WLR_RENDERER=gles2` by default. Older wlroots versions have DRM format modifier incompatibilities with NVIDIA's headless backend when using the Vulkan renderer. This may be resolved in wlroots 0.18+, but gles2 remains the safe default.

### Audio isolation

Game audio is routed exclusively to the Moonlight stream without touching your host audio:

- A persistent PipeWire null sink (`sink-sunshine-stereo`) is created via config drop-in — it always exists, even when Moonlight is disconnected or backgrounded
- `PULSE_SINK=sink-sunshine-stereo` is set in the Sway service environment, so apps launched in the headless session output to this sink
- `audio_sink = sink-sunshine-stereo` in `sunshine.conf` tells Sunshine to capture from that sink
- `restore-default-sink.sh` runs as a prep command to prevent Sunshine from hijacking your host's default audio sink — it detects the change and restores it within seconds
- When Moonlight is backgrounded, game audio stays in the persistent null sink (silent) instead of reverting to your host speakers
- Your main desktop audio continues through your normal output device

### Dynamic resolution

When a Moonlight client connects, Sunshine runs `set-resolution.sh` as a prep command. This uses `SUNSHINE_CLIENT_WIDTH`, `SUNSHINE_CLIENT_HEIGHT`, and `SUNSHINE_CLIENT_FPS` environment variables to resize the headless output to match the client exactly. On disconnect, `reset-resolution.sh` reverts to 1080p.

### Wayland display numbering

The headless Sway session typically gets `wayland-1` (assuming your main desktop is `wayland-0`). The install script detects this automatically. To check manually:

```bash
ls /run/user/$(id -u)/wayland-*
```

### IPC socket

Sway creates its IPC socket at the path specified by `SWAYSOCK` (`/run/user/<uid>/sway-sunshine.sock`). The service cleans up stale sockets on restart via `ExecStartPre`. All `swaymsg` commands in the apps and scripts reference this socket explicitly.

### Ending sessions cleanly (`cmd` vs `detached`)

Sunshine app entries can run their launch command as `detached` (fire-and-forget -- Sunshine never checks on it again) or `cmd` (tracked -- Sunshine waits on the process and ends the Moonlight session when it exits).

`detached` is easy to reach for since `swaymsg exec` itself returns immediately, but it means quitting Steam (or any app) leaves the Moonlight session connected and streaming an empty desktop until you manually disconnect. `start-steam-game.sh` and `apps.json` in this repo use `cmd`, with `wait-for-exit.sh` doing the actual waiting.

The tricky part is that `swaymsg exec` detaches the real process from the calling script's own child-process tree -- there's no `$!` to `wait` on. `wait-for-exit.sh` bridges that gap by polling Sway's own window tree (`swaymsg -t get_tree`) instead of tracking a specific pid or process name. It tracks the *set* of pids currently owning a window and considers the app gone once that set is empty and every pid that was ever in it is confirmed dead (`kill -0`). This also lets one launcher hand off to a child process (a game launcher starting a game) without the handoff gap being mistaken for the app quitting -- see the comments in the script for the three narrower approaches that were tried and broke on that exact case.

To use it in your own app entries:

```json
{
  "name": "My Game",
  "cmd": "/home/YOUR_USER/.config/sway-sunshine/start-my-game.sh",
  ...
}
```

```bash
#!/bin/bash
# start-my-game.sh
export SWAYSOCK="/run/user/$(id -u)/sway-sunshine.sock"
swaymsg exec "my-game-command"
"$(dirname "$0")/wait-for-exit.sh"
```

`wait-for-exit.sh` also applies a "redraw nudge" (toggling the resulting window's fullscreen state off then on) whenever the tracked window set changes. This isn't just cosmetic -- see [Running Wine-based launchers](#running-wine-based-launchers-heroic-lutris-ubisoft-connect-etc) for why it's necessary for some apps, not just a nice-to-have.

## Troubleshooting

### Blank display / error code -1

- Check `~/.config/sunshine/sunshine.log` for `Frame capture failed`
- Ensure `WLR_RENDERER=gles2` is set in `sway-sunshine.service` (not `vulkan`)
- Verify Sunshine is connecting to the correct Wayland display

### Input isolation

Input is fully isolated between your desktop and the streaming session. Sunshine creates virtual input devices (vendor `0xBEEF`, product `0xDEAD`) that must be hidden from your host desktop while remaining accessible to the headless Sway session.

The install script **auto-detects your desktop environment** and installs the appropriate udev rule. Both approaches install to `/etc/udev/rules.d/85-sunshine-input-isolation.rules`.

#### GNOME (Mutter)

Uses the `mutter-device-ignore` property — a targeted GNOME-specific mechanism that tells Mutter to skip specific devices while leaving them visible to other consumers:

```udev
ACTION=="add|change", SUBSYSTEM=="input", ATTRS{id/vendor}=="beef", ATTRS{id/product}=="dead", ENV{mutter-device-ignore}="1"
```

#### KDE (KWin)

KWin has no equivalent to `mutter-device-ignore`. Instead, the udev rule strips `ID_INPUT` tags so KWin never discovers the devices as inputs:

```udev
ACTION=="add|change", SUBSYSTEM=="input", ATTRS{id/vendor}=="beef", ATTRS{id/product}=="dead", ENV{ID_INPUT}="", ENV{ID_INPUT_KEYBOARD}="", ENV{ID_INPUT_MOUSE}="", ENV{ID_INPUT_TOUCHPAD}=""
```

> **Note**: The KDE method also works for GNOME and other compositors, but is more aggressive — it hides the devices from *all* desktop tools (e.g., Settings panels). The `mutter-device-ignore` method is preferred for GNOME since it's more targeted.

#### How isolation works

- The **udev rule** prevents the host compositor from claiming Sunshine's virtual inputs (method varies by DE, see above)
- The headless Sway uses `WLR_BACKENDS=headless,libinput` with `LIBSEAT_BACKEND=noop` and runs under the `input` group via `sg` to access input devices without a logind seat
- The **Sway config** disables all physical host devices and only enables Sunshine's passthrough devices, so your physical keyboard and mouse don't leak into the streaming session
- Gamepads are read directly by Steam via evdev, bypassing the compositor entirely

#### Switching DE method manually

If you switch desktop environments, reinstall the appropriate rule:

```bash
# For GNOME
sudo cp udev/85-sunshine-input-isolation-gnome.rules /etc/udev/rules.d/85-sunshine-input-isolation.rules

# For KDE
sudo cp udev/85-sunshine-input-isolation-kde.rules /etc/udev/rules.d/85-sunshine-input-isolation.rules

# Reload
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=input
```

### No input / can't control games

- The `xdg-desktop-portal-wlr` package must be installed
- Check that `/dev/uinput` is accessible to your user (Sunshine's udev rules should handle this)
- Verify the libinput backend is active: `SWAYSOCK=/run/user/$(id -u)/sway-sunshine.sock swaymsg -t get_inputs` should show Sunshine passthrough devices with `events: enabled`

### Games don't launch

- Verify the Sway IPC socket exists: `ls -la /run/user/$(id -u)/sway-sunshine.sock`
- Test manually: `SWAYSOCK=/run/user/$(id -u)/sway-sunshine.sock swaymsg -t get_tree`
- If the socket is stale after a restart, the `ExecStartPre` cleanup in the service handles it

### Audio bleeds to host

- Verify `audio_sink = sink-sunshine-stereo` is in `~/.config/sunshine/sunshine.conf`
- Check `PULSE_SINK=sink-sunshine-stereo` is in `sway-sunshine.service`
- Verify the `restore-default-sink.sh` prep command is in `apps.json` — without it, Sunshine sets `sink-sunshine-stereo` as the system-wide default, routing all host audio into the stream
- Confirm your default sink after connecting: `wpctl status | grep '\*'`

### UPnP port mapping failures

These errors (`Failed to map UDP/TCP`) are harmless if you're connecting over LAN or a VPN like Tailscale. They only matter for WAN connections through your router.

## Manual setup guide

If you'd rather not use the install script:

### 1. Install dependencies

**Arch / CachyOS:**
```bash
sudo pacman -S sway swaybg xdg-desktop-portal-wlr
```

**Ubuntu / Debian:**
```bash
sudo apt install sway swaybg xdg-desktop-portal-wlr
```

### 2. Copy config files

```bash
# Sway config and scripts
mkdir -p ~/.config/sway-sunshine
cp sway-sunshine/config ~/.config/sway-sunshine/
cp sway-sunshine/set-resolution.sh ~/.config/sway-sunshine/
cp sway-sunshine/reset-resolution.sh ~/.config/sway-sunshine/
chmod +x ~/.config/sway-sunshine/*.sh

# Sunshine config
cp sunshine/sunshine.conf ~/.config/sunshine/sunshine.conf
cp sunshine/apps.json ~/.config/sunshine/apps.json

# PipeWire persistent audio sink
mkdir -p ~/.config/pipewire/pipewire.conf.d
cp pipewire/sunshine-null-sink.conf ~/.config/pipewire/pipewire.conf.d/
systemctl --user restart pipewire.service

# Systemd services
mkdir -p ~/.config/systemd/user
cp systemd/sway-sunshine.service ~/.config/systemd/user/
cp systemd/sunshine-headless.service ~/.config/systemd/user/
```

### 3. Edit paths

Update the following in the copied files to match your system:

- `sunshine-headless.service`: set `ExecStart` to your Sunshine path, `WAYLAND_DISPLAY` to your headless display
- `sway-sunshine.service`: update `/run/user/1000/` to `/run/user/$(id -u)/` if your UID isn't 1000
- `apps.json`: update `/home/YOUR_USER/` to your home directory
- `set-resolution.sh` / `reset-resolution.sh`: update the socket path if your UID isn't 1000

### 4. Enable and start

```bash
systemctl --user daemon-reload
systemctl --user enable --now sway-sunshine.service
systemctl --user enable --now sunshine-headless.service
```

### 5. Pair with Moonlight

Open Moonlight, find your host, and pair using the PIN at `https://YOUR_HOST:47990`.

## File structure

```
/etc/udev/rules.d/
└── 85-sunshine-input-isolation.rules  # Installed by install.sh (GNOME or KDE variant)

~/.config/
├── pipewire/pipewire.conf.d/
│   └── sunshine-null-sink.conf # Persistent audio sink (survives disconnect)
├── sway-sunshine/
│   ├── config                  # Headless Sway compositor config (input isolation)
│   ├── set-resolution.sh       # Dynamic resolution on connect
│   ├── reset-resolution.sh     # Reset resolution on disconnect
│   ├── restore-default-sink.sh # Prevents Sunshine from hijacking host audio
│   ├── start-steam-game.sh     # Launches Steam, tracked via wait-for-exit.sh
│   ├── stop-steam-game.sh      # Undo-cmd cleanup for Steam entries
│   ├── start-wine-launcher.sh  # Template for Wine-based launchers (see below)
│   └── wait-for-exit.sh        # Generic app-exit detection for `cmd` entries
├── sunshine/
│   ├── sunshine.conf           # Sunshine server config
│   └── apps.json               # Game/app entries for Moonlight
└── systemd/user/
    ├── sway-sunshine.service   # Headless Sway compositor service
    └── sunshine-headless.service # Sunshine streaming service
```

## License

MIT — do whatever you want with it, but don't blame us if something breaks.
