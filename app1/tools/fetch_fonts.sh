#!/usr/bin/env bash
# Downloads the open-licence (OFL) fonts used by MindFull and enables them in pubspec.yaml.
# Run from the project root:  bash tools/fetch_fonts.sh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assets/fonts
B=https://raw.githubusercontent.com/google/fonts/main/ofl
get() { curl -fsSL -o "assets/fonts/$2" "$B/$1"; echo "ok $2"; }
get 'fraunces/Fraunces%5BSOFT%2CWONK%2Copsz%2Cwght%5D.ttf'        Fraunces-Variable.ttf
get 'fraunces/Fraunces-Italic%5BSOFT%2CWONK%2Copsz%2Cwght%5D.ttf' Fraunces-Italic-Variable.ttf
get 'notoserifdevanagari/NotoSerifDevanagari%5Bwdth%2Cwght%5D.ttf' NotoSerifDevanagari-Variable.ttf
get 'notoserifkannada/NotoSerifKannada%5Bwght%5D.ttf'              NotoSerifKannada-Variable.ttf
# uncomment the fonts block between the markers
sed -i '/# FONTS_BEGIN/,/# FONTS_END/ s/^  # \{0,1\}/  /' pubspec.yaml
sed -i 's/^  FONTS_BEGIN//; s/^  FONTS_END//' pubspec.yaml
echo "Fonts installed. Run: flutter pub get"
