#!/usr/bin/env python3
"""Verify the actual armv7 Debian payload and export the same signed files as an IPA."""

import argparse
import hashlib
import io
import json
import plistlib
import struct
import subprocess
import tarfile
import zipfile
from pathlib import Path


def check_executable(data, version):
    magic, cpu, subtype, kind, count, size, flags = struct.unpack_from("<7I", data)
    if (magic, cpu, subtype, kind) != (0xfeedface, 12, 9, 2):
        raise ValueError("Expected armv7 Mach-O executable")
    pos = 28
    minimum = None
    signed = False
    for _ in range(count):
        cmd, length = struct.unpack_from("<II", data, pos)
        if length < 8 or pos + length > 28 + size:
            raise ValueError("Malformed Mach-O load command")
        if cmd == 0x25:
            minimum, = struct.unpack_from("<I", data, pos + 8)
        if cmd == 0x1d:
            start, n = struct.unpack_from("<II", data, pos + 8)
            signed = n > 8 and start+n <= len(data) and data[start:start+4] == b"\xfa\xde\x0c\xc0"
        pos += length
    if not signed or minimum != (version << 16):
        raise ValueError("Missing signature or incorrect minimum iOS")
    if b"_clock_gettime\x00" in data:
        raise ValueError("A clock_gettime import will break legacy iOS")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("deb", type=Path)
    parser.add_argument("--ios6", type=Path, help="directory with prepared iOS 6 resources")
    args = parser.parse_args()
    deb = args.deb
    version = 6 if args.ios6 else 9
    executable = f"OpenCode{version}"
    root = args.ios6 or Path(__file__).resolve().parents[1]
    identifier = "org.opencode9.studio.ios6dev" if args.ios6 else "org.opencode9.studio"
    raw = subprocess.check_output(["dpkg-deb", "--fsys-tarfile", deb])
    files = {}
    prefix = f"Applications/{executable}.app/"
    with tarfile.open(fileobj=io.BytesIO(raw)) as tar:
        for member in tar:
            if not member.isfile():
                continue
            path = member.name.removeprefix("./")
            if not path.startswith(prefix) or ".." in Path(path).parts:
                raise ValueError("Unexpected payload entry " + path)
            files[path[len(prefix):]] = tar.extractfile(member).read()
    info = plistlib.loads(files["Info.plist"])
    if info["CFBundleIdentifier"] != identifier or info["CFBundleExecutable"] != executable:
        raise ValueError("Incorrect application identifier")
    if info["MinimumOSVersion"] != f"{version}.0":
        raise ValueError("Incorrect application deployment target")
    check_executable(files[executable], version)
    for name in ("Studio.generated.html", "agent.generated.bin", "catalog.generated.json",
                 "Notices.generated.txt", "Transport.generated.txt", "cacert.generated.pem", "Starter.txt", "BuildProject.sh", "Icon76.png", "Icon76@2x.png"):
        if files[name] != (root / "Resources" / name).read_bytes():
            raise ValueError("Stale resource " + name)
    catalog = json.loads(files["catalog.generated.json"])
    print(f"armv7, iOS {version}.0, signature present,", len(catalog), "provider entries including custom API types")
    target = deb.with_suffix(".ipa")
    with zipfile.ZipFile(target, "w", compression=zipfile.ZIP_DEFLATED) as out:
        for path, data in files.items():
            entry = zipfile.ZipInfo(f"Payload/{executable}.app/" + path)
            entry.create_system = 3
            entry.external_attr = (0o100755 if path == executable else 0o100644) << 16
            out.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(target) as ipa:
        if ipa.testzip() is not None or ipa.read(f"Payload/{executable}.app/{executable}") != files[executable]:
            raise ValueError("IPA verification failed")
    for path in (deb, target):
        print(hashlib.sha256(path.read_bytes()).hexdigest(), path)


if __name__ == "__main__":
    main()
