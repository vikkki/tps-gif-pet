#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
bash stage-skins.sh build/Skins
compiler=(swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-cache-path build/module-cache)
for name in Behavior Anchor Telemetry GIF; do
    source="$name"
    if [[ "$name" == GIF ]]; then source=GIFClip; fi
    "${compiler[@]}" "Sources/$source.swift" "Tests/${name}Tests.swift" -o "build/${name}Tests"
    "./build/${name}Tests"
done
if [[ "${1:-}" == "--gui" ]]; then
    "${compiler[@]}" Sources/{Behavior,GIFClip,Overlay,Settings}.swift Tests/DisplayTests.swift -o build/DisplayTests
    ./build/DisplayTests
fi
