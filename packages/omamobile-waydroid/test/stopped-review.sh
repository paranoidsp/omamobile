#!/bin/bash
# SPDX-License-Identifier: MIT
# galadriel, 2026-12-23: LXC does not answer. Run from the package folder, in tools/sandbox-run (its temporary folder goes with the sandbox).
t=$(mktemp -d); mkdir $t/b; export ST=$t PATH=$t/b:$PATH
printf '#!/bin/bash\nsleep 30\n' >$t/b/lxc-info; for c in lxc-stop umount; do printf '#!/bin/bash\necho "${0##*/} $*" >>$ST/calls\n' >$t/b/$c; done; chmod +x $t/b/*
echo '/dev/loop0 /var/lib/waydroid/rootfs ext4 ro 0 0' >$t/m
s=$SECONDS; MOUNTS=$t/m bash lib/omamobile-waydroid-stopped; echo "$((SECONDS-s)) s"; cat $t/calls
grep -q "lxc-stop.*-k" $t/calls && echo "ok - killed" || echo "not ok - lxc-info doesn't answer: Android is not killed, only its files are taken away"
