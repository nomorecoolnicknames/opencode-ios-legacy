#!/usr/bin/env python3
"""Stage a separate armv7/iOS 6 build with the same OpenCode agent as iOS 9."""

import os
import plistlib
import shutil
import subprocess
from pathlib import Path


root = Path(__file__).resolve().parents[1]
os.chdir(root)
build = Path(os.environ.get("OC9_BUILD", "build")).resolve()
stage = build / "ios6"
out = root / "packages" / "ios6"
out.mkdir(parents=True, exist_ok=True)
env = dict(os.environ, OC9_BUILD=str(build), OC9_BUILD_IOS6="1")
env.setdefault("THEOS", str(Path.home() / "theos"))
subprocess.run(["Tools/prepare.sh"], env=env, check=True)
for folder in ("Sources", "Vendor", "Resources"):
    shutil.copytree(folder, stage / folder, dirs_exist_ok=True, copy_function=shutil.copy2)
shutil.copy2("Makefile", stage)
resources = stage / "Resources"
shutil.copy2(build / "Studio6.generated.html", resources / "Studio.generated.html")

identifier = "org.opencode9.studio.ios6dev"
control = Path("control").read_text()
version = next(s.split()[1] for s in control.splitlines() if s.startswith("Version:"))
# A new RAM staging folder can coexist with earlier packages in the checkout.
# Continue the build counter without replacing any previous archive.
counter = stage / ".theos/packages" / f"{identifier}-{version}"
counter.parent.mkdir(parents=True, exist_ok=True)
previous = int(counter.read_text()) if counter.is_file() else 0
for deb in out.glob(identifier + "_" + version + "-*_iphoneos-arm.deb"):
    number = deb.name.split("_")[1].split("-")[1].split("+")[0]
    if number.isdigit():
        previous = max(previous, int(number))
counter.write_text(str(previous))
info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
info.update(CFBundleIdentifier=identifier, CFBundleExecutable="OpenCode6", CFBundleName="OpenCode6",
            CFBundleDisplayName="OC Build", CFBundleShortVersionString=version,
            CFBundleVersion=str(previous+10), MinimumOSVersion="6.0", UIApplicationExitsOnSuspend=True)
(resources / "Info.plist").write_bytes(plistlib.dumps(info))
signing = plistlib.loads(Path("OpenCode9.entitlements").read_bytes())
signing.update({"application-identifier":identifier, "keychain-access-groups":[identifier]})
(stage / "OpenCode9.entitlements").write_bytes(plistlib.dumps(signing))
control = control.replace("org.opencode9.studio", identifier).replace("iOS 9", "iOS 6")
control = control.replace("firmware (>= 9.0)", "firmware (>= 6.0)")
(stage / "control").write_text(control)

subprocess.run(["make", "-j" + env.get("JOBS", "1"), "OC9_LEGACY_WEB=1", "package"],
               cwd=stage, env=env, check=True)
artifacts = stage / "packages"
# Theos omits the development build identifier for FINALPACKAGE=1.
deb = max((p for p in artifacts.glob(f"{identifier}_{version}*_iphoneos-arm.deb")
           if p.name.split("_")[1].split("-")[0] == version),
          key=lambda path: path.stat().st_mtime_ns)
subprocess.run(["python3", "Tools/package.py", "--ios6", stage, deb], check=True)
for package in (deb, deb.with_suffix(".ipa")):
    with package.open("rb") as src, (out / package.name).open("xb") as dst:
        shutil.copyfileobj(src, dst)
    print(out / package.name)
