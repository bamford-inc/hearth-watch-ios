#!/bin/zsh
# lay_engine.sh - Hearth Watch (order GCD) [via Ultra]: lay the LGPL engine into Hearth/MPVUI/Libmpv.xcframework.
# The engine is built on alfred-mac by MPVUI 0.10.0's own recipe with Recipe/recipe_lgpl.py applied
# (make build ARGS='--slices ios,isimulator --arch arm64'); its unpacked xcframework stands at $ENGINE.
# The lay refuses any binary whose sha256 is not in Libmpv.sha256, or one that reads -Dgpl=true or libsmbclient.
#   zsh Hearth/MPVUI/lay_engine.sh [<built Libmpv.xcframework>]
set -eu
HERE=${0:A:h}
ENGINE=${1:-/Volumes/AlfredData/build/GCD/out/Libmpv.xcframework}
[ -d "$ENGINE" ] || { echo "FAIL no engine at $ENGINE"; exit 1; }
rm -rf "$HERE/Libmpv.xcframework"
cp -R "$ENGINE" "$HERE/Libmpv.xcframework"
cd "$HERE"
shasum -a 256 -c Libmpv.sha256
for B in Libmpv.xcframework/*/Libmpv.framework/Libmpv; do
  g=$(strings "$B" | grep -c -- -Dgpl=true || true)
  s=$(strings "$B" | grep -c libsmbclient || true)
  [ "$g" = 0 ] && [ "$s" = 0 ] || { echo "FAIL $B: -Dgpl=true $g, libsmbclient $s"; rm -rf Libmpv.xcframework; exit 1; }
done
echo "OK engine laid: -Dgpl=true 0, libsmbclient 0 in each slice"
