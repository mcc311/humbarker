#!/bin/bash
# 從 Sources/BarApp/Dog.swift 重畫 app 圖示，存成 Resources/AppIcon.icns。改了狗的樣子才需要跑。
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'S'
import AppKit
let appName = ""
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let picture = Dog.render(size * scale, size * scale, units: 1024) { Dog.icon() }
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try picture.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]).appending(path: name))
    }
}
S
mkdir -p "$work/AppIcon.iconset" Resources
swiftc -swift-version 6 -D ICON_TOOL -o "$work/tool" "$work/main.swift" Sources/BarApp/Dog.swift
"$work/tool" "$work/AppIcon.iconset"
iconutil -c icns -o Resources/AppIcon.icns "$work/AppIcon.iconset"
