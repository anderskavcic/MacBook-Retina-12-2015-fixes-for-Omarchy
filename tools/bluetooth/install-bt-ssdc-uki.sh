#!/bin/bash
# install-bt-ssdc-uki.sh — Enable Broadcom Bluetooth on MacBook8,1 on Omarchy 4 (Limine + UKI).
#
# Root cause: \_SB.PCI0.URT0 (PCI 00:15.5) declares two ACPI serdev slaves:
#   - URT0.SSDC (_CID "apple-uart-ssdc") -> Apple UART debug port (no Linux driver)
#   - URT0.BLTH (_HID "BCM2E7C")         -> Broadcom BCM4350C0 Bluetooth (hci_uart)
# Linux serdev allows only one slave per UART, claims SSDC first, and rejects
# BCM2E7C with -EBUSY, leaving no hci0 adapter.
#
# Fix: patch DSDT so Device (SSDC) returns _STA = Zero, bump the OEM Revision
# so CONFIG_ACPI_TABLE_UPGRADE accepts it, and bundle dsdt.aml into the early
# uncompressed CPIO of the Limine UKI via a mkinitcpio add_file_early hook.
#
# Inspired by thomas-shirley/macbook8.1-bt-ssdc-fix (adapted for mkinitcpio + Limine UKI).
#
# Usage:
#   sudo bash install-bt-ssdc-uki.sh            # install + rebuild UKI (limine-update)
#   sudo bash install-bt-ssdc-uki.sh --diagnose # check override & hci0 after reboot
#   sudo bash install-bt-ssdc-uki.sh --uninstall
set -euo pipefail

HOOK_PATH="/etc/initcpio/install/acpi_override"
AML_DIR="/etc/initcpio/acpi_override"
AML_PATH="$AML_DIR/dsdt.aml"
CONF_PATH="/etc/mkinitcpio.conf.d/macbook81_acpi_override.conf"
BACKUP_DIR="/var/lib/macbook81-bt-ssdc"

require_root() {
  [[ $EUID -eq 0 ]] || { echo "must be root: sudo bash $0 $*" >&2; exit 1; }
}

diagnose() {
  echo "=== Kernel taint bit 8 (256 = ACPI table overridden) ==="
  local t; t="$(cat /proc/sys/kernel/tainted 2>/dev/null || echo 0)"
  echo "tainted=$t (bit 8 set: $(( (t & 256) != 0 ? 1 : 0 )))"

  echo "=== Early ACPI table upgrade log ==="
  dmesg 2>/dev/null | grep -iE 'found in initrd|table upgrade|BCM2E7C|serial0' | head -20 || true

  echo "=== UART0 serdev slave ==="
  cat /sys/bus/serial/devices/serial0-0/firmware_node/path 2>/dev/null || echo "(no serial0-0)"
  cat /sys/bus/serial/devices/serial0-0/firmware_node/hid 2>/dev/null || true

  echo "=== Bluetooth ==="
  ls /sys/class/bluetooth 2>/dev/null || echo "(none)"
  rfkill list bluetooth 2>/dev/null || true
}

uninstall() {
  require_root "$@"
  rm -f "$AML_PATH" "$HOOK_PATH" "$CONF_PATH"
  rmdir "$AML_DIR" 2>/dev/null || true
  limine-update
  echo "Removed ACPI DSDT override and rebuilt UKI. Reboot to revert to firmware DSDT."
}

install_override() {
  require_root "$@"

  local model
  model="$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
  [[ "$model" == "MacBook8,1" ]] || { echo "Refusing: expected MacBook8,1, got '$model'" >&2; exit 1; }
  command -v limine-update >/dev/null || { echo "Refusing: limine-update not found" >&2; exit 1; }
  command -v iasl >/dev/null || { echo "Missing iasl. Install with: sudo pacman -S acpica" >&2; exit 1; }

  local work
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT

  cp /sys/firmware/acpi/tables/DSDT "$work/dsdt.dat"
  local -a ssdts=()
  local i=0 t
  for t in /sys/firmware/acpi/tables/SSDT*; do
    [[ -e "$t" ]] || continue
    cp "$t" "$work/ssdt_${i}.dat"
    ssdts+=("ssdt_${i}.dat")
    i=$((i + 1))
  done

  (
    cd "$work"
    if (( ${#ssdts[@]} > 0 )); then
      iasl -e "${ssdts[@]}" -d dsdt.dat >/dev/null 2>&1 || true
    else
      iasl -d dsdt.dat >/dev/null 2>&1 || true
    fi
  )
  [[ -f "$work/dsdt.dsl" ]] || { echo "iasl decompile failed" >&2; exit 1; }

  grep -q 'Device (SSDC)' "$work/dsdt.dsl" || { echo "Device (SSDC) not found in DSDT" >&2; exit 1; }
  awk '
    /Device \(SSDC\)/ { found=1 }
    found {
      print
      n = gsub(/\{/, "{"); o = gsub(/\}/, "}")
      depth += n - o
      if (n > 0) started = 1
      if (started && depth == 0) exit
    }
  ' "$work/dsdt.dsl" > "$work/ssdc.block"
  grep -iq 'apple-uart-ssdc' "$work/ssdc.block" || { echo "SSDC block does not mention apple-uart-ssdc" >&2; exit 1; }

  if grep -qE 'Method \(_STA|Name \(_STA' "$work/ssdc.block"; then
    awk '
      !done && /Device \(SSDC\)/ { in_ssdc = 1 }
      in_ssdc && !done && /Method \(_STA|Name \(_STA/ { in_sta = 1 }
      {
        if (in_sta && !done && sta_open == 1 && $0 ~ /Return \(/) {
          sub(/Return \([^)]*\)/, "Return (Zero)  /* disabled for MacBook8,1 BT serdev */")
          done = 1
        }
        print
        n = gsub(/\{/, "{"); o = gsub(/\}/, "}")
        if (in_sta) { sta_depth += n - o; if (n > 0) sta_open = 1; if (sta_open && sta_depth == 0) in_sta = 0 }
        if (in_ssdc) { ssdc_depth += n - o; if (n > 0) ssdc_seen = 1; if (ssdc_seen && ssdc_depth == 0) in_ssdc = 0 }
      }
    ' "$work/dsdt.dsl" > "$work/dsdt.patched.dsl"
  else
    awk '
      !injected && /Device \(SSDC\)/ { insscd = 1 }
      { print }
      insscd && !injected && /\{/ {
        print "                Method (_STA, 0, NotSerialized)"
        print "                {"
        print "                    Return (Zero)  /* disabled for MacBook8,1 BT serdev */"
        print "                }"
        injected = 1; insscd = 0
      }
    ' "$work/dsdt.dsl" > "$work/dsdt.patched.dsl"
  fi

  grep -q 'disabled for MacBook8,1 BT serdev' "$work/dsdt.patched.dsl" || { echo "Patch failed" >&2; exit 1; }

  local oldrev newrev
  oldrev="$(grep -m1 'DefinitionBlock' "$work/dsdt.patched.dsl" | grep -oE '0x[0-9A-Fa-f]+[[:space:]]*\)' | grep -oE '0x[0-9A-Fa-f]+')"
  [[ -n "$oldrev" ]] || { echo "Could not parse OEM Revision" >&2; exit 1; }
  newrev="$(printf '0x%08X' "$(( oldrev + 1 ))")"
  sed -i -E "s/(DefinitionBlock[^)]*,[[:space:]]*)0x[0-9A-Fa-f]+([[:space:]]*\))/\1${newrev}\2/" "$work/dsdt.patched.dsl"
  echo "OEM Revision bumped: $oldrev -> $newrev"

  ( cd "$work" && (iasl dsdt.patched.dsl >/dev/null 2>&1 || iasl -f dsdt.patched.dsl >/dev/null 2>&1 || true) )
  [[ -s "$work/dsdt.patched.aml" ]] || { echo "iasl compile failed" >&2; exit 1; }

  install -d -m 0755 "$AML_DIR" "$BACKUP_DIR"
  install -m 0644 "$work/dsdt.patched.aml" "$AML_PATH"
  install -m 0644 "$work/dsdt.patched.dsl" "$BACKUP_DIR/dsdt.dsl"
  install -m 0644 "$work/dsdt.dat" "$BACKUP_DIR/dsdt.orig.dat"

  install -Dm644 /dev/stdin "$HOOK_PATH" <<'EOF'
#!/usr/bin/env bash
# Bundles /etc/initcpio/acpi_override/*.aml into the uncompressed early CPIO
# (/kernel/firmware/acpi/) so CONFIG_ACPI_TABLE_UPGRADE applies them at boot,
# including inside Limine Unified Kernel Images (UKIs).

build() {
    local f
    for f in /etc/initcpio/acpi_override/*.aml; do
        [[ -f "$f" ]] || continue
        add_file_early "$f" "/kernel/firmware/acpi/$(basename "$f")" 644
    done
}

help() {
    cat <<HELPEOF
Adds custom ACPI AML tables from /etc/initcpio/acpi_override/ to the early
uncompressed initramfs (/kernel/firmware/acpi/) for ACPI table upgrades.
HELPEOF
}
EOF

  install -Dm644 /dev/stdin "$CONF_PATH" <<'EOF'
# MacBook8,1 Bluetooth fix: bundle /etc/initcpio/acpi_override/dsdt.aml into early CPIO.
HOOKS+=(acpi_override)
EOF

  limine-update
  echo "Done. Reboot to activate Bluetooth (hci0), then run: sudo bash $0 --diagnose"
}

case "${1:-}" in
  --diagnose|-d)  diagnose ;;
  --uninstall|-u) uninstall "$@" ;;
  "")             install_override "$@" ;;
  *)              echo "Usage: $0 [--diagnose|--uninstall]" >&2; exit 1 ;;
esac
