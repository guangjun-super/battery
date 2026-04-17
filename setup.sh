#!/bin/bash

#
# ‼️ SECURITY NOTES FOR MAINTAINERS:
#
# This app uses a visudo configuration that allows a background script running as
# an unprivileged user to execute battery management commands without requiring a
# user password. This requires careful installation and design to avoid potential
# privilege-escalation vulnerabilities.
#
# Rule of thumb:
# - Unprivileged users must not be able to modify, replace, or inject any code
#   that can be executed with root privileges.
#
# For this reason:
# - All battery-related binaries and scripts that can be executed via sudo,
#   including those that prompt for a user password, must be owned by root.
# - They must not be writable by group or others.
# - Their parent directories must also be owned by root and not be writable by
#   unprivileged users, to prevent the replacement of executables.
#

# Reset PATH to minimal safe defaults
PATH=/usr/bin:/bin:/usr/sbin:/sbin

# User welcome message
echo -e "\n####################################################################"
echo '# 👋 Welcome, this is the setup script for the battery CLI tool.'
echo -e "# Note: this script may ask for your password."
echo -e "####################################################################\n\n"

# Determine unprivileged user name
if [[ -n "$1" ]]; then
	calling_user="$1"
else
	if [[ -n "$SUDO_USER" ]]; then
		calling_user=$SUDO_USER
	else
		calling_user=$USER
	fi
fi
if [[ "$calling_user" == "root" ]]; then
	echo "❌ Failed to determine unprivileged username"
	exit 1
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
source_battery="$script_dir/battery.sh"
source_smc="$script_dir/dist/smc"

if [[ ! -f "$source_battery" ]]; then
	echo "❌ Missing $source_battery"
	exit 1
fi

if [[ ! -f "$source_smc" ]]; then
	echo "❌ Missing $source_smc"
	exit 1
fi

# Set variables
binfolder=/usr/local/co.palokaj.battery
configfolder=/Users/$calling_user/.battery
logfile=$configfolder/battery.log
path_configfile=/etc/paths.d/50-battery

# Ask for sudo once, in most systems this will cache the permissions for a bit
sudo echo "🔋 Starting battery installation"
echo "[  1 ] Superuser permissions acquired."

# Cleanup after versions 1_3_2 and below
sudo rm -f /usr/local/bin/battery
sudo rm -f /usr/local/bin/smc

echo "[  2 ] Using local repository checkout at $script_dir"

echo "[  3 ] Make sure $binfolder is recreated and owned by root"
sudo rm -rf "$binfolder" # start with an empty $binfolder and ensure there is no symlink or file at the path
sudo install -d -m 755 -o root -g wheel "$binfolder"

echo "[  4 ] Install prebuilt smc binary into $binfolder"
sudo install -m 755 -o root -g wheel "$source_smc" "$binfolder/smc"

echo "[  5 ] Install battery script into $binfolder"
sudo install -m 755 -o root -g wheel "$source_battery" "$binfolder/battery"

echo "[  6 ] Link the battery command into /usr/local/bin"
sudo mkdir -p /usr/local/bin
sudo ln -sf "$binfolder/battery" /usr/local/bin/battery
sudo chown -h root:wheel /usr/local/bin/battery

echo "[  7 ] Remove legacy PATH entries and unused smc symlinks"
sudo rm -f "$path_configfile"
sudo rm -f /usr/local/bin/smc

echo "[  8 ] Set ownership and permissions for $configfolder"
mkdir -p $configfolder
sudo chown -hRP $calling_user $configfolder
sudo chmod -h 755 $configfolder

touch $logfile
sudo chown -h $calling_user $logfile
sudo chmod -h 644 $logfile

echo "[  9 ] Setup visudo configuration"
sudo $binfolder/battery visudo

echo "[ 10 ] Save the original SMC state for future restore"
sudo -u "$calling_user" env HOME="/Users/$calling_user" "$binfolder/battery" save_original_smc_state

echo -e "\n🎉 Battery tool installed. Type \"battery help\" for instructions.\n"

exit 0
