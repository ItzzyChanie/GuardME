"""Inspect a local Android candidate without printing credentials or opening the app."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import zipfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-tools", type=Path, required=True)
    parser.add_argument("--apk", type=Path, default=Path("build/app/outputs/flutter-apk/app-release.apk"))
    parser.add_argument("--config", type=Path, default=Path("guardme.local.json"))
    parser.add_argument("--public", action="store_true", help="Also reject debug signers and example application IDs")
    args = parser.parse_args()
    failures = []

    def check(name, ok):
        print("PASS" if ok else "FAIL", name)
        if not ok:
            failures.append(name)

    def android(tool, *flags):
        suffix = (".bat" if tool == "apksigner" else ".exe") if os.name == "nt" else ""
        return subprocess.check_output(
            [str(args.build_tools / (tool + suffix)), *flags, str(args.apk)],
            text=True, encoding="utf-8", errors="replace",
        )

    print("APK SHA-256", hashlib.sha256(args.apk.read_bytes()).hexdigest())
    cert = android("apksigner", "verify", "--print-certs")
    metadata = android("aapt", "dump", "badging")
    package = re.search(r"^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", metadata, re.M)
    if not package:
        raise SystemExit("Cannot identify application and version")
    app, code, version = package.groups()
    print("Package", app, version, "build", code)
    check("Signature verified", "certificate SHA-256 digest:" in cert)
    check("Debugging disabled", "application-debuggable" not in metadata)
    check("Launcher activity", "launchable-activity:" in metadata)
    config = json.loads(args.config.read_text(encoding="utf-8-sig"))
    keys = [config.get(k, "").strip().encode() for k in ("GEOAPIFY_API_KEY", "OPENROUTESERVICE_API_KEY")]
    with zipfile.ZipFile(args.apk) as apk:
        names = apk.namelist()
        check("Archive integrity", apk.testzip() is None)
        check("No local config or keystore files", not any(
            Path(n).name.lower() in {"guardme.local.json", "key.properties", "local.properties"}
            or n.lower().endswith((".jks", ".keystore")) for n in names
        ))
        check("Brand asset", "assets/flutter_assets/assets/guardme-logo.png" in names)
        libs = [n for n in names if re.fullmatch("lib/[^/]+/libapp.so", n)]
        check("ARM64 application", "lib/arm64-v8a/libapp.so" in libs)
        for name in libs:
            data = apk.read(name)
            check(name + " configured map providers", all(k and k in data for k in keys))
            check(name + " no map timing marker", b"GMPerf" not in data)
    for label, ok in [
        ("Non-debug signing identity", "Android Debug" not in cert),
        ("Non-example package", not app.startswith("com.example.")),
    ]:
        if args.public:
            check(label, ok)
        elif not ok:
            print("PUBLIC RELEASE BLOCKED", label)
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
