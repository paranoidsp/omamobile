#!/bin/bash
# SPDX-License-Identifier: MIT
# An update to Omarchy 4.6 keeps the installed mise tools (lib/mise-keep) and the icons (patches-4.6/0071).
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

export HOME=$t/home OMAMOBILE_MISE_SYSTEM=$t/etc XDG_CONFIG_HOME=$t/home/.config
unset MISE_DATA_DIR
mkdir -p "$t/etc" "$HOME/.local/share/mise/installs"/{claude,gh,node,codex,unknown} "$XDG_CONFIG_HOME/mise"
kept=$XDG_CONFIG_HOME/mise/conf.d/omamobile-kept.toml

echo 'claude = { version = "latest" }' >"$t/etc/omarchy-tools.toml"
"$here/lib/mise-keep"
[[ ! -e $kept ]] || fail "4.5 declares them itself: nothing written"

printf '[settings]\n' >"$t/etc/omarchy-tools.toml"
printf '[tools]\nnode = "22"\n' >"$XDG_CONFIG_HOME/mise/config.toml"
"$here/lib/mise-keep" >/dev/null
python3 - "$kept" <<'PY' || fail "the kept file"
import sys, tomllib
tools = tomllib.load(open(sys.argv[1], 'rb'))['tools']
assert sorted(tools) == ['claude', 'codex', 'gh'], tools
assert tools['claude']['version'] == 'latest' and tools['claude']['auto_update'] == '4h'
PY
rm "$kept"; "$here/lib/mise-keep"
[[ ! -e $kept ]] || fail "a removed file stays removed"

# the patch on Omarchy's own script, with a fake desktop
mkdir -p "$t/o/bin" "$t/fake" "$t/icons/Yaru-wartybrown" "$t/icons/Adwaita"
cp "$here/test/upstream46/bin/omarchy-theme-set-gnome" "$t/o/bin/"
patch -s -d "$t/o" -p1 <"$here/patches-4.6/0071-theme-a-phone-keeps-its-icons.patch"
printf '#!/bin/bash\necho dark\n' >"$t/fake/omarchy-theme-color"
printf '#!/bin/bash\nexit 0\n' >"$t/fake/dconf"
cat >"$t/fake/gsettings" <<'SH'
#!/bin/bash
if [[ $1 == get ]]; then echo "'$NOW'"; else echo "$3 $4" >>"$SET"; fi
SH
chmod +x "$t/fake"/* "$t/o/bin"/*
icons() { : >"$t/set"; NOW=$1 SET=$t/set OMARCHY_ICON_DIR=$t/icons DBUS_SESSION_BUS_ADDRESS=x PATH=$t/fake:$PATH bash "$t/o/bin/omarchy-theme-set-gnome"; grep '^icon-theme' "$t/set" || true; }
[[ -z $(icons Yaru-wartybrown) ]] || fail "installed icons are kept"
[[ $(icons Gone-theme) == "icon-theme Adwaita" ]] || fail "icons that aren't installed are replaced"
echo "PASS: the installed tools stay declared and the icons stay"
