"""Compare a UI-only release with the pinned APK used for device replay."""
import hashlib
from pathlib import Path
import subprocess
import sys
from zipfile import ZipFile

baseline, release, aapt = map(Path, sys.argv[1:])
expected = '8aa074bc5dc61249ffce3e2710f59975a44c34242b5eef5f1ee7e4ce493ae4bb'
if hashlib.sha256(baseline.read_bytes()).hexdigest() != expected:
    raise SystemExit("Unexpected replay target")
print("PASS pinned target")
with ZipFile(baseline) as old, ZipFile(release) as new:
    if set(old.namelist()) != set(new.namelist()):
        raise SystemExit("Package entries changed")
    print("PASS identical package inventory")
    markers = [b'dev.guardme.replay', b'dev/guardme/replay', b'GuardME66',
               b'completionOnly', b'REPLAY_TICKET']
    for name in new.namelist():
        data = new.read(name)
        if any(marker in data for marker in markers):
            raise SystemExit(f"Test marker in {name}")
        if not name.endswith('/libapp.so') and old.read(name) != data:
            raise SystemExit(f"Unexpected change in {name}")
    print("PASS no replay markers")
    print("PASS identical non-Flutter entries including DEX")
manifest = subprocess.check_output(
    [str(aapt), 'dump', 'xmltree', str(release), 'AndroidManifest.xml'])
if b'instrumentation' in manifest.lower() or b'replay' in manifest.lower():
    raise SystemExit("Unexpected replay entry point")
print("PASS no manifest test entry point")
