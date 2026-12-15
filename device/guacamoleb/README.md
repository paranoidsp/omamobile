<!-- SPDX-License-Identifier: MIT -->

# OnePlus 7 (`guacamoleb`)

Verified Arch Linux ARM + Omarchy port for the OnePlus 7 (`guacamoleb`, Qualcomm SM8150 / Snapdragon 855, Adreno 640, `1080x2340` panel).

## Layout

| Path | Purpose |
| --- | --- |
| `device.conf` | Guarded SM8150 device descriptor (`BOOT_METHOD=ram-only`, `NV_PARTS` safety list) |
| `omamobile-root-setup` | Offline chroot installer building the `@omamobile` btrfs root subvolume |
| `packages.txt`, `packages-skip.txt` | Package list and Arch Linux ARM / Omarchy exclusions |
| `files/` | Base system overlay: GPU sysmem env, `pacman.conf`, USB gadget network (`usb0`), `ufw` rules, `omamobile-switch`, `omamobile-op7-tune` |
| `ports/hw/` | Hardware integration: SLPI sensors (`hexagonrpcd-sdsp`), TFA98xx UCM2 audio, WirePlumber, `feedbackd` alert-slider theme, `rtc-offset`, `battery-care`, `mobile-os-autobrightness`, BT UART wake inhibit |
| `ports/net/` | Radio/networking integration: `op7-msm-firmware-loader`, `rmtfs-dir` (`rmtfs -r`), `pd-mapper`, `tqftpserv`, guarded MPSS Wi-Fi (`op7-start-wifi.sh` / `op7-stop-wifi.sh`), IPA autosuspend disable, cellular prep/data/SIM watcher, GNSS bridge |
| `patches/0001-oneplus-oppoVersion-persist-paths-v0.5.0.patch` | Patch against upstream `linux-msm/hexagonrpc` `v0.5.0` for OnePlus SLPI HexagonFS paths |

## Key Port Decisions & Fixes

### 1. `extra/mesa` and `extra/hyprland` Pins (`packages.txt`)
- **`extra/mesa`**: `[omamobile]`'s `mesa` package is built Mali-only (Panfrost/Panthor) without Freedreno (`msm_dri.so`), which causes `initEGL` (`EGL_NOT_INITIALIZED` / `SIGABRT`) on Adreno 640. Pinning `extra/mesa` pulls Arch Linux ARM's Freedreno/Turnip build.
- **`extra/hyprland`**: `[omamobile]` and `[omarchy]` `hyprland` builds link against `libhyprgraphics.so=6`, whereas Arch Linux ARM `[extra]` moved to `hyprgraphics` `0.8.0` (`libhyprgraphics.so=7`). Pinning `extra/hyprland` (`0.57.2-4`) resolves against `libhyprgraphics.so=7`.
- **Adreno 640 stability**: `files/etc/environment.d/50-mobile-os-sm8150-gpu.conf` and `files/usr/lib/omamobile/shell-env.d/50-sm8150-gpu.conf` set `FD_MESA_DEBUG=sysmem` to avoid GMEM CCU GPU faults.
- **Display scaling**: `omamobile-op7-tune` sets Hyprland scale to `2.25` for the `1080x2340` panel (`480x1040` logical, matching the Pixel 7 Pro reference layout).

### 2. `ufw` Rules for SM8150 (`files/etc/ufw/before6.rules`, `before.rules`)
- **`before6.rules`**: Omits `-m rt` (`CONFIG_IP6_NF_MATCH_RT`) and `-m hl` (`CONFIG_IP6_NF_MATCH_HL`), which are absent in the SM8150 kernel and otherwise cause `ip6tables-restore` in `ufw-init` to fail with `RULE_APPEND failed` during `omamobile-firstboot`.
- **`before.rules` & `ufw.service.d/10-usb0-ssh.conf`**: Always allows incoming TCP port `22` on `usb0` so firewall initialization cannot lock out USB gadget SSH management.

### 3. Firmware Loading (`ports/net/usr/local/sbin/op7-msm-firmware-loader`)
- Replaces postmarketOS's `msm-firmware-loader` on Arch Linux ARM.
- Mounts ONLY `modem`, `bluetooth`, `dsp`, and `vendor` on the active slot **read-only** (`ro,nodev,nosuid,noexec`) and never mounts `persist`, `modemst1`, `modemst2`, `fsg`, or `fsc`.
- Links only top-level regular files into `/run/msm-firmware-loader/target` (explicitly skipping `modem_pr/` so `tqftpserv` does not serve MCFG at boot and trigger an MPSS crash), populates `qca/`, Venus aliases, `.mbn` symlinks for `.mdt`, and DT `firmware-name` directory prefixes, then writes `/sys/module/firmware_class/parameters/path`.

### 4. `rmtfs -r` Safety & Guarded Modem/Wi-Fi Startup (`ports/net/`)
- **Never write raw modem calibration partitions (`modemst1`, `modemst2`, `fsg`, `fsc`)**: `omamobile-root-setup` and `ports/net/` mask `rmtfs.service` and blank `65-rmtfs.rules` and `rmtfs.rules`.
- **`rmtfs-dir.service`**: Verifies `rmtfs.service` is `masked`, rejects any symlink or block device under `/var/lib/rmtfs`, and runs `/usr/bin/rmtfs -r -v -o /var/lib/rmtfs` (read-only RAM shadow buffer, no `-P`, no `-s`).
- **`op7-start-wifi.sh` / `op7-stop-wifi.sh`**: Refuses to boot MPSS if `qcom_scm.download_mode` is enabled (unless crashdump override is intentionally armed), and cleanly stops MPSS on shutdown without touching ADSP.
- **`90-mobile-os-ipa-no-autosuspend.rules`**: Keeps `1e40000.ipa` (`power/control=on`) awake to prevent IPA/GSI clock-gating crashes while the modem is online.

### 5. FastRPC Udev Rule & `hexagonrpc` `v0.5.0` OP7 Patch
- **`ports/hw/etc/udev/rules.d/90-mobile-os-sdsp.rules`**: Grants `fastrpc` group `0660` access on `/dev/fastrpc-*` and triggers `hexagonrpcd-sdsp.service` when `/dev/fastrpc-sdsp` appears.
- **`ports/hw/etc/udev/rules.d/81-libssc-oneplus-sm8150.rules`**: Tags `fastrpc-adsp*`/`fastrpc-sdsp*` with `ssc-accel ssc-light ssc-compass ssc-proximity` and sets `ACCEL_MOUNT_MATRIX="-1, 0, 0; 0, -1, 0; 0, 0, 1"`.
- **`patches/0001-oneplus-oppoVersion-persist-paths-v0.5.0.patch`**: Patches `linux-msm/hexagonrpc` `v0.5.0` (`hexagonrpcd/rpcd_builder.c`) to expose `/proc/oppoVersion/` and `/persist/sensors/registry/{sns_reg_version,file1,file2}` in HexagonFS alongside `/persist/sensors/registry/registry`, which OnePlus SM8150 SLPI sensor firmware requires during startup.
