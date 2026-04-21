# Battery charge limiter for Apple Silicon MacBooks

This repository now contains a CLI-only battery charge limiter for Apple Silicon MacBooks.
The Electron GUI, auto-update flow, telemetry, and other runtime network access have been
removed on purpose. The remaining feature set focuses on local battery charging control only.

## Requirements

- Apple Silicon MacBook
- macOS with `sudo` access

## Runtime behavior

- No GUI is included
- No telemetry is sent
- No auto-update checks are performed
- Installation uses the local repository checkout instead of downloading remote files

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
