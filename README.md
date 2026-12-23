# Fixes for MacBook 12" Early 2015 (MacBook8,1 / A1534) on Omarchy 4.6.2

Hardware fixes, configuration drop-ins, and performance tuning for getting the
**12-inch Retina MacBook (Early 2015, `MacBook8,1`, Model A1534)** fully working on **Omarchy 4.6.2+**:
built-in keyboard & touchpad, suspend (`s2idle`), keyboard backlight, hibernation (S4),
Bluetooth (`hci0`), internal speakers (CS4208), NVMe suspend, and Broadwell-Y tuning.

## Target Hardware

| | |
|---|---|
| **Model** | **MacBook8,1** — MacBook (Retina, 12-inch, Early 2015, Model A1534) |
| **Board ID** | `Mac-BE0E8AC46FE800CC` |
| **CPU** | Intel Core M-5Y31 (Broadwell-Y), 2C/4T |
| **RAM / SSD** | 8 GB · Apple S1X NVMe 256 GB (`106b:2001`) at **`03:00.0`** |
| **GPU** | Intel HD Graphics 5300 (`8086:161e`) |
| **Topcase** | Apple SPI `APP000D` via Wildcat Point-LP GSPI (`8086:9ce6`) at **`00:15.4`** |
| **Bluetooth** | Broadcom BCM4350C0 (`BCM2E7C`) via UART0 (`8086:9ce3`) at **`00:15.5`** |
| **Wi-Fi** | Broadcom BCM4350 (`14e4:43a3`) at **`01:00.0`** |
| **Camera** | Broadcom 720p FaceTime HD (`14e4:1570`) at **`02:00.0`** |
| **Audio** | Intel Wildcat Point-LP HD Audio (`8086:9ca0`, SSID `8086:7270`) at **`00:1b.0`** · Cirrus Logic CS4208, SSID **`106b:6400`** |
| **Boot ROM** | `481.0.0.0.0` |
| **OS / Kernel** | First verified on **Omarchy 4.0.2** (`7.1.9`); re-verified on **Omarchy 4.6.2**, kernel **`7.3.10-6-omarchy`**, limine + UKI, LUKS + btrfs |

> **Not for `MacBook9,1` (Early 2016) or `MacBook10,1` (2017).** Despite sharing the 12-inch
> chassis, `MacBook8,1` (Broadwell-Y) differs in PCI layout, SPI controller, UART ACPI tables,
> and CS4208 audio codec SSID:
> - On `MacBook8,1`, `01:00.0` is **Wi-Fi** and `03:00.0` is the **NVMe SSD** (reversed vs `9,1`).
> - `MacBook8,1` requires `initcall_blacklist=dw_pci_driver_init` and `mem_sleep_default=s2idle`.
> - Audio codec SSID is **`106b:6400`** (not supported by `leifliddy/macbook12-audio-driver`).

## Status on Omarchy 4.6.2

| Subsystem | Status | Notes |
|---|---|---|
| FaceTime HD camera | 📦 Works out of the box | `facetimehd-dkms` + firmware + hibernate unload guard; optional on-demand top-bar toggle via [`omarchy-facetimehd-toggle`](https://github.com/anderskavcic/omarchy-facetimehd-toggle) |
| Wi-Fi (BCM4350) | 📦 Works out of the box | Ensure [`conf/brcmfmac.conf`](conf/brcmfmac.conf) (`feature_disable=0x82000`) is present on older upgraded installs; 2015 firmware lacks WPA3/SAE |
| **Built-in keyboard & touchpad** | ✅ **Fixed & verified** | [`conf/macbook81-spi-fix.conf`](conf/macbook81-spi-fix.conf) (`initcall_blacklist=dw_pci_driver_init`) |
| **Suspend (`s2idle`)** | ✅ **Fixed & verified** | [`conf/macbook81-spi-fix.conf`](conf/macbook81-spi-fix.conf) (`mem_sleep_default=s2idle`); wakes on built-in keyboard |
| **Keyboard backlight (sleep)** | ✅ **Fixed & verified** | [`conf/macbook81-kbd-backlight`](conf/macbook81-kbd-backlight) — verified across `s2idle` & S4 |
| **NVMe suspend (`03:00.0`)** | ✅ **Fixed & verified** | [`conf/omarchy-nvme-suspend-fix.service`](conf/omarchy-nvme-suspend-fix.service) — retargets Omarchy's unit from Wi-Fi (`01:00.0`) to NVMe (`03:00.0`) |
| **Hibernation (S4 `disk`)** | ✅ **Fixed & verified** | [`conf/omarchy-brcmfmac.conf`](conf/omarchy-brcmfmac.conf) — full S4 cycle verified; see [HIBERNATION-STATUS.md](HIBERNATION-STATUS.md) |
| **Bluetooth (`BCM2E7C` / `hci0`)** | ✅ **Fixed & verified** | [`tools/bluetooth/install-bt-ssdc-uki.sh`](tools/bluetooth/install-bt-ssdc-uki.sh) + [`conf/macbook81-bt.conf`](conf/macbook81-bt.conf) + [`conf/bluetooth-restart.conf`](conf/bluetooth-restart.conf) — early-CPIO DSDT override + S4 `hci_uart` IRQ 21 guard |
| **Internal speakers (CS4208 `106b:6400`)** | ✅ **Fixed & verified** | Arch/Omarchy DKMS port of `thomas-shirley/macbook8.1-speaker-driver` + PipeWire priority `1005` + cold-boot/resume recovery — verified with headphones, internal mic, BT A2DP, `s2idle`, and S4; see [AUDIO-INVESTIGATION.md](AUDIO-INVESTIGATION.md) |
| **Performance tuning** | ⚡ **Documented & applied** | AC `performance` / battery `balanced`, Hyprland compositing off, Broadwell H.264 video decode, `lzo-rle` zram |

---

## 1. Built-in Keyboard, Touchpad & Suspend (`s2idle`)

### Root Cause
- `applespi` binds to `spi-APP000D:00`, but the GSPI controller at `00:15.4` routes transfers
  through the DesignWare DMA engine at `00:15.0` (`dw_dmac_pci`, built into the kernel).
- Those DMA transfers never complete → every SPI message times out with `-110` → keyboard and
  touchpad are dead (including at the LUKS passphrase prompt).
- Blacklisting `dw_pci_driver_init` leaves no DMA channel so `pxa2xx_spi` falls back to PIO,
  which works. `mem_sleep_default=s2idle` makes suspend and built-in-keyboard wake reliable.

### The Fix

```sh
sudo install -m 0644 conf/macbook81-spi-fix.conf /etc/limine-entry-tool.d/macbook81-spi-fix.conf
sudo limine-update
sudo reboot
```

- Keep an external USB keyboard plugged in through the first reboot in case the drop-in fails to
  take.
- Omarchy's installer already writes `/etc/mkinitcpio.conf.d/macbook_spi_modules.conf`
  (`applespi spi_pxa2xx_platform spi_pxa2xx_pci`), giving you the keyboard at the LUKS prompt.
- An agent skill for applying this safely is in
  [`conf/skills/macbook81-spi-fix/SKILL.md`](conf/skills/macbook81-spi-fix/SKILL.md).

---

## 2. Keyboard Backlight (Suspend & Hibernate)

`applespi` registers `spi::kbd_backlight` without `LED_CORE_SUSPENDRESUME`, and
`applespi_suspend()` clears only Caps Lock. Under `s2idle`, the topcase stays powered and the
keyboard stays lit through suspend; under hibernate, brightness is not restored on wake.

Install [`conf/macbook81-kbd-backlight`](conf/macbook81-kbd-backlight) with mode `0755`, and
remove Omarchy's stock hibernate-only `keyboard-backlight` hook if present so the two do not
race in parallel:

```sh
sudo install -m 0755 conf/macbook81-kbd-backlight /usr/lib/systemd/system-sleep/macbook81-kbd-backlight
sudo rm -f /usr/lib/systemd/system-sleep/keyboard-backlight
```

- **No reboot needed.** Restores the pre-sleep brightness level (stays `0` if suspended at `0`)
  and uses a private root-only `/run/omarchy-sleep-kbd-backlight` runtime directory (`0700`) so
  `omarchy-brightness-keyboard` does not place its flock lockfile in shared `/tmp`.
- Writes a brightness value only; never unbinds `applespi`, so wake-on-built-in-keyboard stays intact.

---

## 3. NVMe Suspend Fix (`03:00.0` vs `01:00.0`)

Omarchy's installer enables `/etc/systemd/system/omarchy-nvme-suspend-fix.service` targeting
`0000\:01\:00.0`. On `MacBook8,1`, **`01:00.0` is the Broadcom Wi-Fi card**, while the **Apple
S1X NVMe SSD** is at **`03:00.0`** (and the escaped colons also emit a systemd warning on every
boot/reload).

Replace it with [`conf/omarchy-nvme-suspend-fix.service`](conf/omarchy-nvme-suspend-fix.service):

```sh
sudo install -m 0644 conf/omarchy-nvme-suspend-fix.service /etc/systemd/system/omarchy-nvme-suspend-fix.service
sudo systemctl daemon-reload
sudo systemctl restart omarchy-nvme-suspend-fix.service
# Restore Wi-Fi d3cold_allowed=1 immediately (also clean on next boot):
echo 1 | sudo tee /sys/bus/pci/devices/0000:01:00.0/d3cold_allowed >/dev/null
```

Verify:
```sh
cat /sys/bus/pci/devices/0000:01:00.0/d3cold_allowed   # 1 (Wi-Fi)
cat /sys/bus/pci/devices/0000:03:00.0/d3cold_allowed   # 0 (NVMe)
```

---

## 4. Hibernation (S4 `disk`)

Omarchy 4.6.2 sets up the hibernation swapfile, Limine `resume=` / `resume_offset=`, initramfs
`resume` hook, and the `facetimehd` hibernate guard automatically — **and** ships
`/usr/bin/omarchy-system-sleep-brcmfmac` to unload Broadcom Wi-Fi (`brcmfmac` + `brcmfmac_wcc`)
before hibernating, because restoring an image saved with `brcmfmac` loaded crashes/resets after
LUKS unlock. Upstream currently gates that drop-in to `MacBookPro12,1`.

Installing [`conf/omarchy-brcmfmac.conf`](conf/omarchy-brcmfmac.conf) fixes full S4 hibernation on
`MacBook8,1` as well:

```sh
for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
  sudo install -Dm644 conf/omarchy-brcmfmac.conf \
    "/etc/systemd/system/$unit.service.d/omarchy-brcmfmac.conf"
done
sudo systemctl daemon-reload
```

- Keep the exact `omarchy-brcmfmac.conf` filename so a future Omarchy update overwrites it
  cleanly instead of running `omarchy-system-sleep-brcmfmac pre` twice.
- If you previously installed [`conf/90-macbook81-critical-poweroff.conf`](conf/90-macbook81-critical-poweroff.conf)
  as a critical-battery safeguard, you can remove it once you have verified a clean `systemctl hibernate`
  cycle on your machine (`sudo rm -f /etc/UPower/UPower.conf.d/90-macbook81-critical-poweroff.conf && sudo systemctl restart upower`).
- Full history, earlier findings, and dry-run test ladder: **[HIBERNATION-STATUS.md](HIBERNATION-STATUS.md)**.

---

## 5. Bluetooth (`BCM2E7C` / `hci0`)

### Root Cause
On `MacBook8,1`, UART0 (`\_SB.PCI0.URT0`, PCI `00:15.5`) declares **two** ACPI serdev slaves:
`URT0.SSDC` (`apple-uart-ssdc`, an Apple debug port with no Linux driver) and `URT0.BLTH`
(`BCM2E7C`, the real Broadcom Bluetooth chip). Linux `serdev` permits only one slave per UART,
claims `SSDC` first, and rejects `BCM2E7C` with `-EBUSY` — leaving no `hci0` adapter at all.

Mainline `hci_uart` already supports `BCM2E7C` and Apple EFI pre-loads the `BCM4350C0` firmware
(`build 1523`), so no out-of-tree Bluetooth kernel driver is needed — only disabling `SSDC` in
ACPI.

### The Fix (Limine + UKI)

[`tools/bluetooth/install-bt-ssdc-uki.sh`](tools/bluetooth/install-bt-ssdc-uki.sh) dumps the live
DSDT + SSDTs, patches `Device (SSDC)` `_STA` → `Return (Zero)`, bumps the OEM Revision, compiles
`dsdt.aml`, and installs a `mkinitcpio` `add_file_early` hook (`/etc/initcpio/install/acpi_override`)
so `dsdt.aml` is bundled into the uncompressed early CPIO of every Limine UKI automatically:

```sh
sudo pacman -S --needed acpica
sudo bash tools/bluetooth/install-bt-ssdc-uki.sh
sudo install -Dm755 tools/bluetooth/macbook81-system-sleep-bt /usr/local/bin/macbook81-system-sleep-bt
for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
  sudo install -Dm644 conf/macbook81-bt.conf "/etc/systemd/system/$unit.service.d/macbook81-bt.conf"
done
sudo install -Dm644 conf/bluetooth-restart.conf /etc/systemd/system/bluetooth.service.d/restart-on-failure.conf
sudo systemctl daemon-reload
sudo reboot
```

- **Shared IRQ 21 S4 guard (`macbook81-bt.conf` + `macbook81-system-sleep-bt`):** `00:15.5`
  (Bluetooth UART `ttyS4`) shares level-triggered **IRQ 21** with `00:15.4` (Apple SPI keyboard
  and touchpad). Across S4 hibernation, leaving `hci_uart` bound can leave `00:15.5`'s PCI
  `INTx+` asserted on wake, triggering `irq 21: nobody cared` and disabling IRQ 21 (which kills
  both Bluetooth and the built-in keyboard/touchpad). Unloading **only `hci_uart`** before S4
  (while keeping `8250_lpss` bound so ACPI `serdev` stays enumerated) prevents this cleanly.
- `conf/bluetooth-restart.conf` adds `Restart=on-failure` to `bluetooth.service` as an extra
  safety net.
- Verify after reboot: `sudo bash tools/bluetooth/install-bt-ssdc-uki.sh --diagnose` (expect
  taint bit 8 set, `serial0-0` → `\_SB_.PCI0.URT0.BLTH`, `hci0` listed in `/sys/class/bluetooth`
  and `rfkill list`).
- Rollback: `sudo bash tools/bluetooth/install-bt-ssdc-uki.sh --uninstall && sudo reboot`.

---

## 6. Internal Speakers (Cirrus Logic CS4208, SSID `106b:6400`)

Unlike `MacBook9,1` (`106b:6500`, handled by `leifliddy/macbook12-audio-driver`), `MacBook8,1`'s
CS4208 (`106b:6400`) drives four class-D speaker amps over a 4-channel TDM stream (`0x0a` → `0x1d`)
and latches a PLL clock fault (`coef 0x1f = 0x400`) on normal HDA controller reset or codec init.

Verified working on Omarchy 4.6.2 (`7.3.10-6-omarchy`) using
[`thomas-shirley/macbook8.1-speaker-driver`](https://github.com/thomas-shirley/macbook8.1-speaker-driver)
with Arch/Omarchy adaptations (persistent `/usr/src/macbook12-audio-0.1` DKMS tree, `curl` +
tarball cache instead of `wget`, `limine-update` instead of `update-initramfs`):

- **PipeWire priority polish:** move `priority.session = 1005` into `capture.props` of
  `~/.config/pipewire/pipewire.conf.d/51-macbook81-speaker.conf` so the priority ladder is
  `MacBook_Speaker_Raw (712)` < `Headphones (1000)` < **`MacBook Speaker EQ (1005)`** <
  **`Bluetooth A2DP (1010)`**, and clear `default.configured.audio.sink` (instead of pinning
  speakers) in `mb81-jack-switch` and `mb81-resume-recover`. That makes cold boots default to
  speakers while still auto-switching to Bluetooth whenever connected.
- **Non-disruptive recovery & debounced headphone switching:** [`tools/audio/mb81-resume-recover`](tools/audio/mb81-resume-recover)
  releases **only** `alsa_card.pci-0000_00_1b.0` (`pactl set-card-profile ... off`, `stopped_pw=0`)
  instead of stopping PipeWire, so browser playback and Bluetooth A2DP never drop during sleep
  resume or headphone unplug. [`tools/audio/mb81-jack-switch`](tools/audio/mb81-jack-switch)
  debounces unplugs (`0.3s`) and triggers [`tools/audio/mb81-audio-recover.service`](tools/audio/mb81-audio-recover.service)
  via [`tools/audio/50-mb81-audio-recover.rules`](tools/audio/50-mb81-audio-recover.rules) so
  internal speakers return automatically after unplugging 3.5mm headphones.
- **Muted EFI startup chime recovery:** if Apple's EFI startup chime is muted in NVRAM, install
  [`tools/audio/mb81-boot-recover`](tools/audio/mb81-boot-recover) and
  [`tools/audio/mb81-boot-recover.service`](tools/audio/mb81-boot-recover.service) so
  `efi_recover.py` runs once before login (`Before=display-manager.service`), making internal
  speakers play immediately on cold boot as well as after `s2idle` and S4 resume.
- **Internal microphone & headphones:** both verified working alongside speakers (including
  push-to-talk dictation).

Full architecture, Arch/Omarchy installation steps, and rollback: **[AUDIO-INVESTIGATION.md](AUDIO-INVESTIGATION.md)**.

---

## 7. Wi-Fi Notes

- Omarchy 4.6.2 sets `options brcmfmac feature_disable=0x82000` in `/etc/modprobe.d/brcmfmac.conf`
  so `wpa_supplicant` handles the WPA 4-way handshake in software. Older installs upgraded from
  Omarchy 4.0.x may be missing this file; install [`conf/brcmfmac.conf`](conf/brcmfmac.conf) if
  absent:
  ```sh
  sudo install -m 0644 conf/brcmfmac.conf /etc/modprobe.d/brcmfmac.conf
  ```
- **WPA3/SAE limitation:** the BCM4350's 2015 firmware (`7.35.180.133`) cannot associate with
  WPA3/SAE (and some WPA2/WPA3 transition APs fail with `CTRL-EVENT-ASSOC-REJECT ... status_code=16`
  before the 4-way handshake, presenting as a rejected password). If a router fails even with
  `feature_disable=0x82000`, set that SSID to **WPA2-Personal** (PMF disabled).

---

## 8. Performance & Battery Tuning (Core M-5Y31 + HD 5300 on 2304×1440)

The `MacBook8,1` is a fanless 4.5W dual-core Broadwell-Y (`Core M-5Y31`, 24-EU `HD Graphics 5300`,
8 GB RAM) driving a 2304×1440 Retina panel (integer scale `2`). These tweaks make everyday
browsing and window switching snappier while cutting idle battery draw.

### Quick setup (one script for system tweaks)

Run [`tools/apply-optimizations.sh`](tools/apply-optimizations.sh) to apply items 4–7 below in
one go (hard-gated to `MacBook8,1`, safe, reversible, and leaves Tailscale and 1Password
untouched):

```sh
./tools/apply-optimizations.sh
```

### What each tweak does

1. **Smarter CPU power profiles (native Omarchy):**
   `power-saver` (`EPP=power`) holds Core M clocks near ~500–700 MHz even when cool (`thermald`
   already manages heat safely):
   ```sh
   omarchy powerprofiles set ac performance
   omarchy powerprofiles set battery balanced
   ```

2. **Cut Hyprland per-window GPU compositing overhead:**
   In `~/.config/hypr/looknfeel.lua` (back up first, then `hyprctl reload && hyprctl configerrors`):
   ```lua
   hl.config({
     decoration = { rounding = 0 },
     animations = { enabled = false },
   })
   -- Disable Omarchy's 0.985/0.96 default-opacity alpha blend pass
   o.window(".*", { opacity = "1 1" })
   ```
   And in `~/.config/omarchy/shell.json`, raise `idle.screensaver` to `300` (matching `idle.lock`)
   to prevent the terminal screensaver animation from burning CPU while idle.

3. **Chrome Broadwell H.264 video + Memory Saver:**
   Omarchy already runs Chrome on native Wayland with `intel-media-driver` (`iHD`, supports
   Broadwell Gen8 H.264 decode). Keep the stock `~/.config/chrome-flags.conf` — **do not** add
   `--ignore-gpu-blocklist`, `--enable-gpu-rasterization`, or `--enable-zero-copy` (forcing
   Broadwell HD 5300 off Chromium's GPU blocklist triggers `i915` `rcs0` GPU hangs and periodic
   desktop freezes).
   - **YouTube / web video:** Intel HD 5300 hardware-decodes **H.264**, not VP9 or AV1. Install
     the **enhanced-h264ify** Chrome extension and block **AV1** + **VP9** (and optionally 60fps)
     so video stays on hardware H.264.
   - **Chrome Memory Saver:** Omarchy 4.6.2 enables Memory Saver (`Balanced`) via
     `/etc/opt/chrome/policies/managed/omarchy-low-memory.json` (`MemorySaverModeSavings: 1`).

4. **Faster compressed RAM swap (`lzo-rle` zram):**
   Omarchy's `95-omarchy-low-memory.conf` uses `zstd` on ≤16 GiB machines.
   [`conf/96-macbook81-zram.conf`](conf/96-macbook81-zram.conf) switches zram compression to
   **`lzo-rle`**, cutting swap CPU latency several-fold on the dual-core Broadwell-Y *(takes
   effect on next reboot)*.

5. **On-demand FaceTime HD camera + PCI D3 sleep (~0.8–1.5 W battery saved):**
   The `facetimehd` driver keeps the Broadcom 1570 ISP (`14e4:1570`, PCI **`0000:02:00.0`** on
   `MacBook8,1`) awake in `D0` continuously even when unused.
   - [`conf/macbook81-facetimehd-ondemand.conf`](conf/macbook81-facetimehd-ondemand.conf) prevents
     `facetimehd` from auto-loading at boot.
   - [`conf/99-zz-macbook81-camera-pm.rules`](conf/99-zz-macbook81-camera-pm.rules) sets
     `power/control=auto` on `14e4:1570` so it can sleep when unloaded.
   - [`tools/macbook81-camera`](tools/macbook81-camera) toggles the camera on demand (verifies
     PCI ID `14e4:1570` at `02:00.0` before touching power control):
     ```sh
     macbook81-camera on       # load camera before a video call
     macbook81-camera off      # unload and allow camera PCI sleep
     macbook81-camera status   # check loaded state and PCI power state
     ```
   - **Optional top-bar toggle plugin:** [`omarchy-facetimehd-toggle`](https://github.com/anderskavcic/omarchy-facetimehd-toggle)
     adds a one-click, passwordless Omarchy top-bar toggle widget directly to the right of the
     Clock (`centerEnd`) with a dimmed slashed camera icon when off and a lit camera icon when on.
     It auto-detects PCI `14e4:1570`, so the same standalone repo works on `MacBook8,1`,
     `MacBook9,1`, and other Intel MacBooks on Omarchy.
   Compatible with Omarchy's `omarchy-system-sleep-facetimehd` hibernate guard.

6. **Automatic Wi-Fi power saving on battery (~0.3–0.6 W battery saved):**
   Omarchy's built-in `omarchy-network-wifi-powersave` only allowlists Intel and Qualcomm radios.
   Verified on `MacBook8,1` (`wlp1s0`, BCM4350) via
   [`tools/test-wifi-powersave.sh`](tools/test-wifi-powersave.sh) with `0%` packet loss
   (`~7.0 ms` avg ping off vs `~18.2 ms` avg on).
   - [`tools/macbook81-wifi-powersave`](tools/macbook81-wifi-powersave) sets `power_save on` on
     battery and `power_save off` on AC.
   - [`conf/99-zz-macbook81-wifi-powersave.rules`](conf/99-zz-macbook81-wifi-powersave.rules) and
     [`conf/99-zz-macbook81-wifi-powersave-nm`](conf/99-zz-macbook81-wifi-powersave-nm) trigger it
     automatically on AC plug/unplug, boot, reconnect, and resume.

7. **Disable unused background services (`cups`, `avahi-daemon`, AT-SPI):**
   If you don't use local printers, `.local` Bonjour discovery (not needed for LocalSend or
   Tailscale), or screen readers, `apply-optimizations.sh` disables `cups`/`avahi-daemon` and
   sets `export NO_AT_BRIDGE=1` in `~/.config/uwsm/env.d/20-macbook81-perf` (takes effect on next
   login).
   *(Rollback: `sudo systemctl enable --now cups.socket avahi-daemon.socket`, and remove
   `~/.config/uwsm/env.d/20-macbook81-perf`.)*

8. **Tip — avoid duplicate Electron apps on 8 GB RAM:**
   Use Omarchy Chrome Web Apps (`omarchy webapp install`) instead of standalone Electron apps
   (e.g. Slack) to share Chrome's existing engine and save ~350–500 MB RAM.

---

## Verify

```sh
grep -o 'initcall_blacklist=dw_pci_driver_init' /proc/cmdline    # present
grep -o 'mem_sleep_default=s2idle' /proc/cmdline                 # present
sudo dmesg | grep pxa2xx                                         # "no DMA channels available, using PIO"
grep -c 'Apple SPI' /proc/bus/input/devices                      # 2 (Keyboard + Touchpad)
cat /sys/power/mem_sleep                                         # [s2idle] deep
ls -l /usr/lib/systemd/system-sleep/macbook81-kbd-backlight      # -rwxr-xr-x (0755)
cat /sys/bus/pci/devices/0000:03:00.0/d3cold_allowed             # 0 (NVMe)
cat /sys/bus/pci/devices/0000:01:00.0/d3cold_allowed             # 1 (Wi-Fi)
cat /sys/block/zram0/comp_algorithm                              # [lzo-rle] ...
cat /sys/bus/serial/devices/serial0-0/firmware_node/path         # \_SB_.PCI0.URT0.BLTH
ls /sys/class/bluetooth                                          # hci0
modinfo -n snd-hda-intel snd-hda-codec-cs420x snd-hda-codec-generic # .../updates/dkms/...
```

> Wake-evidence gotcha: on a **successful** built-in-keyboard wake,
> `/sys/bus/spi/devices/spi-APP000D:00/power/wakeup_count` stays **`0`** because `applespi` never
> calls `pm_wakeup_event()`. Check `/sys/power/pm_wakeup_irq` instead — **`9`** (ACPI SCI via
> GPE `0x1C`) is the expected signature.

---

## Do NOT

- ❌ **Do not install a detach-on-suspend `system-sleep` hook** (`modprobe -r applespi` + unbind
  `00:15.4`). It **breaks wake-on-built-in-keyboard**; only the brightness-only backlight hook
  above is safe.
- ❌ **Do not use `mem_sleep_default=deep`.** `s2idle` is required on `MacBook8,1`.
- ❌ **Do not install `macbook12-spi-driver-dkms`.** The in-tree `applespi` driver is what loads.
- ❌ **Do not install `broadcom-sta` / `broadcom-wl`.** BCM4350 uses in-tree `brcmfmac`.
- ❌ **Do not install `leifliddy/macbook12-audio-driver`** — it targets `MacBook9,1`/`10,1`
  (`106b:6500`/`6600`), not `MacBook8,1` (`106b:6400`).
- ❌ **Do not leave both `keyboard-backlight` and `macbook81-kbd-backlight` executable** in
  `/usr/lib/systemd/system-sleep/` — they run in parallel and race on hibernate.
- ❌ **Do not add `--ignore-gpu-blocklist` / `--enable-gpu-rasterization` / `--enable-zero-copy`
  to `~/.config/chrome-flags.conf`** — Broadwell HD 5300 (`i915`) is blocklisted for a reason
  and hits repeated `rcs0` GPU hangs (`GPU HANG: ecode 8:1:...`) under Chrome.

---

## Credits

- SPI DMA root cause diagnosed by **matthiasjg**, confirmed by **jpumfrey**, in
  [basecamp/omarchy#1954](https://github.com/basecamp/omarchy/issues/1954).
- Bluetooth `URT0.SSDC` ACPI serdev root cause & DSDT patching approach by **thomas-shirley**
  ([`thomas-shirley/macbook8.1-bt-ssdc-fix`](https://github.com/thomas-shirley/macbook8.1-bt-ssdc-fix)),
  adapted here for Arch `mkinitcpio` + Limine UKI.
- CS4208 (`106b:6400`) internal speaker driver by **thomas-shirley**
  ([`thomas-shirley/macbook8.1-speaker-driver`](https://github.com/thomas-shirley/macbook8.1-speaker-driver)),
  building on **Shawn3DB**, **davidjo** (`snd_hda_macbookpro`), and **leifliddy** (`macbook12-audio-driver`).
- `omarchy-system-sleep-brcmfmac` hibernate guard by **Omarchy** (extended here from
  `MacBookPro12,1` to `MacBook8,1`).
- Built with **Google Gemini Neon**.

## Licence

MIT — see [LICENSE](LICENSE).
