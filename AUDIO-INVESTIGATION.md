# Audio on MacBook8,1 (MacBook Retina 12-inch, Early 2015 / A1534) — Omarchy 4.6.2

**Status: ✅ Fixed & verified (2026-12-23 on Omarchy 4.6.2, kernel `7.3.10-6-omarchy`).**

Built-in speakers, headphone jack (with auto-switch), internal microphone, Bluetooth A2DP
auto-switch, `s2idle` suspend/resume, and S4 hibernate/resume are all verified working.

---

## Root Cause

The MacBook8,1's internal speakers are **four class-D amps on a 4-channel TDM stream**
(`converter 0x0a → mixer 0x25 → digital pin 0x1d`, format `0x4013`, 4ch / 44.1 kHz / S16LE),
driven by Cirrus Logic **CS4208** (`0x10134208`, rev `0x100401`, **SSID `106b:6400`**) on Intel
Wildcat Point-LP HD Audio (`00:1b.0`, `8086:9ca0`, subsystem `8086:7270`).

Mainline `snd_hda_codec_cs420x` has no quirk for `106b:6400`, drops pin `0x1d`, and routes audio
only to the headphone jack (`0x10`). Furthermore, `leifliddy/macbook12-audio-driver` (which works
on `MacBook9,1` `106b:6500` and `MacBook10,1` `106b:6600`) does **not** support `MacBook8,1`
because the 2015 model's CS4208 latches a PLL clock fault (`coef 0x1f = 0x400`) on a normal HDA
controller reset or generic codec bring-up.

---

## Verified Solution on Omarchy 4.6.2 (Arch / Limine + UKI)

Uses [`thomas-shirley/macbook8.1-speaker-driver`](https://github.com/thomas-shirley/macbook8.1-speaker-driver)
adapted for Arch Linux / Omarchy DKMS:

### Components
1. **DKMS package `macbook12-audio/0.1`** installed persistently at `/usr/src/macbook12-audio-0.1`
   (builds all three patched modules into `/usr/lib/modules/<kver>/updates/dkms/`):
   - `snd-hda-intel` — attaches to `8086:9ca0` (`8086:7270`) without a controller link reset.
   - `snd-hda-codec-generic` — skips CS4208 `init_aamix_paths` / `init_analog_input` /
     `init_input_src` / `init_digital` steps that latch `coef 0x1f = 0x400` (internal mic capture
     on device 0 still works cleanly).
   - `snd-hda-codec-cs420x` — applies the `106b:6400` EFI coef image and TDM prepare sequence.
2. **`/etc/modprobe.d/mb81-singlecmd.conf`** — `softdep snd_hda_intel pre: snd_hda_codec_cs420x`
   and `options snd_hda_intel single_cmd=1 power_save=0`.
3. **PipeWire EQ + WirePlumber raw-PCM configs:**
   - `~/.config/pipewire/pipewire.conf.d/51-macbook81-speaker.conf` — macOS `layout100` EQ
     filter-chain (`input.MacBook_Speaker` → `MacBook_Speaker_Raw`).
   - `~/.config/wireplumber/wireplumber.conf.d/51-mb81-rawpcm-speaker.conf` — puts
     `alsa_card.pci-0000_00_1b.0` in raw-PCM mode (`api.alsa.use-acp = false`), disables SPDIF
     device 1, exposes device 2 as 4ch S16LE 44.1 kHz `MacBook_Speaker_Raw`, and keeps device 0
     playback (headphones) and capture (internal mic).
4. **Services:**
   - [`tools/audio/mb81-jack-switch`](tools/audio/mb81-jack-switch) (`mb81-jack-switch.service`,
     user) — watches the ALSA `Headphone Jack` control, debounces unplugs (`0.3s`) to ignore
     half-inserted plug bounce, clears the configured default, and triggers
     `mb81-audio-recover.service` asynchronously via
     [`tools/audio/50-mb81-audio-recover.rules`](tools/audio/50-mb81-audio-recover.rules) so
     speakers always return cleanly after unplugging headphones (on kernel `7.3.10`, opening and
     closing `playback.0.0` puts pin `0x10` into D3 and requires a full `efi_recover.py` cycle
     rather than a WirePlumber restart alone).
   - [`tools/audio/mb81-resume-recover`](tools/audio/mb81-resume-recover)
     (`mb81-resume-recover.service` + [`tools/audio/mb81-audio-recover.service`](tools/audio/mb81-audio-recover.service),
     system) — releases **only** `alsa_card.pci-0000_00_1b.0` via
     `pactl set-card-profile ... off` (`stopped_pw=0`) so PipeWire, browser streams, and Bluetooth
     A2DP stay alive uninterrupted while `efi_recover.py` runs D3hot→D0 + EFI replay (`coef 0x1f = 0x0000`).
     Falls back to stopping PipeWire only if the PCI device stays pinned.
   - [`tools/audio/mb81-boot-recover.service`](tools/audio/mb81-boot-recover.service) +
     [`tools/audio/mb81-boot-recover`](tools/audio/mb81-boot-recover) (system) — runs
     `efi_recover.py` once before login (`Before=display-manager.service`) so **cold boots play
     immediately even when Apple's EFI startup chime is muted in NVRAM**.

### Arch / Omarchy Adaptations Required Over Upstream

When porting `thomas-shirley/macbook8.1-speaker-driver` from Ubuntu to Omarchy 4.6.2:

1. **Persistent DKMS source tree:** copy the repo (without `build/` or `.git/`) to
   `/usr/src/macbook12-audio-0.1` instead of symlinking from `/tmp`.
2. **`curl` + tarball cache:** Omarchy ships `curl` rather than `wget`. Patch
   `install.cirrus.driver.sh` to check `/var/cache/macbook81-audio-driver/linux-<ver>.tar.xz` and
   fall back to `curl -fL -C -` from `cdn.kernel.org/pub/linux/kernel/v<major>.x/`.
3. **Target `linux-omarchy` headers:** install with `dkms install -m macbook12-audio -v 0.1 -k $(uname -r)`
   (Omarchy installs `linux-omarchy-headers` alongside `linux-omarchy`, while fallback `linux`
   typically has no headers package).
4. **Rebuild UKI with `limine-update`** (not `update-initramfs`) so `mb81-singlecmd.conf` and the
   new module metadata reach boot.
5. **Guard optional `hda-verb` in `resume_recover.sh`:** `alsa-tools` is not installed by default
   on Omarchy; guard the diagnostic `rdcoef` log line with `command -v hda-verb`.
6. **Fix PipeWire session priority so cold boot + Bluetooth auto-switch both work:**
   - Move `priority.session = 1005` inside `capture.props` of `51-macbook81-speaker.conf` (top-level
     `priority.session = 1100` is ignored on the capture node in PipeWire 1.6, causing headphones
     at `1000` to win at cold boot and beating Bluetooth A2DP at `1010`).
   - With `MacBook_Speaker_Raw (712)` < `Headphones (1000)` < **`MacBook Speaker EQ (1005)`** <
     **`Bluetooth A2DP (1010)`**, change `mb81-jack-switch` and `mb81-resume-recover` to **clear**
     `default.configured.audio.sink` (`pw-metadata -n default -d 0 default.configured.audio.sink`)
     instead of pinning `input.MacBook_Speaker`. WirePlumber then automatically picks Bluetooth
     whenever connected and internal speakers otherwise.
7. **Cold-boot recovery for muted startup chime:** install `tools/audio/mb81-boot-recover` to
   `/usr/local/bin/mb81-boot-recover` (`0755`) and `tools/audio/mb81-boot-recover.service` to
   `/etc/systemd/system/mb81-boot-recover.service`, then `sudo systemctl enable mb81-boot-recover.service`.

---

## Verify

```sh
modinfo -n snd-hda-intel snd-hda-codec-cs420x snd-hda-codec-generic   # all .../updates/dkms/...
dkms status | grep macbook12-audio                                    # installed (Original modules exist)
grep -H '^Codec:' /proc/asound/card*/codec#0                          # Cirrus Logic CS4208 (not Generic)
cat /sys/module/snd_hda_intel/parameters/power_save                   # 0
cat /sys/module/snd_hda_intel/parameters/single_cmd                   # 1 / Y
wpctl status                                                          # MacBook Speaker (Raw) + input.MacBook_Speaker
systemctl --user is-active mb81-jack-switch.service                   # active
systemctl is-enabled mb81-resume-recover.service mb81-boot-recover.service
```

Test interactively:
- Play music/video (not a static sine tone) → plays from internal speakers, volume keys work.
- Plug/unplug headphones → switches cleanly and speakers return on unplug.
- Connect Bluetooth speaker → auto-switches to Bluetooth A2DP; disconnect → falls back to speakers.
- Record / use push-to-talk dictation → internal microphone works.
- Suspend (`s2idle`) and hibernate (S4) → `mb81-resume-recover.service` logs `coef 0x1f after EFI replay = 0x0000` and speakers play after wake.

---

## Rollback

```sh
sudo systemctl disable --now mb81-resume-recover.service mb81-boot-recover.service
systemctl --user disable --now mb81-jack-switch.service
sudo rm -f /etc/systemd/system/mb81-resume-recover.service \
           /etc/systemd/system/mb81-audio-recover.service \
           /etc/systemd/system/mb81-boot-recover.service \
           /etc/polkit-1/rules.d/50-mb81-audio-recover.rules \
           /etc/systemd/user/mb81-jack-switch.service \
           /usr/local/bin/mb81-resume-recover /usr/local/bin/mb81-boot-recover \
           /usr/local/bin/efi_recover.py /usr/local/bin/mb81-jack-switch \
           /etc/modprobe.d/mb81-singlecmd.conf
rm -f ~/.config/pipewire/pipewire.conf.d/51-macbook81-speaker.conf \
      ~/.config/wireplumber/wireplumber.conf.d/51-mb81-rawpcm-speaker.conf
sudo dkms remove -m macbook12-audio/0.1 --all
sudo rm -rf /usr/src/macbook12-audio-0.1 /var/cache/macbook81-audio-driver
sudo depmod -a && sudo limine-update
sudo reboot
```

## Sources

- [thomas-shirley/macbook8.1-speaker-driver](https://github.com/thomas-shirley/macbook8.1-speaker-driver)
- [Shawn3DB's MacBook8,1 writeup](https://github.com/leifliddy/macbook8-1-audio-driver-test/issues/2)
- [leifliddy/macbook12-audio-driver #57](https://github.com/leifliddy/macbook12-audio-driver/issues/57)
- [Omarchy PR #6921](https://github.com/omacom/omarchy/pull/6921)
