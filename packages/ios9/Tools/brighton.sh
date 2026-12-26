#!/usr/bin/env bash
# Launch the stock Brighton GUI on a Debian 12 x86-64 development host.
# Keep the firmware, runtime and loader outside the repository and host /usr.
set -euo pipefail
umask 077
if [[ "$(uname -sm)" != "Linux x86_64" ]]; then
    echo "Use a native Brighton release for this platform." >&2
    exit 2
fi
project="$(cd "$(dirname "$0")/.." && pwd)"
base="${OC9_BRIGHTON_DIR:-}"
if [[ -z "$base" && -r "$project/packages/ios6/brighton-dir.txt" ]]; then
    read -r base < "$project/packages/ios6/brighton-dir.txt"
fi
base="${base:-${OC9_BUILD:-/dev/shm/opencode-$(id -u)}/ios-vm}"
mkdir -p "$base"
cd "$base"
base=$PWD
if [[ ! -O "$base" || ( -S "$base/run/console.sock" && "${1:-}" != --prepare ) ]]; then
    echo "Choose a directory you own and stop any existing headless session first." >&2
    exit 1
fi
mkdir -p cache run home/data state/guests state/cydia
export TMPDIR="$base/run"
exec 9>"$base/run/desktop.lock"
flock -n 9 || { echo "Brighton already running in $base" >&2; exit 1; }

download() {
    local url="$1" digest="$2" file="${1##*/}"
    if [[ ! -f "$file" ]]; then
        curl --fail --location --proto '=https' --retry 2 -o "$file.part" "$url"
        printf '%s  %s\n' "$digest" "$file.part" | sha256sum --check
        mv "$file.part" "$file"
    else
        printf '%s  %s\n' "$digest" "$file" | sha256sum --check
    fi
}

release=Brighton-v2.0.0-stable-linux-x64
bin="$base/desktop-2.0"
if [[ ! -e "$bin/ready" ]]; then
    command -v patchelf >/dev/null || { echo "patchelf is required" >&2; exit 1; }
    download "https://github.com/sqmrak/brighton/releases/download/v2.0.0-stable/$release.tar.gz" 35ab25feac7c93ee4755550e812231e1776e853d64224157dc15628b9c33dc1a
    mkdir -p "$bin/runtime" "$bin/vendor"
    tar -xf "$release.tar.gz" -C "$bin/vendor"
    vendor="$bin/vendor/$release"
    while read -r sha deb; do
        download "https://deb.debian.org/debian/pool/main/$deb" "$sha"
        dpkg-deb --extract "${deb##*/}" "$bin/sysroot"
    done <<'PACKAGES'
81535f3c2c0efc732965907c8749103a0a26377c761622c9ce39b4c92dcde52f u/util-linux/libblkid1_2.41.5-0+deb13u1_amd64.deb
b59b0625cd1a791375d40dab23a4d5d3d0641e3d0a773501becdc3725b7f99cf g/glibc/libc6_2.41-12+deb13u5_amd64.deb
3c71917b490d1a17aed43196a2787a256ecf060526cdb20216a74bedc061b150 g/gcc-14/libgcc-s1_14.2.0-19_amd64.deb
e2baf92c57d1db1753e5781a61450d9a01e7833c7bd2dfe87776a6811c11ecc2 g/glib2.0/libglib2.0-0t64_2.84.4-3~deb13u5_amd64.deb
6d00f45f2e80e078e906e3eedecd3ba6913e39fef49bff361ee583f17f00ec05 u/util-linux/libmount1_2.41.5-0+deb13u1_amd64.deb
ab1fa05837aa7a92aae748fd07a18a35f7d18bb4a71c4724fe2bbf0e32089de0 g/gcc-14/libstdc++6_14.2.0-19_amd64.deb
PACKAGES
    libs="$bin/sysroot/usr/lib/x86_64-linux-gnu"
    for item in data lib; do
        ln -sfn "$vendor/$item" "$bin/$item"
    done
    for item in "$vendor/runtime/"*; do
        case "${item##*/}" in brighton-desktop|BrightonIOSPrep|BrightonDiskTool) continue ;; esac
        ln -sfn "$item" "$bin/runtime/${item##*/}"
    done
    for item in brighton runtime/brighton-desktop runtime/BrightonIOSPrep runtime/BrightonDiskTool; do
        cp -p "$vendor/$item" "$bin/$item"
        patchelf --set-interpreter "$libs/ld-linux-x86-64.so.2" --force-rpath \
            --set-rpath "$libs:$vendor/lib:$vendor/runtime" "$bin/$item"
        if [[ "$item" != brighton ]]; then
            patchelf --add-needed "$libs/libstdc++.so.6" "$bin/$item"
        fi
    done
    touch "$bin/ready"
fi
if [[ "${1:-}" == --prepare ]]; then
    printf 'Brighton is ready in %s\n' "$bin"
    exit 0
fi
if [[ -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
    echo "Launch from a graphical desktop session." >&2
    exit 1
fi
export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"
export HOME="$base/home" XDG_CACHE_HOME="$base/cache" XDG_DATA_HOME="$base/home/data"
if [[ -n "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
    export GDK_BACKEND="${GDK_BACKEND:-x11}" XDG_RUNTIME_DIR="$base/run"
else
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-$base/run}"
fi
export BRIGHTON_DATA_DIR="$base/state/guests" BRIGHTON_RUNTIME_DIR="$bin/runtime"
export BRIGHTON_CYDIA_CACHE="$base/state/cydia"
studio="$base/state/profiles/studio/10B500"
if [[ -f "$studio/kernel.macho" && -f "$studio/tree.bin" && -f "$studio/disk.hfs" ]]; then
    export BRIGHTON_GUEST_DIR="${BRIGHTON_GUEST_DIR:-$studio}"
fi
export LIBGL_ALWAYS_SOFTWARE="${LIBGL_ALWAYS_SOFTWARE:-1}" LP_NUM_THREADS="${LP_NUM_THREADS:-2}"
export MESA_SHADER_CACHE_DISABLE=true PYTHONDONTWRITEBYTECODE=1
exec "$bin/brighton" "$@"
