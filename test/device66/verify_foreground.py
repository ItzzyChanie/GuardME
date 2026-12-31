"""Check the internal release against the phone's verified 6D.6 baseline."""
import hashlib
from pathlib import Path
import subprocess
import sys
from zipfile import ZipFile

baseline, release, tools = map(Path, sys.argv[1:])


def android(tool, *args):
    return subprocess.check_output(
        [str(tools / tool), *args], encoding='utf8', errors='replace'
    )


def check(ok, label):
    if not ok:
        raise SystemExit('FAIL ' + label)
    print('PASS', label)


def cert(path):
    result = android('apksigner.bat', 'verify', '--print-certs', path)
    return next(line for line in result.splitlines() if 'certificate SHA-256 digest:' in line)


def metadata(path):
    result = android('aapt.exe', 'dump', 'badging', path)
    return [line for line in result.splitlines()
            if line.startswith(('package:', 'uses-permission:', 'sdkVersion:', 'targetSdkVersion:'))]


check(hashlib.sha256(baseline.read_bytes()).hexdigest() ==
      '20ee3e122527b15922f1748e11f6113d648eaf47cf39b292846bec8ac9c6afb0', 'pinned baseline')
check(cert(baseline) == cert(release), 'same signer')
check(metadata(baseline) == metadata(release), 'same identity, SDK and permissions')
manifest = android('aapt.exe', 'dump', 'xmltree', release, 'AndroidManifest.xml')
# aapt prints both the decoded and raw value on one attribute line.
lines = manifest.splitlines()
refs = [i for i, line in enumerate(lines) if 'dev.guardme.replay' in line]
check('E: instrumentation' not in manifest and len(refs) == 1 and
      'E: package ' in lines[refs[0] - 1] and
      manifest.index('E: queries') < manifest.index('dev.guardme.replay') <
      manifest.index('E: application'),
      'harness named only for package visibility')
with ZipFile(baseline) as old, ZipFile(release) as new:
    check({n for n in old.namelist() if n.startswith('assets/')} ==
          {n for n in new.namelist() if n.startswith('assets/')}, 'asset inventory')
    forbidden = (b'dev/guardme/replay', b'GuardME66', b'completionOnly',
                 b'REPLAY_TICKET', b'beginControlledDrill', b'confirmControlledDrill')
    for name in new.namelist():
        data = new.read(name)
        if any(marker in data for marker in forbidden):
            raise SystemExit('Unexpected test code in ' + name)
    print('PASS no replay or drill entry point markers')
    dex = b''.join(new.read(n) for n in new.namelist() if n.endswith('.dex'))
    check(all(s in dex for s in [b'fallSessionId', b'confirmLiveFall', b'dev.guardme.replay']),
          'native fall gate, explicit opt-in and replay denylist')
    for name in new.namelist():
        if name.endswith('/libapp.so'):
            data = new.read(name)
            check(b'confirmLiveFall' in data and b'fallSessionId' in data and
                  b'AI Guardian Status' in data, name + ' live fall and Guardian UI')
