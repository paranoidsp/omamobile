---
name: omamobile-settings
description: Read and change settings on an Omamobile phone (haptics, display, power, heartbeat, charge limit, calls, lock, desktop mode and more) through omamobile-set, the journaled single writer, with undo, history and rollback. Use when asked to change, check, compare, undo or roll back a phone setting or profile value, on the phone itself or from the hub (daresso) over Tailscale. Never edit settings files directly.
---

# Omamobile settings

Every setting change goes through `omamobile-set` (also `omarchy setting`). It validates the value, applies it
through the setting's packaged backend, checks that it reads back correctly, and commits it to the phone's settings
journal (branch `phone/<id>` of the user config repo). Undo, revert and rollback are new commits, so nothing is
lost. Editing a settings file by hand bypasses all of that, and the next login's reapply overwrites the edit.

## Rules

1. Always pass `--actor agent --reason "<why, one line>"` on `set`, `reset`, `undo`, `revert` and `rollback`.
2. Look before you change: run `omamobile-set describe ID` (type, range, default, risk, the value in each layer,
   lock state). For anything risky, also run `omamobile-set get ID --live`.
3. Scope: with no `--scope`, a change goes to the topmost layer that already holds the key, else this phone's
   layer. Use `--scope common` (every phone) or `--scope profile` (the active profile) only when the human asked
   for that reach. `per_device` settings refuse those scopes.
4. Profile pins: exit code 4 means the active profile locks this setting. Don't work around it. Tell the human
   and name the profile.
5. Risky settings (`risk = "lockout"`, e.g. display scale or call routing) take effect at once and revert by
   themselves after about 15 s unless confirmed. Before you run `omamobile-set confirm ID`, check that the phone
   is still usable. Over SSH, it must still answer a fresh command. A human must say the screen or audio is fine
   where that matters. If you can't check, let it revert.
6. Profiles (`lab`, `carry`) are not switched with `set`. The switch needs the human's password through the
   authenticated profile command. Ask the human. `omamobile-set list --json` shows the active profile read-only.
7. Secrets (Wi-Fi keys, the hotspot password, the lock pattern) are never settings. Use their own tools.
8. Exit codes: 0 ok, 1 failed (the backend refused or read back wrong; nothing committed), 2 bad input, 3 not
   available on this phone, 4 locked by the profile.

## Common tasks

| Want | Command |
|---|---|
| What can be set | `omamobile-set list` (`--json` for everything, `--page Power` for one page) |
| One setting in detail | `omamobile-set describe power.heartbeat` |
| Current value | `omamobile-set get haptics.keypress.strength` (`--live` asks the hardware) |
| Change | `omamobile-set set haptics.keypress.strength 60 --actor agent --reason "KV: taps too weak"` |
| Back to the default | `omamobile-set reset display.scale --actor agent --reason "..."` |
| Who changed what | `omamobile-set history` or `omamobile-set history battery.charge_limit -n 5` |
| Undo the last change, or of one setting | `omamobile-set undo` / `omamobile-set undo battery.charge_limit --actor agent --reason "..."` |
| Undo one older change | `omamobile-set revert <commit> --actor agent --reason "..."` |
| Everything back to a time or tag | `omamobile-set rollback --to "today 18:00" --actor agent --reason "..."` (`--scope common` for one layer) |
| Last known good states | `omamobile-set good` (then `rollback --to good/<phone>/<time>`) |
| What differs from defaults, or from a time | `omamobile-set diff` / `omamobile-set diff --to "yesterday"` |
| Keep a pending risky change | `omamobile-set pending`, then `omamobile-set confirm display.scale` |
| Validate schema and values | `omamobile-set build --check` |

## On the phone vs from the hub

On the phone, run the commands directly as the phone's user.

From daresso, the commands are the same, run over Tailscale SSH as the phone's user. The phone keeps its own
journal, and the hub pulls it later:

```
ssh karvi@op7 omamobile-set get power.heartbeat
ssh karvi@op7 'omamobile-set set power.heartbeat lab --actor agent --reason "bench work tonight"'
```

A change for every phone is a commit to the hub's repo (`~/src/omamobile-user-karvi`, `settings/common.toml` or
`settings/profiles/<p>.toml`), validated and then delivered (GitOps). See [reference.md](reference.md).
