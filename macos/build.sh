#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${PET_APP_OUTPUT:-Codex TPS Pet.app}"
bundle="$app/Contents"
resources="$bundle/Resources"
mkdir -p "$bundle/MacOS" "$resources/Skins" build/Pet.iconset
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -O \
    -module-cache-path build/module-cache Sources/*.swift -o build/CodexTPSPet
cp Info.plist "$bundle/"
bash stage-skins.sh "$resources/Skins"
cp ../LICENSE "$resources/LICENSE-upstream.txt"
cp Resources/NOTICE.txt "$resources/"
mkdir -p "$resources/zh-Hans.lproj"
plutil -lint Resources/zh-Hans.lproj/Localizable.strings
cp Resources/zh-Hans.lproj/Localizable.strings "$resources/zh-Hans.lproj/"
if [[ ! -f "$resources/Pet.icns" || Resources/Skins/toontail.gif -nt "$resources/Pet.icns" ]]; then
  for size in 16 32 128 256 512; do
    for factor in 1 2; do
        px=$((size * factor))
        suffix=""
        if [[ "$factor" == 2 ]]; then suffix="@2x"; fi
        sips --setProperty format png --resampleHeightWidthMax "$px" --padToHeightWidth "$px" "$px" \
            Resources/Skins/toontail.gif --out "build/Pet.iconset/icon_${size}x${size}${suffix}.png" >/dev/null
    done
  done
  iconutil --convert icns build/Pet.iconset --output "$resources/Pet.icns"
fi
mv -f build/CodexTPSPet "$bundle/MacOS/CodexTPSPet"
plutil -lint "$bundle/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"
