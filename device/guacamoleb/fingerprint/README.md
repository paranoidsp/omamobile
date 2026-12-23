# Fingerprint on the OnePlus 7 (guacamoleb)

NOT TRIED on a phone yet. The stack is johannSo's for the 7T Pro (omamobile
PR 931, `device/hotdog/fingerprint`); this folder only describes the OnePlus 7.

| Here | On the phone |
|---|---|
| `phone.conf` | `/usr/lib/omamobile-fp-hotdog/phone.conf` |
| `props.conf` | `/usr/lib/omamobile-fp-hotdog/props-hotdog.conf` |
| `modprobe.conf` | `/etc/modprobe.d/omamobile-fp-op7.conf` |

The owner's own OxygenOS files go to `/usr/lib/omamobile-fp-hotdog/root`, and
a copy of the factory calibration (`caliParamsInfo.so`, `BMatrix.so`,
`chartbase.so`) to `/var/lib/omamobile-fp-hotdog/persist/data/`. Neither ever
goes into a repository or a package.

The programs need the Android NDK: `make -C device/hotdog/fingerprint NDK=...`.
RPMB stays refused until the owner decides otherwise (`rpmb allow`): what is
written there stays for good.
