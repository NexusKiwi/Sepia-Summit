#!/usr/bin/env bash
# Installs the Sepia hardware panel (a Plasma desktop widget) and puts it at the top right of the
# rightmost monitor, 36 px from the edges. Replaces the old conky panel if it's there (its files go
# to a backup folder). Safe to re-run: a panel that's already on the desktop is left where it is.
# Usage: apply-hardware.sh <kit folder>
set -euo pipefail
KIT="${1:?usage: apply-hardware.sh <kit folder>}"
c() { printf '\033[38;2;196;160;116m%s\033[0m\n' "$*"; }
QDBUS="$(command -v qdbus6 || command -v qdbus || command -v qdbus-qt6 || true)"
APPLETS="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
ID=com.nexuskiwi.sepiahardware
WIDGET="$HOME/.local/share/plasma/plasmoids/$ID"

# 1. the widget package (a symlink means a development checkout: leave it alone)
if [ ! -L "$WIDGET" ]; then
  rm -rf "$WIDGET"; mkdir -p "$(dirname "$WIDGET")"
  cp -r "$KIT/plasma/hardware/$ID" "$WIDGET"
fi

# 2. retire the conky panel from earlier versions
OLD="$HOME/.config/conky/sepia"
if [ -e "$HOME/.config/autostart/conky-sepia.desktop" ] || [ -d "$OLD" ] || [ -e "$HOME/.local/bin/sepia-conky" ]; then
  pkill -f 'start-panel.sh' 2>/dev/null || true          # the script that kept conky running
  pkill -f "conky -c $OLD/sepia.conf" 2>/dev/null || true
  BACKUP="$HOME/.local/share/sepia-summit/backups/conky-$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$BACKUP"
  for f in "$HOME/.config/autostart/conky-sepia.desktop" "$OLD" "$HOME/.local/bin/sepia-conky"; do
    [ -e "$f" ] && mv "$f" "$BACKUP/"
  done
  rmdir "$HOME/.config/conky" 2>/dev/null || true
  rm -f "${XDG_CACHE_HOME:-$HOME/.cache}/sepia-summit/glass.qml"   # the wallpaper's glass behind conky
  c "Replaced the conky panel with the hardware widget (old files saved to $BACKUP)"
fi

[ -n "$QDBUS" ] || { c "qdbus not found: add the Sepia Hardware widget to the desktop by hand."; exit 0; }
restart_shell() {
  systemctl --user reset-failed plasma-plasmashell 2>/dev/null || true
  systemctl --user restart plasma-plasmashell
  for _ in $(seq 1 30); do
    "$QDBUS" org.kde.plasmashell /PlasmaShell org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1 && break
    sleep 0.5
  done
  sleep 3
}

# 3. place it, unless it's already on a desktop. Plasma doesn't always keep the position a script
# asks for, so add it anywhere, then write its geometry with Plasma stopped.
if grep -q "^plugin=$ID\$" "$APPLETS" 2>/dev/null; then
  restart_shell   # load the new version of the widget
  exit 0
fi
out="$("$QDBUS" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript '
var best = null, bx = -1;
desktops().forEach(function (d) { var g = screenGeometry(d.screen); if (d.screen >= 0 && g.x > bx) { bx = g.x; best = d; } });
if (best) {
  var g = screenGeometry(best.screen);
  var w = best.addWidget("com.nexuskiwi.sepiahardware", g.width - 448, 32, 416, 640);
  print(best.id + " " + w.id + " " + g.width + " " + g.height);
}' 2>/dev/null || true)"
read -r cont applet sw sh <<< "$out"
if [ -z "${applet:-}" ]; then
  c "Couldn't add the hardware panel automatically: right-click the desktop > Add Widgets > Sepia Hardware."
  exit 0
fi
sleep 12   # let Plasma save the new widget before stopping it
systemctl --user stop plasma-plasmashell
# 416 wide at 32 px from the right and top: the card inside sits 4 px in, so 36 px from the edges.
# Short on purpose: Plasma grows it to fit the card, but moves it away if it would overlap a widget.
geom="Applet-$applet:$((sw - 448)),32,416,640,0;"
for key in "ItemGeometries-${sw}x${sh}" ItemGeometriesHorizontal; do
  cur="$(kreadconfig6 --file "$APPLETS" --group Containments --group "$cont" --key "$key" 2>/dev/null || true)"
  cur="$(printf '%s' "$cur" | sed -E "s/Applet-$applet:[^;]*;//")"
  kwriteconfig6 --file "$APPLETS" --group Containments --group "$cont" --key "$key" "$cur$geom"
done
restart_shell
c "Hardware panel added to the right-hand monitor."
