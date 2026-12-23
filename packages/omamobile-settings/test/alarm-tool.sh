#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# The copy of mobile-os that was put on the phones by hand: alarms that are already set start it by its full path, so
# the package renews it, never removes it, and leaves a copy that works when the package goes back a version.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
no() { echo "not ok - $1" >&2; exit 1; }
"$here/install" "$t" core >/dev/null
new=$t/usr/bin/mobile-os old=$t/usr/local/bin/mobile-os
run() { OMAMOBILE_ROOT=$t OMAMOBILE_SYSTEMCTL=true bash -c 'source "$1"; '"$1" _ "$here/omamobile-settings.install" || no "$1 fails"; }
reset() { rm -rf "$t/usr/local"; mkdir -p "$t/usr/local/bin"; }
python3 -I "$new" --help >/dev/null || no "the packaged tool starts"

rm -rf "$t/usr/local"; run post_install
[[ ! -e $old ]] || no "a phone without the hand-placed file gets none"
reset; tail -n +3 "$new" | sed '1i #!/usr/bin/python3' >"$old"   # as copied by hand: without the licence line
sum=$(sha256sum <"$old")
run post_upgrade
cmp -s "$new" "$old" || no "the hand-placed file becomes ours"
[[ -x $old && ! -L $old ]] || no "it is a real program, not a link"
[[ ${sum:0:16} != 86fe7fd5ba71b304 || $(ls "$t/usr/local/bin") == mobile-os ]] || no "a version of ours leaves no copy behind"
rm "$new"; python3 -I "$old" --help >/dev/null || no "it works without the package (update undone)"
"$here/install" "$t" core >/dev/null

printf '#!/bin/sh\n# SPDX-License-Identifier: MIT\necho older package\n' >"$old"; run post_upgrade
cmp -s "$new" "$old" || no "a copy from an older package is renewed"
[[ $(ls "$t/usr/local/bin") == mobile-os ]] || no "without leaving that one behind"
reset; printf '#!/bin/sh\necho mine\n' >"$old"; s=$(sha256sum <"$old"); run post_upgrade
cmp -s "$new" "$old" || no "an unknown file is replaced too"
grep -q 'echo mine' "$old.${s:0:8}" || no "and kept beside it"
reset; ln -s /elsewhere/mobile-os "$old"; run post_upgrade
[[ $(readlink "$old") == /elsewhere/mobile-os ]] || no "someone's own link stays"
reset; echo old >"$old"; chmod 555 "$t/usr/local/bin"
if [[ ! -w $t/usr/local/bin ]]; then
  run post_upgrade 2>/dev/null; [[ $(cat "$old") == old ]] || no "a folder that can't be written keeps the old file"
fi
chmod 755 "$t/usr/local/bin"
echo "ok - the hand-placed alarm tool is renewed, and alarms that are set keep their program"
