# Swift Menu Bar App

This directory contains the local-only Swift replacement for the old Electron tray app.

## Goals

- Match the original menu bar workflow as closely as possible
- Keep all installation and update behavior local to this repository checkout
- Avoid telemetry, auto-update checks, and other automatic network traffic

## Run

From the repository root:

```bash
swift run BatteryApp
```

## What it does

- Shows the battery limiter state in the macOS menu bar
- Shows the current battery status, saved limiter target, and power source
- Lets you set a single target or a maintenance range from menu presets
- Accepts custom targets like `80`, `70-80`, or `11.4V ±0.3V`
- Lets you pause maintenance and resume it later without losing the saved target
- Reapplies the limiter immediately when power-source changes are detected
- Lets you uninstall directly from the menu
- Persists the force-discharge preference locally in `UserDefaults`
- Reuses the current repository's `battery.sh`, `setup.sh`, `dist/smc`, and icon assets at build time
- Installs or refreshes the CLI from bundled local files instead of downloading anything
