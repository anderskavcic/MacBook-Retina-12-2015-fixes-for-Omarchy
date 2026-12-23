# Hibernation on MacBook8,1 (MacBook Retina 12-inch, Early 2015 / A1534) — Omarchy 4.6.2

**Status: ✅ Fixed & verified (2026-12-23 on Omarchy 4.6.2, kernel `7.3.10-6-omarchy`, limine + UKI, LUKS root, btrfs, 8 GB RAM).**

## Root Cause & Fix

Earlier rounds (2026-09 through 2026-12-07) proved that freezing, device suspend, and writing +
reading back the hibernation image (`test_resume`) all worked, while **resuming from a real boot
after LUKS unlock** stayed black and reset the machine.

The culprit was **Broadcom Wi-Fi (`brcmfmac` + `brcmfmac_wcc`) remaining loaded when saving the
hibernation image** — the exact same failure Omarchy 4.6.2 fixed for `MacBookPro12,1` (and
verified on `MacBook9,1`, which carries the same BCM4350 `14e4:43a3` chip).

Omarchy 4.6.2 already ships `/usr/bin/omarchy-system-sleep-brcmfmac` and the matching drop-in
template, but upstream `fix-brcmfmac-hibernate.sh` currently gates installation to
`MacBookPro12,1`.

### Apply the fix

1. Ensure `omarchy-nvme-suspend-fix.service` is retargeted to the actual NVMe controller
   (`0000:03:00.0`) so Wi-Fi (`0000:01:00.0`) is no longer pinned to `d3cold_allowed=0` — see
   [`conf/omarchy-nvme-suspend-fix.service`](conf/omarchy-nvme-suspend-fix.service).
2. Install [`conf/omarchy-brcmfmac.conf`](conf/omarchy-brcmfmac.conf) into the three hibernating
   systemd units:

```sh
for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
  sudo install -Dm644 conf/omarchy-brcmfmac.conf \
    "/etc/systemd/system/$unit.service.d/omarchy-brcmfmac.conf"
done
sudo systemctl daemon-reload
```

3. **If you also enabled Bluetooth (`tools/bluetooth/install-bt-ssdc-uki.sh`):** install the S4
   `hci_uart` guard (`tools/bluetooth/macbook81-system-sleep-bt` + `conf/macbook81-bt.conf`) so
   `ttyS4` (`00:15.5`) shuts down cleanly before S4 and cannot latch `INTx+` on shared **IRQ 21**
   (knocking out `applespi` keyboard/touchpad on `00:15.4`) after resuming from hibernation.

- Keeps Omarchy's exact `omarchy-brcmfmac.conf` filename so a future upstream update overwrites it
  cleanly instead of running `omarchy-system-sleep-brcmfmac pre` twice.
- **No `zram` swapoff and no `ARPT` wakeup toggle were required:** full S4 (`platform` mode)
  powered off cleanly, stayed off, resumed into the desktop after LUKS unlock, reconnected Wi-Fi
  and Bluetooth (with `IRQ 21` calm), restored `zram0`, and recovered internal speakers via
  `mb81-resume-recover.service` (`stopped_pw=0`).
- Once verified on your machine, you can remove the earlier critical-battery workaround if you had
  installed it:
  ```sh
  sudo rm -f /etc/UPower/UPower.conf.d/90-macbook81-critical-poweroff.conf
  sudo systemctl restart upower
  ```

### Verify

```sh
# Confirm swapfile offset matches /etc/limine-entry-tool.d/resume.conf
sudo btrfs inspect-internal map-swapfile -r /swap/swapfile
grep resume_offset /etc/limine-entry-tool.d/resume.conf

# Test Wi-Fi unload/reload live
sudo /usr/bin/omarchy-system-sleep-brcmfmac pre && sudo /usr/bin/omarchy-system-sleep-brcmfmac post

# Full S4 hibernate test (save open work first)
systemctl hibernate

# After waking and unlocking LUKS:
journalctl -b -u systemd-hibernate -u omarchy-hibernate-swap --no-pager
```

### Rollback

```sh
for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
  sudo rm -f "/etc/systemd/system/$unit.service.d/omarchy-brcmfmac.conf"
done
sudo systemctl daemon-reload
```

---

## Historical Notes & Diagnostic Tooling

Kept below for reference if a future kernel regresses:

- **Omarchy 4.6.0+ `facetimehd` guard:** Omarchy installs `omarchy-facetimehd.conf` on the
  hibernating systemd units to unload/reload `facetimehd` (which deadlocks freeze). Any manual
  write to `/sys/power/state` bypasses systemd units and must unload both `facetimehd` and
  `brcmfmac` itself.
- **Earlier disproved hypotheses (2026-10 / 2026-12):**
  - `zram0` at priority 100 did **not** cause the hang; hibernation works cleanly with `zram0`
    active (`lzo-rle` or `zstd`).
  - `omarchy-nvme-suspend-fix.service` previously pinned Wi-Fi (`01:00.0`) to `d3cold_allowed=0`
    by mistake (confusing `MacBook8,1`'s PCI layout with `MacBook9,1`'s).
- **Critical-battery fallback (`conf/90-macbook81-critical-poweroff.conf`):** retained in `conf/`
  for anyone who intentionally disables hibernation and wants UPower to power off cleanly at
  critical battery.
- **Dry-run test tooling (`tools/hibernate/`):** `test-hibernate-pmtest.sh` (plus historical
  `10-macbook81.conf` / `macbook81-hibernate-{prepare,restore}`) remains available for kernel
  regression testing from a text console (`Ctrl+Alt+Fn+F2`). Note that `test-hibernate-pmtest.sh`
  writes `/sys/power/state` directly, so if reusing it on a future kernel, also call
  `/usr/bin/omarchy-system-sleep-brcmfmac pre|post`.
