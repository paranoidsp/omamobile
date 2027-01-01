#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Exercise the application entrypoint with a neutral constructor fixture."""
import os
import re
from pathlib import Path
import subprocess
import sys
import tempfile
import time

# How long a step may take before it counts as hung, in seconds. Generous,
# because check() also runs under qemu-user on the publish machine, where one
# D-Bus call took more than 2 s (2026-12-19) and stopped the nightly publish.
LIMIT = 60

binary = sys.argv[1]
expected_version = (Path(__file__).resolve().parents[1] / 'version').read_text().strip()
version = subprocess.run([binary, '--version'], capture_output=True, text=True, timeout=LIMIT)
assert version.returncode == 0
assert version.stdout.strip().endswith(' ' + expected_version), version.stdout
application = subprocess.Popen(
    [binary, '--page', 'about'],
    stdout=subprocess.DEVNULL,
    stderr=subprocess.DEVNULL,
)


def shown_becomes(expected, timeout=8, app='Settings'):
    """What the window draws (Backend.Shown, written by Main.qml from the view it shows), not the page asked for."""
    deadline, last = time.monotonic() + timeout, None
    while time.monotonic() < deadline:
        reply = call('Shown', app=app)
        if reply.returncode == 0:
            last = reply.stdout.strip()
            if last == expected:
                return
        time.sleep(0.05)
    raise AssertionError(f'drawn {last!r}, expected {expected!r}')


def call(method, *arguments, app='Settings'):
    return subprocess.run(
        ['dbus-send', '--session', '--print-reply=literal',
         '--dest=org.omamobile.' + app, '/Settings',
         'org.omamobile.Settings.' + method, *arguments],
        capture_output=True, text=True, timeout=LIMIT,
    )


try:
    deadline = time.monotonic() + LIMIT
    while True:
        reply = call('Open', 'string:about')
        if reply.returncode == 0:
            break
        if application.poll() is not None or time.monotonic() >= deadline:
            raise AssertionError('The private application service did not become ready.')
        time.sleep(0.05)
    assert re.search(r'\bboolean\s+true\b', reply.stdout)
    unknown = call('Open', 'string:nonexistent')
    assert unknown.returncode == 0
    assert re.search(r'\bboolean\s+false\b', unknown.stdout)
    second = subprocess.run(
        [binary, '--page', 'about'],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=LIMIT,
    )
    assert second.returncode == 0
    assert application.poll() is None
    # an unknown page name says so on stderr (was a silent exit 2); a name differing only in case opens that page
    bad = subprocess.run([binary, '--page', 'nonexistent'], capture_output=True, text=True, timeout=5)
    assert bad.returncode == 2 and 'unknown page' in bad.stderr and 'display' in bad.stderr, (bad.returncode, bad.stderr)
    cased = subprocess.run([binary, '--page', 'About'], capture_output=True, text=True, timeout=5)
    assert cased.returncode == 0, (cased.returncode, cased.stderr)
    # no omamobile-set here, so the classic catalogue draws the page that was asked for
    shown_becomes('classic:about')
    assert re.search(r'\bboolean\s+true\b', call('Open', 'string:Display').stdout)
    shown_becomes('classic:display')
    # the drawer's "Alarms": a window of its own beside Settings, on that page, with nothing behind it
    alarms = subprocess.Popen([binary, '--alarms'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        shown_becomes('classic:alarms', app='Alarms')
        again = subprocess.run([binary, '--alarms'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
        assert again.returncode == 0 and alarms.poll() is None
        shown_becomes('classic:display')
        assert re.search(r'\bboolean\s+true\b', call('Open', 'string:alarms').stdout)
        shown_becomes('classic:alarms')
    finally:
        alarms.terminate()
        alarms.wait(timeout=5)
    print('PASS private-bus entrypoint Open, route rejection, repeat launch and Alarms as an app of its own')
finally:
    if application.poll() is None:
        application.terminate()
        try:
            application.wait(timeout=3)
        except subprocess.TimeoutExpired:
            application.kill()
            application.wait(timeout=3)


# The schema-driven (journal) Settings draws over the catalogue wherever omamobile-set answers. --page and Open()
# must open the matching category there, not just the hidden catalogue page: on
# the phone, --page Display showed the home page under a window titled "Display").
cli = Path(__file__).resolve().parents[1] / 'bin' / 'omamobile-set'
with tempfile.TemporaryDirectory() as world:
    w = Path(world)
    for d in ('schema', 'state', 'fake', 'home'):
        (w / d).mkdir()
    fake = w / 'fake.sh'
    fake.write_text('#!/bin/sh\nf="$FAKE_DIR/$2"\ncase $1 in get) [ -f "$f" ] && cat "$f" || echo "$3" ;; '
                    'set) echo "$3" >"$f" ;; esac\n')
    fake.chmod(0o755)
    entries = [('display.brightness', 'Display', 'int', '50'), ('power.stay_awake', 'Power & Battery', 'bool', 'false')]
    (w / 'schema' / '10-test.toml').write_text(''.join(
        f'["{sid}"]\ntitle = "{sid}"\npage = "{page}"\ntype = "{kind}"\n'
        + ('min = 5\nmax = 100\ndefault = 50\n' if kind == 'int' else 'default = false\n')
        + f'set = ["{fake}", "set", "{sid}", "{{value}}"]\nget = ["{fake}", "get", "{sid}", "{default}"]\nverify = false\n\n'
        for sid, page, kind, default in entries))
    subprocess.run(['git', 'init', '-q', '-b', 'main', str(w / 'repo')], check=True)
    wrapper = w / 'omamobile-set'
    wrapper.write_text(f'''#!/bin/sh
export OMAMOBILE_SETTINGS_TEST=1 OMAMOBILE_SETTINGS_REPO="{w}/repo" OMAMOBILE_SETTINGS_STATE="{w}/state" \\
  OMAMOBILE_SETTINGS_SCHEMA_DIRS="{w}/schema" OMAMOBILE_SETTINGS_TRUST_DIRS="{w}/schema" OMAMOBILE_USER_PHONE=test \\
  OMAMOBILE_PROFILE=lab FAKE_DIR="{w}/fake" OMAMOBILE_SETTINGS_NO_HOOKS=1 HOME="{w}/home" \\
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@localhost \\
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@localhost
exec python3 "{cli}" "$@"
''')
    wrapper.chmod(0o755)
    env = dict(os.environ, OMAMOBILE_SETTINGS_TEST_CLI=str(wrapper))
    journal = subprocess.Popen([binary, '--page', 'Display'], env=env,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        shown_becomes('journal:Display', timeout=20)
        for page, drawn in (('battery', 'journal:Power & Battery'), ('root', 'journal:home'), ('about', 'about'),
                            ('accessibility', 'classic:accessibility'), ('display', 'journal:Display')):
            assert re.search(r'\bboolean\s+true\b', call('Open', 'string:' + page).stdout), page
            shown_becomes(drawn)
        # a second launch with --page hands the page to the running window, which draws it
        again = subprocess.run([binary, '--page', 'Battery'], env=env, stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, timeout=5)
        assert again.returncode == 0
        shown_becomes('journal:Power & Battery')
        print('PASS --page and Open() draw the page in the journal view')
    finally:
        journal.terminate()
        try:
            journal.wait(timeout=3)
        except subprocess.TimeoutExpired:
            journal.kill()
            journal.wait(timeout=3)
