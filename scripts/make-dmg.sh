#!/bin/bash
# 把 app 包成 DMG，打開時有教人拖進「應用程式」的畫面：scripts/make-dmg.sh <app> <dmg>
# 背景用 scripts/dmg-background.swift 畫，圖示的位置寫在 scripts/dmg.py，兩邊要一起改。
set -euo pipefail
cd "$(dirname "$0")/.."
source app.env
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp scripts/dmg-background.swift "$work/main.swift"
swiftc -swift-version 6 -D ICON_TOOL -o "$work/tool" "$work/main.swift" Sources/BarApp/Dog.swift
"$work/tool" "$work"
tiffutil -cathidpicheck "$work/back.png" "$work/back@2x.png" -out "$work/back.tiff" 2>/dev/null
uvx --quiet --from dmgbuild==1.6.5 dmgbuild -s scripts/dmg.py -D app="$1" -D background="$work/back.tiff" "$APP_NAME" "$2"
