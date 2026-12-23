#!/bin/bash
#
# Benchmark Broadcom BCM4350 (wlp1s0 on MacBook8,1) ping latency with Wi-Fi
# power_save OFF vs ON. Restores power_save OFF at the end unless --keep is passed.

set -euo pipefail

iface="${WIFI_IFACE:-wlp1s0}"
target="${PING_TARGET:-1.1.1.1}"
keep=false
[[ ${1:-} == "--keep" ]] && keep=true

echo "==> Testing $iface with power_save OFF (baseline)..."
sudo iw dev "$iface" set power_save off
iw dev "$iface" get power_save
ping -c 8 -i 0.5 "$target" | tail -n 2

echo
echo "==> Testing $iface with power_save ON..."
sudo iw dev "$iface" set power_save on
iw dev "$iface" get power_save
ping -c 8 -i 0.5 "$target" | tail -n 2

if ! $keep; then
  sudo iw dev "$iface" set power_save off
  echo
  echo "Restored $iface power_save OFF (rerun with --keep to leave it ON)."
fi
