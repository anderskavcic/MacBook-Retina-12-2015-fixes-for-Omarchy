#!/bin/bash
#
# Install (or uninstall) the FaceTime HD Camera top-bar toggle plugin for
# Omarchy 4.6.2+. Auto-detects PCI device 14e4:1570 so it works identically on
# MacBook8,1 (02:00.0), MacBook9,1 (03:00.0), and other Intel Macs with the
# Broadcom 1570 camera.
#
# Usage:
#   ./tools/camera-plugin/install.sh            # install + place right of Clock
#   ./tools/camera-plugin/install.sh --uninstall
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
user_id="$(id -un)"
plugin_id="${user_id}.facetime-camera"
plugin_dir="$HOME/.config/omarchy/plugins/${plugin_id}"

if [[ "${1:-}" == "--uninstall" || "${1:-}" == "-u" ]]; then
  omarchy bar remove "$plugin_id" 2>/dev/null || true
  rm -rf "$plugin_dir"
  sudo rm -f /etc/systemd/system/facetimehd-camera-on.service \
             /etc/systemd/system/facetimehd-camera-off.service \
             /etc/polkit-1/rules.d/50-facetimehd-camera.rules \
             /usr/local/bin/facetimehd-camera
  sudo systemctl daemon-reload
  echo "Removed $plugin_id and backend services."
  exit 0
fi

echo "==> Installing universal facetimehd-camera backend + passwordless polkit rule..."
sudo install -Dm755 "$here/facetimehd-camera" /usr/local/bin/facetimehd-camera
sudo install -Dm644 "$here/facetimehd-camera-on.service" /etc/systemd/system/facetimehd-camera-on.service
sudo install -Dm644 "$here/facetimehd-camera-off.service" /etc/systemd/system/facetimehd-camera-off.service
sudo install -Dm644 "$here/50-facetimehd-camera.rules" /etc/polkit-1/rules.d/50-facetimehd-camera.rules
sudo systemctl daemon-reload

echo "==> Installing Omarchy bar plugin into $plugin_dir..."
mkdir -p "$plugin_dir/i18n"
sed "s/__USER__/${user_id}/g" "$here/plugin/manifest.json" >"$plugin_dir/manifest.json"
sed "s/__USER__/${user_id}/g" "$here/plugin/BarWidget.qml" >"$plugin_dir/BarWidget.qml"
install -m 0644 "$here/plugin/i18n/en.json" "$plugin_dir/i18n/en.json"

omarchy plugin validate "$plugin_dir"
omarchy bar put "$plugin_id" --section centerEnd --before omarchy.elsewhen 2>/dev/null \
  || omarchy bar put "$plugin_id" --section centerEnd
echo "Done! Click the camera icon right of the Clock to toggle FaceTime HD on/off."
