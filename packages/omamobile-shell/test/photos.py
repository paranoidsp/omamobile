#!/usr/bin/python3
# SPDX-License-Identifier: MIT
"""omamobile-photos without its window: the list, the trash and back, small pictures."""
import json
import os
import subprocess
import tempfile

prog = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'bin', 'omamobile-photos')
with tempfile.TemporaryDirectory() as home:
    env = {'HOME': home, 'PATH': os.environ['PATH'], 'TZ': 'UTC'}

    def put(name, data=b'x', when=1_700_000_000):
        p = os.path.join(home, name)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, 'wb') as f:
            f.write(data)
        os.utime(p, (when, when))
        return p

    def run(*a, stdin=None):
        r = subprocess.run([prog, *a], env=env, input=stdin, capture_output=True, text=True, timeout=60)
        assert r.returncode == 0, r.stderr
        return r.stdout

    def names():
        return [os.path.basename(e['path']) for e in json.loads(run('list'))['pictures']]

    a = put('Pictures/Camera/IMG_20261224_153012.jpg')
    b = put('Pictures/x/IMG_20261224_153012.jpg', when=1_600_000_000)
    put('Pictures/12345678901234.png', when=1_800_000_000)       # a number, not a date
    put('Pictures/screenshot-2026-12-20-08-01-02.png')
    put('Pictures/20269999.jpg')                                  # no such date: the file's own
    put('Videos/film.MP4', when=1_790_000_000)
    put('Pictures/.hidden/no.jpg')
    put('Pictures/notes.txt')
    put('Pictures/.no.jpg')
    put('Pictures/empty.jpg', b'')
    put('Documents/id-card.jpg')
    os.symlink(os.path.join(home, 'Pictures'), os.path.join(home, 'DCIM'))
    want = ['12345678901234.png', 'IMG_20261224_153012.jpg', 'IMG_20261224_153012.jpg',
            'screenshot-2026-12-20-08-01-02.png', 'film.MP4', '20269999.jpg']
    assert names() == want, names()

    r = json.loads(run('trash', a, b, os.path.join(home, 'Documents/id-card.jpg'), '/etc/hostname'))
    assert [g['path'] for g in r['trashed']] == [a, b] and len(r['failed']) == 2, r
    got = [g['name'] for g in r['trashed']]
    assert got == ['IMG_20261224_153012.jpg', 'IMG_20261224_153012.2.jpg'], got
    assert os.path.exists(os.path.join(home, 'Documents/id-card.jpg')) and len(names()) == 4
    put('Pictures/Camera/IMG_20261224_153012.jpg', b'new')        # never over a newer picture
    r = json.loads(run('restore', *got, '../../x', 'none'))
    assert r['restored'] == [b] and r['failed'] == [got[0], '../../x', 'none'], r
    assert open(a, 'rb').read() == b'new' and os.path.exists(home + '/.local/share/Trash/files/' + got[0])

    odd = put("Pictures/a 'b' \"c\" #% \u00e9.jpg")
    r = json.loads(run('trash', odd))
    json.loads(run('restore', r['trashed'][0]['name']))
    assert os.path.exists(odd)

    real = os.path.join(home, 'Pictures/real.jpg')
    if subprocess.run(['magick', '-size', '1200x800', 'xc:red', real], capture_output=True).returncode == 0:
        lines = [json.loads(line) for line in run('thumbs', stdin='%s\n%s\n' % (real, a)).splitlines()]
        small = {e['path']: e['thumb'] for e in lines}
        assert small[a] == '' and os.path.getsize(small[real]) > 0
        size = subprocess.run(['magick', 'identify', '-format', '%w %h', small[real]], capture_output=True, text=True).stdout
        assert size == '600 400', size
        os.unlink(real)
        run('sweep')
        assert not os.path.exists(small[real])
print('ok - Photos: the list, the trash and back, small pictures')
