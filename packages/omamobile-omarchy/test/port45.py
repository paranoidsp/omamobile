# SPDX-License-Identifier: MIT
"""Rehearse the actual 4.5 or 4.6 package without executing its hooks or scripts."""
import glob
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys


def actual(t, ex, version, make_root, run, ok, read, series, package, parse_qml):
    label = 'real' + version[:3]
    # OMARCHY_SERIES: a series the package doesn't select yet, so it is named
    forced = os.environ.get('OMARCHY_SERIES')
    root, _ = make_root('real45', os.path.join(ex, '.MTREE'))
    for folder in ('patches', 'patches-4.6', 'legacy-4.0.6'):
        shutil.copytree(
            os.path.join(package, folder),
            os.path.join(root, 'usr/share/omamobile/omarchy', folder),
        )

    policy_fixture = Path(root) / 'home/fixture/.config/omarchy/plugins/custom-lock/Policy.qml'
    policy_fixture.parent.mkdir(parents=True)
    sentinel = 'synthetic external policy fixture\n'
    policy_fixture.write_text(sentinel)
    auth = 'usr/share/omarchy/shell/services/AuthServiceStore.js'
    auth_before = read(root, auth)

    rc, output = run(root, 'apply', series=forced)
    ok(rc == 0, f'{label}: version-selected runtime series applies to signed aarch64 package')
    if rc:
        print(output)
        return

    pam = subprocess.run(
        [sys.executable, os.path.join(package, 'test', 'mobile-pam-preserve.py'),
         os.path.join(root, 'usr/bin/omarchy-apply-lock')],
        capture_output=True, text=True,
    )
    ok(pam.returncode == 0, f'{label}: actual PAM preservation guard passes isolated behavioral tests')
    if pam.returncode:
        print(pam.stdout + pam.stderr)

    status_path = Path(root) / 'var/lib/omamobile/omarchy-patches/status.json'
    status = json.loads(status_path.read_text())
    count = len(glob.glob(os.path.join(series, '*.patch')))
    ok(len(status['applied']) == count and not status['upstream'],
       f'{label}: every shipped runtime patch applied')
    ok(forced or status['series'].endswith('/' + os.path.basename(series)), f'{label}: selects its own family')
    ok(policy_fixture.read_text() == sentinel, f'{label}: external policy fixture untouched')
    ok('omamobile-update' in read(root, 'usr/bin/omarchy-update'),
       f'{label}: packaged absolute bin symlink routes updater handoff correctly')

    notifications = 'usr/share/omarchy/shell/plugins/notifications/'
    ok('inlineReplySupported: true' in read(root, notifications + 'Service.qml'),
       f'{label}: live-only reply capability present')
    toast = read(root, notifications + 'Toast.qml')
    ok('card.replyOpen' in toast and 'PointerDevice.TouchScreen' in toast,
       f'{label}: scene toast touch/reply controls present')
    ok(os.path.isfile(os.path.join(root, notifications + 'components/NotificationCard.qml'))
       and os.path.isfile(os.path.join(root, notifications + 'NotificationLogic.js')),
       f'{label}: lock-glance presentation imports remain compatible')

    lock = 'usr/share/omarchy/shell/plugins/lock/'
    ok('notifications/quiet.json' in read(root, lock + 'LockGlance.qml'),
       f'{label}: DND follows the keyed quiet store')
    ok('Preserving existing mobile lock PAM' in read(root, 'usr/bin/omarchy-apply-lock'),
       f'{label}: setup preserves existing mobile PAM and recovery hooks')
    ok('OverlayWindow {' in read(root, 'usr/share/omarchy/shell/plugins/menu/Menu.qml')
       and 'contentReady' in read(root, 'usr/share/omarchy/shell/Ui/OverlayWindow.qml'),
       f'{label}: first-frame bridge replaced by upstream geometry/scale guard')
    parse_qml(root, series)

    rc, _ = run(root, 'verify')
    ok(rc == 0, f'{label}: verify patched package state')
    rc, output = run(root, 'apply', series=forced)
    ok(rc == 0 and 'already applied' in output, f'{label}: apply is idempotent')

    env = dict(os.environ)
    env['OMARCHY_SHELL_DIR'] = os.path.join(root, 'usr/share/omarchy/shell')
    node = shutil.which('node')
    # Omarchy's own functions of that version, or of the newest one kept here
    functions = 'upstream' + version[:3].replace('.', '')
    if not os.path.isdir(os.path.join(package, 'test', functions)):
        functions = sorted(d for d in os.listdir(os.path.join(package, 'test')) if d.startswith('upstream'))[-1]
    node_tests = [
        (functions + '/notifications/logic.cjs', [], 'actual notification functions'),
        ('notification-store45.cjs', [env['OMARCHY_SHELL_DIR']], 'keyed store and lock-glance compatibility'),
    ]
    for script, arguments, label in node_tests:
        if not node:
            print(f'ok - {label}: {label} # SKIP no node')
            continue
        result = subprocess.run(
            [node, os.path.join(package, 'test', script), *arguments],
            env=env, capture_output=True, text=True,
        )
        ok(result.returncode == 0, f'{label}: {label}')
        if result.returncode:
            print(result.stdout + result.stderr)

    view = read(root, lock + 'LockView.qml')
    ok('function darkTapWakes()' in view
       and 'if (root.displayDark && !root.darkTapWakes()) return' in view
       and 'if (lock.darkTapWakes()) {' in read(root, lock + 'LockGlance.qml'),
       f'{label}: a dark touch-only lock leaves the double tap to omamobile-doubletap (0029)')
    # The lock sets these three in Service.qml; its lock surface's view only
    # hears of a wake or a dark screen if they are passed in.
    lock_wiring = read(root, lock + 'Service.qml')
    ok('wakeSerial: root.wakeSerial' in lock_wiring
       and 'blankSerial: root.blankSerial' in lock_wiring
       and 'displayDark: root.displayDark' in lock_wiring,
       f'{label}: the lock passes its wake, blank and dark state to the lock view (0023)')
    glance = read(root, lock + 'LockGlance.qml')
    ok('objectName: "lockGlanceClock"' in glance
       and 'function onWakeSerialChanged() { glance.rereadClock() }' in glance
       and 'enabled: !glance.lock || !glance.lock.displayDark' not in glance,
       f'{label}: the glance\'s clock runs while dark and reads the time at a wake (0038)')
    scrim = glance.find('objectName: "lockGlanceScrim"')
    ok(scrim > glance.find('id: glanceLayer') > 0 and scrim < glance.find('id: content')
       and 'Qt.rgba(0, 0, 0, 0.55)' in glance,
       f'{label}: a scrim under the glance\'s text, inside the glance layer so it fades with it (0049)')
    gate = lock_wiring.find('id: testUnlockCheck')
    ok(gate > 0 and 'function testUnlock(): string {' in lock_wiring
       and '"$(stat -c %u:%a -- "$t")" = 0:600' in lock_wiring
       and '"$(stat -c %u:%a -- "$d")" = 0:755' in lock_wiring
       and '"$(stat -c %u -- "$f")" = 0' in lock_wiring
       and '-le 30 ] && echo granted' in lock_wiring
       and lock_wiring.find('root.finishUnlock()', gate) > gate,
       f'{label}: the test unlock needs the dev-unlock flag and a fresh root-only trigger (0050)')
    completed = lock_wiring.split('Component.onCompleted:', 1)[1].split('\n  }', 1)[0]
    ok('function syncLockedHint()' in lock_wiring
       and '"SetLockedHint"' in lock_wiring
       and '"/org/freedesktop/login1/session/auto"' in lock_wiring
       and 'if (!root.strandedLock) root.syncLockedHint()' in lock_wiring
       and 'id: lockedHintProc' in lock_wiring
       and 'syncLockedHint' not in completed,
       f'{label}: the lock tells logind LockedHint and defers the first word past the stranded-lock check (0070)')
    menu = read(root, 'usr/share/omarchy/shell/plugins/menu/Menu.qml')
    ok('if (!root.touchOnly) Qt.callLater(function() { filterInput.forceActiveFocus() })' in menu
       and 'if (!root.touchOnly || mode === "input") Qt.callLater' in menu
       and '/.local/state/omarchy/toggles/lock-keypad"' in menu
       and 'Quickshell.env("OMAMOBILE_TOUCH_ONLY") === "1"' in menu
       and 'touchOnly: touchOnlyEnv || lockKeypad' in menu,
       f'{label}: the menu opens without the keyboard on touch-only devices, a text dmenu still focuses (0052, 0054)')
    about = read(root, 'usr/bin/omarchy-launch-about')
    ok('layout_room()' in about and 'about_fastfetch "${logo_args[@]}"' in about
       and 'about_fastfetch "${measure_args[@]}" --pipe false' in about,
       f'{label}: About picks its layout by terminal size, and the sheen measures what was drawn (0030)')
    # Refuse externally changed package files instead of overwriting them.
    lock_service = Path(root) / (lock + 'Service.qml')
    patched = lock_service.read_text()
    lock_service.write_text(patched + '\n// synthetic external edit\n')
    rc, _ = run(root, 'apply', series=forced)
    ok(rc != 0 and lock_service.read_text().endswith('// synthetic external edit\n'),
       f'{label}: external lock edits cause refusal and remain unchanged')
    lock_service.write_text(patched)
    rc, _ = run(root, 'restore')
    ok(rc == 0, f'{label}: restore original packaged files')
    ok(read(root, auth) == auth_before and policy_fixture.read_text() == sentinel,
       f'{label}: restore leaves authentication store and external fixture unchanged')

    # An unsupported future version must not borrow either family's contexts.
    future_root, database = make_root('real-unknown', os.path.join(ex, '.MTREE'))
    description = Path(database) / 'desc'
    description.write_text(description.read_text().replace(version, '99.0.0-1'))
    rc, output = run(future_root, 'apply')
    ok(rc != 0 and 'no qualified mobile patch series' in output,
       'unknown Omarchy family refuses before patch writes')
