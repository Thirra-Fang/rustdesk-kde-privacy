# rustdesk-kde-privacy

[中文](README.md) | **English**

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Desktop: KDE Plasma 6 Wayland](https://img.shields.io/badge/Desktop-KDE%20Plasma%206%20Wayland-1d99f3.svg)](#requirements)
[![Shell: Bash](https://img.shields.io/badge/Shell-Bash-4eaa25.svg)](#cli-reference)

A lightweight **virtual-display privacy screen toolkit for RustDesk on Linux KDE Plasma 6 (Wayland)**. It creates a KWin virtual monitor to host your desktop while disabling the physical panel—keeping the local screen completely blank for bystanders while your remote RustDesk session stays smooth and interactive.

---

## Why This Project?

Privacy screen support for RustDesk on Linux Wayland has well-known caveats:

| Approach | Typical Limitation |
|----------|--------------------|
| Built-in RustDesk Privacy Mode | Unavailable or unreliable on Linux Wayland |
| `kscreen-doctor --dpms off` | Often freezes the remote Wayland/Portal capture stream when the output sleeps |
| Setting brightness to `0` | Many panels remain faintly visible and can wake unexpectedly |
| **This project (Virtual Monitor + Soft-Off Mirror)** | **KWin virtual output hosts the desktop while the physical panel is disabled; toggling local view mirrors the virtual screen without dropping RustDesk** |

---

## How It Works & State Machine

Using KDE's `krfb-virtualmonitor`, the scripts spin up a virtual output (default `Virtual-rdprivacy`) matching your physical display's resolution and HiDPI scale, and orchestrate output state via `kscreen-doctor`:

```mermaid
stateDiagram-v2
    [*] --> OFF
    OFF --> ON : rd-privacy-on / Meta+Shift+P\nCreate virtual monitor + disable physical display
    ON --> SOFT : rd-privacy-off / Meta+Shift+O\nSoft-off: mirror virtual output onto physical panel (no drop)
    SOFT --> ON : rd-privacy-on / Meta+Shift+P\nReuse virtual monitor, hide physical panel
    SOFT --> OFF : Second rd-privacy-off / Meta+Shift+O\nFull teardown, restore physical display only
    ON --> OFF : rd-privacy-off --full\nForce immediate full teardown
    ON --> PARTIAL : Crash / stale state across reboot
    SOFT --> PARTIAL : Crash / stale state across reboot
    PARTIAL --> OFF : rd-privacy-rescue\nTTY / SSH emergency restore
    ON --> OFF : rd-privacy-rescue
```

---

## Features

- **True Local Blank Screen**: Disables the physical output completely via `kscreen-doctor` while RustDesk continues capturing the virtual display through Wayland/Portal.
- **Two-Stage Soft-Off**: First trigger of `rd-privacy-off` enables the physical display as a **mirror** of the virtual monitor (`SOFT` mode), keeping the capture target intact so RustDesk usually stays connected. A second trigger (or `--full`) destroys the virtual monitor.
- **Zero-Config Auto-Detection**: Automatically detects your physical output name (`eDP-*`, `DP-*`, `HDMI-*`, etc.), resolution, HiDPI scale factor, and localized XDG Desktop directory.
- **Desktop Icon Rebinding**: Rebinds Plasma Folder View icons to screen `0` (virtual primary) so your remote desktop does not appear empty.
- **Ephemeral Random Password**: Generates a fresh 24-character random password for `krfb-virtualmonitor` on every session by default.
- **TTY / SSH Emergency Rescue**: `rd-privacy-rescue` safely restores the physical display even if you are locked out on a blank screen.
- **Scriptable Exit Codes**: `rd-privacy-status` exits with `0` (`ON`), `1` (`OFF`), `2` (`PARTIAL`), or `3` (`SOFT`) for easy integration with panels, Waybar, or custom scripts.

---

## Requirements

- **Desktop**: KDE Plasma 6 on Wayland
- **Required**:
  - `krfb` (provides `krfb-virtualmonitor`)
  - `libkscreen` / `kscreen` (provides `kscreen-doctor`)
  - `bash`, `python3`
- **Optional** (degrades gracefully if absent):
  - `libnotify` (`notify-send` desktop notifications)
  - `kconfig` (`kwriteconfig6`, desktop icon mapping)
  - `xdg-user-dirs` (`xdg-user-dir`)
  - `kservice` (`kbuildsycoca6`, refreshes KDE shortcut cache)

### Installing Dependencies

```bash
# Arch Linux / CachyOS / EndeavourOS
sudo pacman -S krfb libkscreen python libnotify

# Fedora KDE
sudo dnf install krfb kscreen python3 libnotify

# Debian / Ubuntu / Kubuntu (Plasma 6)
sudo apt install krfb kscreen python3 libnotify-bin

# openSUSE Tumbleweed / Slowroll
sudo zypper install krfb kscreen6 python3 libnotify-tools
```

---

## Quick Start

```bash
git clone https://github.com/ThirraFang/rustdesk-kde-privacy.git
cd rustdesk-kde-privacy

# (Optional) Verify runtime dependencies first
./install.sh --check-only

# Install scripts to ~/.local/bin and KDE desktop entries / shortcuts
./install.sh
```

> [!TIP]
> To symlink scripts directly from your cloned repository for live editing:
> ```bash
> ./install.sh --symlink
> ```

### Installer Options

| Flag | Description |
|------|-------------|
| `--bindir DIR` | Target script directory (default: `~/.local/bin`) |
| `--appdir DIR` | Target `.desktop` directory (default: `~/.local/share/applications`) |
| `--symlink` | Create symlinks instead of copying scripts |
| `--no-desktop` | Skip installing `.desktop` entries and KDE shortcuts |
| `--shortcut-on KEY` | Default global shortcut for Privacy On (default: `Meta+Shift+P`) |
| `--shortcut-off KEY` | Default global shortcut for Privacy Off (default: `Meta+Shift+O`) |
| `--check-only` | Check runtime dependencies and exit without modifying files |

After installation, **RustDesk Privacy On** (`Meta+Shift+P`) and **RustDesk Privacy Off** (`Meta+Shift+O`) appear in **KDE System Settings → Shortcuts** and can be customized freely.

---

## Usage

### Action Reference

| Action | Default Shortcut | Command | Behavior | Remote Reconnect? |
|--------|------------------|---------|----------|-------------------|
| Privacy On (first time) | `Meta+Shift+P` | `rd-privacy-on` | Creates virtual monitor & disables physical display | May need 1 reconnect if already connected |
| Privacy On (reusing virtual) | `Meta+Shift+P` | `rd-privacy-on` | Reuses virtual monitor, hides physical display | Usually no |
| Soft Off | `Meta+Shift+O` | `rd-privacy-off` | Mirrors virtual monitor onto physical panel | Usually no |
| Full Off | `Meta+Shift+O` again | `rd-privacy-off` or `rd-privacy-off --full` | Destroys virtual monitor, physical panel only | May be needed |
| Check Status | — | `rd-privacy-status` | Prints `ON` / `SOFT` / `OFF` / `PARTIAL` | — |
| Emergency Rescue | — | `rd-privacy-rescue` | Forces physical display back on & cleans up | May be needed |

### Recommended Workflow

1. Press `Meta+Shift+P` **before** connecting with RustDesk so the portal binds directly to the virtual monitor.
2. Need to glance at the local screen mid-session? Press `Meta+Shift+O` once (`SOFT` mirror mode), then `Meta+Shift+P` to re-hide without disconnecting RustDesk.
3. Finished with remote control? Disconnect RustDesk, then press `Meta+Shift+O` again (or run `rd-privacy-off --full`) to tear down the virtual monitor cleanly.

For pairing this tool with direct LAN RustDesk connections, see [docs/rustdesk-lan-setup.md](docs/rustdesk-lan-setup.md) (in Chinese).

---

## CLI Reference

All commands accept `-h` / `--help` and `-V` / `--version`.

- **`rd-privacy-on`**
  - `-p, --physical OUTPUT`: Override physical display name (e.g., `eDP-1`, `DP-1`)
  - `-r, --resolution WxH`: Override virtual monitor resolution (e.g., `1920x1080`)
  - `-s, --scale FACTOR`: Override HiDPI scale factor (e.g., `1.5`)
- **`rd-privacy-off`**
  - `-f, --full`: Force immediate full teardown (same as `RD_PRIVACY_FULL=1`)
  - `--soft`: Force soft-off mirroring if virtual output is present
- **`rd-privacy-status`**
  - Exit codes: `0` = `ON`, `1` = `OFF`, `2` = `PARTIAL`, `3` = `SOFT`
- **`rd-privacy-rescue`**
  - `-p, --physical OUTPUT`: Override physical display name to restore

---

## Configuration

Copy `config.example` to `~/.config/rd-privacy/config` for persistent customization:

```bash
mkdir -p ~/.config/rd-privacy
cp config.example ~/.config/rd-privacy/config
```

Precedence: **CLI flags > environment variables > `~/.config/rd-privacy/config` > auto-detected defaults**.

| Key | Default | Description |
|-----|---------|-------------|
| `RD_PRIVACY_PHYSICAL` | Auto-detected | Physical display name from `kscreen-doctor -o` |
| `RD_PRIVACY_RESOLUTION` | Matches physical | Virtual monitor resolution (`WxH`) |
| `RD_PRIVACY_SCALE` | Matches physical | Virtual monitor HiDPI scale (e.g., `1`, `1.25`, `1.75`, `2`) |
| `RD_PRIVACY_VIRT_NAME` | `rdprivacy` | Virtual monitor name suffix (`Virtual-<name>`) |
| `RD_PRIVACY_PORT` | `5910` | Local port passed to `krfb-virtualmonitor` |
| `RD_PRIVACY_VNC_PASSWORD` | Ephemeral random | VNC password passed to `krfb-virtualmonitor` (leave unset for random) |
| `RD_PRIVACY_RESTART_PLASMA` | `1` on ON/teardown, `0` on soft-off | Restart `plasmashell` after remapping desktop icons (`0` disables restart) |
| `RD_PRIVACY_NOTIFY` | `1` | Enable desktop notifications (`0` silences) |
| `RD_PRIVACY_LANG` | `auto` | Notification/hint language: `auto` / `zh` / `en` |

---

## Security Notes & Known Limitations

> [!WARNING]
> **About `krfb-virtualmonitor` and Port `5910`**:
> Although this tool only uses `krfb-virtualmonitor` to create a KWin virtual output, `krfb-virtualmonitor` still listens for VNC on `RD_PRIVACY_PORT` (default `5910/tcp`) and only accepts its password via the `--password` CLI flag (visible to local processes via `ps`).
> 1. By default, a fresh high-entropy random password is generated per session.
> 2. Ensure your host firewall (`ufw` / `firewalld` / `nftables`) **blocks inbound `5910/tcp`** from untrusted networks.

- **Lock Screen**: Enabling privacy before locking works, but KDE global shortcuts typically do not fire while the screen is locked. If the local screen stays dark upon return, unlock remotely and soft-off, or run `rd-privacy-rescue` from a TTY.
- **Multi-Monitor Setups**: Currently manages a single physical output. Set `RD_PRIVACY_PHYSICAL` in your config to target a specific display.
- **Frozen Stream on Initial Activation**: If RustDesk was already connected before the virtual monitor was created, reconnect once so xdg-desktop-portal switches to the virtual output.

---

## Troubleshooting & Emergency Rescue

### Local Screen Stuck Blank?

1. Switch to a TTY with `Ctrl+Alt+F3` and log in (or connect via SSH).
2. Run:
   ```bash
   rd-privacy-rescue
   ```
3. Switch back to your graphical session (`Ctrl+Alt+F1` or `Ctrl+Alt+F2`).

### Diagnostics

- Virtual monitor log: `~/.config/rd-privacy/virtualmonitor.log`
- Detailed state report: `rd-privacy-status`
- Missing desktop icons remotely: run `rd-privacy-on` again while active to re-pin icons to `screen 0`, or reconnect RustDesk.

---

## Uninstall

```bash
cd rustdesk-kde-privacy

# Safely restores physical display if active, then removes scripts and .desktop files
./uninstall.sh

# Also delete ~/.config/rd-privacy config and state files
./uninstall.sh --purge-config
```

---

## Development & Testing

Run the self-contained mock test suite (does not touch your real displays):

```bash
./tests/test_rd_privacy.sh
```

---

## License

Licensed under the [MIT License](LICENSE).
