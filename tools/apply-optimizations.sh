#!/bin/bash
#
# Apply MacBook8,1 snappiness & battery optimizations on Omarchy 4.6.2+:
#   1. Switch zram0 compression from zstd to lower-latency lzo-rle (next reboot)
#   2. Make FaceTime HD camera (facetimehd at 0000:02:00.0) on-demand + PCI D3 sleep
#   3. Auto-enable BCM4350 Wi-Fi (wlp1s0) power_save on battery (and off on AC)
#   4. Disable unused CUPS and Avahi services (leaves Tailscale & 1Password untouched)
#   5. Disable AT-SPI accessibility bridge for next login (~/.config/uwsm/env.d/)

set -euo pipefail

model="$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
if [[ "$model" != "MacBook8,1" ]]; then
  echo "Refusing to run: expected MacBook8,1, got '${model:-unknown}'" >&2
  exit 1
fi

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> Installing lzo-rle zram override..."
sudo install -Dm644 "$repo_dir/conf/96-macbook81-zram.conf" \
  /etc/systemd/zram-generator.conf.d/96-macbook81-zram.conf

echo "==> Installing on-demand FaceTime HD camera config, D3 power rule & helper..."
sudo install -Dm644 "$repo_dir/conf/macbook81-facetimehd-ondemand.conf" \
  /etc/modprobe.d/macbook81-facetimehd-ondemand.conf
sudo install -Dm644 "$repo_dir/conf/99-zz-macbook81-camera-pm.rules" \
  /etc/udev/rules.d/99-zz-macbook81-camera-pm.rules
sudo install -Dm755 "$repo_dir/tools/macbook81-camera" \
  /usr/local/bin/macbook81-camera
/usr/local/bin/macbook81-camera off

echo "==> Installing battery-only Broadcom Wi-Fi power_save rule & dispatcher..."
sudo install -Dm755 "$repo_dir/tools/macbook81-wifi-powersave" \
  /usr/local/bin/macbook81-wifi-powersave
sudo install -Dm644 "$repo_dir/conf/99-zz-macbook81-wifi-powersave.rules" \
  /etc/udev/rules.d/99-zz-macbook81-wifi-powersave.rules
sudo install -Dm755 "$repo_dir/conf/99-zz-macbook81-wifi-powersave-nm" \
  /etc/NetworkManager/dispatcher.d/99-zz-macbook81-wifi-powersave
sudo udevadm control --reload-rules
sudo /usr/local/bin/macbook81-wifi-powersave

echo "==> Disabling unused CUPS and Avahi services..."
sudo systemctl disable --now cups.socket cups.service avahi-daemon.socket avahi-daemon.service 2>/dev/null || true

echo "==> Disabling AT-SPI accessibility bridge for next login..."
mkdir -p "$HOME/.config/uwsm/env.d"
printf 'export NO_AT_BRIDGE=1\n' >"$HOME/.config/uwsm/env.d/20-macbook81-perf"
chmod 0644 "$HOME/.config/uwsm/env.d/20-macbook81-perf"

echo
echo "Done! Summary:"
/usr/local/bin/macbook81-camera status
iw dev wlp1s0 get power_save 2>/dev/null || true
echo "Note: lzo-rle zram and NO_AT_BRIDGE=1 take effect on next reboot/login."
