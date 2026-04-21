# Battery charge limiter for Apple Silicon MacBooks

This repository contains a local-first battery charge limiter for Apple Silicon MacBooks.
It includes the CLI utility in `battery.sh` and a Swift menu bar app under `app/`.
The old Electron GUI, auto-update flow, telemetry, and other runtime network access have been
removed on purpose.

## Requirements

- Apple Silicon MacBook
- macOS with `sudo` access

## Runtime behavior

- The shipped GUI is a local-only Swift menu bar app
- No telemetry is sent
- No auto-update checks are performed
- Installation uses the local repository checkout instead of downloading remote files
- The menu bar app only uses bundled local files when it installs or updates the CLI

## Installation

Clone or copy this repository onto the target Mac, then run:

```bash
bash setup.sh
```

`setup.sh` installs:

- `battery.sh` as `/usr/local/co.palokaj.battery/battery`
- `dist/smc` as `/usr/local/co.palokaj.battery/smc`
- a `/usr/local/bin/battery` symlink for convenience
- the current charging-related SMC values into `~/.battery/smc.original` so they can be restored later

## Usage

Common commands:

```bash
# Keep the battery at 80%
battery maintain 80

# Keep the battery within a resting range
battery maintain 70-80

# If the battery is already above the target while plugged in, actively discharge to the upper bound first
battery maintain 70-80 --force-discharge

# Stop maintaining and return to normal charging
battery maintain stop

# Turn charging on or off manually
battery charging on
battery charging off

# Force adapter power off until the battery drops to a target
battery discharge 80

# Restore the saved original SMC state captured during setup
battery reset

# Show current status
battery status
```

For the full command list:

```bash
battery help
```

## Swift Menu Bar App

The repository also includes a Swift/AppKit menu bar app that mirrors the old app's local
battery-limiter behavior without automatic network requests.

Build and launch it from the repository root with:

```bash
swift run BatteryApp
```

On first launch, the app checks the locally installed CLI and, when needed, reinstalls it from
the bundled files in this repository checkout. It does not download updates or send analytics.

The current Swift app can:

- show the live battery state and current power source in the menu bar menu
- set a single limit or a maintenance range directly from presets or custom input
- pause maintenance without discarding the saved target, then resume it later
- uninstall directly from the menu
- react immediately to AC power attach and detach events by refreshing the UI and reapplying the limiter when needed

The app is intended for Apple Silicon MacBooks with an internal battery. On desktop Macs such as
Mac mini, it exits with an unsupported-device message instead of trying to parse battery state.

## Updating

This trimmed build does not perform in-place updates or any network downloads.
To update it, refresh the local repository checkout by your preferred method and rerun:

```bash
bash setup.sh
```

## Uninstall

```bash
battery uninstall
```

This restores the saved original SMC state when available, removes the installed CLI files,
and deletes local configuration. If the saved state cannot be restored, it falls back to
re-enabling charging and disabling forced discharging before uninstalling.
