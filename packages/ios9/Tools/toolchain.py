#!/usr/bin/env python3
"""Package a local iOS SDK and verified armv7 tools for a development device."""

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


bigboss = "http://apt.thebigboss.org/repofiles/cydia/debs2.0/"
packages = {
    "llvm-clang32_3.7.1-2.deb": "5039cdce59d916fd7d1072ea96d16344962dfbe52f008d8b7cd4e8ccc3c71bf0",
    "cctools_895.deb": "09debe36e1d3655a8504492d3a3b949a622291f5d9ae781089e1264123f88e24",
    "ld64_274.2.deb": "dccc86ea4fbda4bf2c9a267257617088fc5f57925313549cb20947daa82f613c",
    "ldid.deb": "778301af4f6a6f0fc2c5f05314cc8e36075466ab67059f5c1e6198d36cf8dcd3",
}


def digest(path):
    with path.open("rb") as f:
        h = hashlib.sha256()
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def unpack(name, expected, options, dest):
    deb = options.cache / name
    if not deb.exists() and options.fetch:
        # The old repositories serve HTTP. Never unpack a file before comparing
        # its digest to this independent, pinned manifest.
        url = bigboss + name if name != "ldid.deb" else "https://apt.saurik.com/debs/ldid_1:1.2.1_iphoneos-arm.deb"
        part = deb.with_suffix(".deb.part")
        subprocess.run(["curl", "--fail", "--location", "--proto", "=http,https", "--retry", "2",
                        "--max-time", "180", "--output", part, url], check=True)
        if digest(part) != expected:
            raise SystemExit("Unexpected download SHA-256 for " + name)
        part.rename(deb)
    if not deb.is_file():
        raise SystemExit(f"Missing {deb}. Supply the archived package or use --fetch.")
    if digest(deb) != expected:
        raise SystemExit("Unexpected local package SHA-256 for " + name)
    subprocess.run(["dpkg-deb", "--extract", deb, dest], check=True)


def main():
    theos = Path(os.environ.get("THEOS", Path.home() / "theos"))
    build = Path(os.environ.get("OC9_BUILD", Path(__file__).resolve().parents[1] / "build"))
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("version", choices=("6", "9"))
    cli.add_argument("--sdk", type=Path, default=theos / "sdks/iPhoneOS9.3.sdk")
    cli.add_argument("--cache", type=Path, default=build / "developer-packages")
    cli.add_argument("--fetch", action="store_true", help="download missing packages and verify their pinned hashes")
    cli.add_argument("--out", type=Path, default=build / "device-tools")
    args = cli.parse_args()
    version = args.version + ".0"
    private = Path("System/Library/PrivateFrameworks/UIFoundation.framework")
    required = ("usr/lib/system/liblaunch.tbd", "usr/lib/libSystem.B.tbd", private / "UIFoundation.tbd",
                "System/Library/Frameworks/UIKit.framework/UIKit.tbd", "usr/include/objc/objc.h")
    for path in required:
        if not (args.sdk / path).is_file():
            raise SystemExit(f"Incomplete iPhoneOS 9.3 SDK. Missing {args.sdk / path}")
    args.out.mkdir(parents=True, exist_ok=True)
    args.cache.mkdir(parents=True, exist_ok=True)
    name = "org.opencode9.tools.ios" + args.version
    target = args.out / (name + "_0.1.0_iphoneos-arm.deb")
    if target.exists():
        raise SystemExit(f"Existing package preserved. Choose a fresh --out directory. {target}")
    work = Path(tempfile.mkdtemp(prefix="sdk-", dir=args.out))
    pkg = work / "package"
    system = "/var/mobile/Library/OpenCodeSDK/" + version
    base = pkg / system.lstrip("/")
    tools = work / "archives"
    for package, sha in packages.items():
        unpack(package, sha, args, tools)
    (pkg / "DEBIAN").mkdir(parents=True)
    (pkg / "DEBIAN/control").write_text(f"""Package: {name}
Name: OpenCode development tools for iOS {args.version}
Version: 0.1.0
Description: Private armv7 clang and SDK for local UIKit projects.
Architecture: iphoneos-arm
Maintainer: OpenCode local fork
Section: Development
Depends: firmware (>= {version})
""")
    (base / "bin").mkdir(parents=True)
    for path in ("usr/share/llvm/bin/clang-3.7", "usr/bin/ld", "usr/bin/codesign_allocate"):
        (base / path).parent.mkdir(exist_ok=True, parents=True)
        shutil.copy2(tools / path, base / path)
    shutil.copy2(tools / "usr/bin/ldid", base / "bin/ldid")
    headers = Path("usr/share/llvm/lib/clang/3.7.1/include")
    shutil.copytree(tools / headers, base / headers, symlinks=True)
    for path in ("usr/include", "usr/lib", "System/Library/Frameworks", private):
        shutil.copytree(args.sdk / path, base / "SDK" / path, symlinks=True)
    cc = base / "bin/cc"
    cc.write_text(f"""#!/bin/sh
set -eu
C={system}
export PATH="$C/usr/bin:$PATH"
exec "$C/usr/share/llvm/bin/clang-3.7" -arch armv7 -isysroot "$C/SDK" -B"$C/usr/bin" -miphoneos-version-min={version} -fno-modules -fno-color-diagnostics "$@"
""")
    cc.chmod(0o755)
    subprocess.run(["dpkg-deb", "--root-owner-group", "-Zgzip", "-z3", "--build", pkg, target], check=True)
    print(digest(target), target)


if __name__ == "__main__":
    main()
