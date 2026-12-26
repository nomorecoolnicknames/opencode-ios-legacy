#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export OC9_BUILD="${OC9_BUILD:-$PWD/build}"
mkdir -p "$OC9_BUILD/deps"
Tools/transport.sh
if ! cmp -s Engine/package-lock.json "$OC9_BUILD/deps/installed.lock" || [[ ! -x "$OC9_BUILD/deps/node_modules/.bin/esbuild" ]]; then
    cp Engine/package{,-lock}.json "$OC9_BUILD/deps/"
    (cd "$OC9_BUILD/deps" && npm ci --no-fund --no-audit --ignore-scripts --include=optional)
    cp Engine/package-lock.json "$OC9_BUILD/deps/installed.lock"
fi
node Tools/bundle.mjs
pack="$OC9_BUILD/oc9-pack"
for source in Tools/compile.c Vendor/QuickJS/*; do
    if [[ ! -x "$pack" || "$source" -nt "$pack" ]]; then
        /usr/bin/cc -std=gnu11 -O1 -D_GNU_SOURCE -DNDEBUG -IVendor/QuickJS -o "$pack" \
            Tools/compile.c Vendor/QuickJS/{quickjs,libregexp,libunicode,dtoa}.c -lm -pthread -ldl
        break
    fi
done
"$pack" "$OC9_BUILD/engine.js" Resources/agent.generated.bin
