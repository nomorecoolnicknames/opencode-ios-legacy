#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export THEOS="${THEOS:-$HOME/theos}"
make -j"${JOBS:-1}" package
package="$(python3 -c 'from pathlib import Path; print(max(Path("packages").glob("org.opencode9.studio_*_iphoneos-arm.deb"),key=lambda p:p.stat().st_mtime_ns))')"
python3 Tools/package.py "$package"
