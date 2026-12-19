# omamobile-settings reference

## Layers (later wins; a profile-locked id takes the profile's value)

```
schema default  <  settings/common.toml  <  settings/profiles/<active>.toml  <  settings/phones/<id>.toml
```

The files hold flat TOML: `"power.heartbeat" = "lab"`. `settings/profiles/<p>.locks` lists the ids the profile
pins. The active profile comes from `/var/lib/omamobile/profile/current.json` (root-owned).

## Schema

TOML fragments. The packaged ones in `/usr/share/omamobile/settings.d/` are the only ones that may declare
backends. The repo's `settings/schema/*.toml` and `~/.config/omamobile/settings.d/` may restyle a packaged id or
add a journal-only id. An entry:

```
["power.charge_limit"]
title = "Charge limit"; page = "Power"; type = "enum"; choices = ["off", "80", "90"]; default = "off"
per_device = true; risk = "safe"
set = ["sudo", "-n", "/usr/bin/omamobile-sm8150-charge-limit", "set", "{value}"]
get = ["/usr/bin/omamobile-sm8150-charge-limit", "get"]; get_path = "limit"
```

## Fleet changes from the hub (daresso)

1. Edit `settings/common.toml` or `settings/profiles/<p>.toml` in `~/src/omamobile-user-karvi` and commit it to
   `main` with a message that says why. Don't run `set` on the hub: it would run the backends on daresso.
2. Validate for each phone: `omamobile-set --repo ~/src/omamobile-user-karvi --phone op7 --rev main build --check`.
3. Deliver: `tools/fleet apply-config op7`. That pushes main over Tailscale, and the phone runs
   `omamobile-set reapply --actor fleet`. Do the OP7 (lab) first and the 7T (carry) after a healthy tick.
4. Drift: `~/.local/state/omamobile-settings/applied.json` on each phone names the main commit it applied.

## Recovery

- A risky change that was not confirmed reverts by itself after about 15 s.
- After 3 session starts in a row without 10 healthy minutes, the phone rolls back to the last `good/` tag.
  `touch ~/.local/state/omamobile-settings/safe-mode` does the same at the next login.
- Package and kernel rollback are separate (btrfs snapshots, `fleet rollback`).
