#!/bin/sh
# Usage: sh uninstall.sh   (no sudo)
[ "$(id -u)" != 0 ] || { echo "Run without sudo."; exit 1; }
launchctl bootout "gui/$(id -u)/local.ax210portsleep" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/local.ax210portsleep.plist" "$HOME/Library/Logs/AX210PortSleep.log"
rm -rf "$HOME/Applications/AX210PortSleep.app"
tccutil reset BluetoothAlways local.ax210portsleep >/dev/null 2>&1
echo "Uninstalled."
