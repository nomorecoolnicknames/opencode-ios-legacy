#!/bin/sh
# Invoked with fixed arguments from the app. No generated shell scripts or Makefiles.
set -eu
src=$1
app=$2
cc=$3
sign=$4
if [ ! -x "$cc" ]; then
    echo "Missing compiler wrapper $cc. Install the armv7 compiler and iOS SDK first." >&2
    exit 69
fi
if [ ! -x "$sign" ]; then
    echo "Missing signing utility $sign" >&2
    exit 69
fi
cd "$src"
set --
for file in ./*.m ./*.c; do
    if [ -f "$file" ]; then set -- "$@" "$file"; fi
done
if [ "$#" -eq 0 ]; then
    echo "No Objective-C or C files in project" >&2
    exit 65
fi
"$cc" -fobjc-arc -fblocks -Wall -Os -I. "$@" -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore -o "$app/Studio"
for file in ./*.json ./*.txt; do
    if [ -f "$file" ]; then cp "$file" "$app/"; fi
done
chmod 755 "$app/Studio"
"$sign" -S "$app/Studio"
echo "Studio.app · armv7 · signed"
