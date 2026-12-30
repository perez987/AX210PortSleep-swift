#!/bin/sh
# Usage: sh install.sh <hub> [vid:pid] [ports]     Example: sh install.sh 20-11
# No sudo. Without [ports] it turns off ALL ports of the hub: nothing else may be connected to it.
set -eu
[ "$(id -u)" != 0 ] || { echo "Run without sudo."; exit 1; }
HUB="${1:?missing hub, for example 20-11 (shown by: uhubctl -f)}"
DEV="${2:-8087:0032}"
PORTS="${3:-}"
case "$HUB" in *[!0-9.-]*) echo "Invalid hub"; exit 1;; esac
case "$DEV" in *[!0-9a-fA-F:]*) echo "Invalid vid:pid"; exit 1;; esac
case "$PORTS" in *[!0-9,-]*) echo "Invalid ports"; exit 1;; esac
if [ -e /Library/LaunchDaemons/local.ax210portsleep.plist ] || [ -e /Library/LaunchDaemons/local.btportsleep.plist ]; then
  echo "Another service that cuts the port while Bluetooth is on is already installed."
  echo "Remove it first: BTPortSleep, or an early AX210PortSleep (/Library/LaunchDaemons/local.*portsleep.plist)"; exit 1
fi
TOOL=""
for t in /opt/local/sbin/uhubctl /opt/homebrew/bin/uhubctl /usr/local/bin/uhubctl /usr/local/sbin/uhubctl; do
  [ -x "$t" ] && TOOL="$t" && break
done
[ -n "$TOOL" ] || { echo "uhubctl not found: sudo port install uhubctl"; exit 1; }
"$TOOL" -f -e -l "$HUB" | grep -qi "\[$DEV" || { echo "Hub $HUB has no $DEV connected. Check: $TOOL -f"; exit 1; }
DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/AX210PortSleep.app"
PLIST="$HOME/Library/LaunchAgents/local.ax210portsleep.plist"
LOG="$HOME/Library/Logs/AX210PortSleep.log"
JOB="gui/$(id -u)/local.ax210portsleep"
launchctl bootout "$JOB" 2>/dev/null || true
mkdir -p "$APP/Contents/MacOS" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cp "$DIR/Info.plist" "$APP/Contents/Info.plist"
clang -Wall -O2 -fobjc-arc "$DIR/ax210portsleep.m" -framework Foundation -framework IOKit \
  -framework IOBluetooth -framework CoreBluetooth -o "$APP/Contents/MacOS/ax210portsleep"
codesign -f -s - "$APP" 2>/dev/null
P=""
[ -z "$PORTS" ] || P="<string>$PORTS</string>"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>local.ax210portsleep</string>
  <key>ProgramArguments</key><array>
    <string>$APP/Contents/MacOS/ax210portsleep</string><string>$TOOL</string><string>$HUB</string><string>$DEV</string>$P
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
PL
plutil -lint -s "$PLIST"
: > "$LOG"
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Installed. If macOS asks for Bluetooth permission for AX210PortSleep, click Allow."
i=0
until grep -q "Bluetooth permission granted" "$LOG"; do
  i=$((i+1)); [ $i -lt 90 ] || { echo "No permission yet. See System Settings > Privacy & Security > Bluetooth."; exit 1; }
  sleep 1
done
echo "Permission granted. Self-test: Bluetooth turns off and on (the port is not touched)..."
launchctl kill SIGUSR1 "$JOB"
i=0
until grep -q "self-test" "$LOG"; do i=$((i+1)); [ $i -lt 30 ] || break; sleep 1; done
cat "$LOG"
