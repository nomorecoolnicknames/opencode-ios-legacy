#!/usr/bin/env bash
# Install only on a device whose SSH target the owner supplies.
set -euo pipefail
cd "$(dirname "$0")/.."
action="${1:-check}"
target="${2:?use Tools/device.sh check|install|smoke user@host [port]}"
port="${3:-22}"
[[ "$target" != -* && "$port" =~ ^[0-9]+$ ]] || exit 2
remote() {
  ssh -p "$port" -o ConnectTimeout=8 -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa "$target" "$@"
}
check() {
  remote 'uname -m
for p in /var/mobile/Library/OpenCodeSDK/9.0/bin/cc /var/mobile/Library/OpenCodeSDK/9.0/bin/ldid /var/mobile/toolchain/bin/cc /var/mobile/toolchain/SDK/System/Library/Frameworks/UIKit.framework /usr/bin/ldid /usr/bin/appinst /Applications/OpenCode9.app/OpenCode9; do
  if test -e "$p"; then echo "present  $p"; else echo "absent   $p"; fi
done
dpkg-query -W org.opencode9.studio 2>/dev/null || true
df -h /var/mobile'
}
case "$action" in
  check) check ;;
  install)
    package="$(python3 -c 'from pathlib import Path; print(max(Path("packages").glob("org.opencode9.studio_*_iphoneos-arm.deb"),key=lambda p:p.stat().st_mtime_ns))')"
    digest="$(sha256sum "$package" | cut -d' ' -f1)"
    deb="/tmp/oc9-${digest:0:16}.deb"
    remote "umask 077; cat > '$deb'" < "$package"
    received="$(remote "cat '$deb'" | sha256sum | cut -d' ' -f1)"
    [[ "$digest" == "$received" ]] || { echo "Package readback failed" >&2; exit 1; }
    remote "dpkg -i '$deb'"
    remote 'if command -v uicache >/dev/null; then uicache; fi'
    check ;;
  smoke)
    remote 'set -e
base=/Applications/OpenCode9.app
work=$(mktemp -d /var/mobile/oc9-check.XXXXXX)
mkdir "$work/Sources" "$work/Studio.app"
cp "$base/Starter.txt" "$work/Sources/main.m"
root=/var/mobile/Library/OpenCodeSDK/9.0
if ! test -x "$root/bin/cc"; then root=/var/mobile/toolchain; fi
sign="$root/bin/ldid"
if ! test -x "$sign"; then sign=/usr/bin/ldid; fi
export PATH="$root/bin:$root/usr/bin:$PATH"
/bin/sh "$base/BuildProject.sh" "$work/Sources" "$work/Studio.app" "$root/bin/cc" "$sign"
test -s "$work/Studio.app/Studio"
echo "Compilation output: $work/Studio.app/Studio"' ;;
  *) echo 'Expected check, install or smoke' >&2; exit 2 ;;
esac
