# omamobile-volume

Separate volumes like Android: **Media**, **Calls**, **Ringtone & notifications** and **Alarms**.

- `wireplumber.conf.d/60-omamobile-volume-roles.conf`: four loopback sinks (`omamobile.role.{media,call,ring,alarm}`) picked by each stream's `media.role` through WirePlumber 0.5's role-based linking policy. Untagged streams count as Media. Media and ringtones duck under calls and alarms. Each loopback plays into the default sink, so Bluetooth and headphones keep working.
- `omamobile-volume get|set|up|down|active|list`: the levels, and the volume keys' target: a call during a call, the ringtone while ringing, an alarm while it plays, otherwise media. `--json` prints the role's label for the OSD. Alarms never go below 10 %.
- Cellular call audio does not pass through PipeWire on sm8150. The Calls level is also mapped onto the telephony helper `omamobile-call-volume get|set STEP` (0..10 per route) when it exists.
- Without the roles conf, every command acts on the default sink as before.

Tests: `test/all` runs a private PipeWire + WirePlumber on a null sink (no real device, no desktop session): routing per role, per-role levels, alarm floor, key routing, ducking and the call helper.

Decision: mobile-os `docs/decisions/2026-12-20-separate-volumes.md`.
