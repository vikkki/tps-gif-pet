#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:?Missing skin directory}"
mkdir -p "$destination"
stage() {
    cp -X "$1" "$destination/$2.gif"
    cmp "$1" "$destination/$2.gif"
}

stage ../assets/default.gif gemini
for skin in gpt glm deepseek all4; do
    stage "../assets/skins/$skin.gif" "$skin"
done
for skin in toontail tuxedo; do
    stage "Resources/Skins/$skin.gif" "$skin"
done
