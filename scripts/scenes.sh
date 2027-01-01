#!/bin/bash
# 用測試版 app 走過每個狀態並各存一張圖：[APP_LANG=de] scripts/scenes.sh 輸出資料夾 [--dark | --memory]
set -euo pipefail
cd "$(dirname "$0")/.."
source app.env
out="$1"; mkdir -p "$out"; id="$BUNDLE_ID.mock"
support="$HOME/Library/Application Support/$id"
clean() { pkill -f "$id/builds/" || true; rm -rf "$support" "$HOME/Library/Caches/$id"; defaults delete "$id" 2>/dev/null || true; }
clean; trap clean EXIT
work=$(mktemp -d)
sed "s/^BUILT = 0/BUILT = $(date +%s)/" Tests/BarCoreTests/Fixtures/mock_soloist.py > "$work/soloist"
chmod +x "$work/soloist"; tar -czf "$work/a.tar.gz" -C "$work" soloist
mkdir -p "$support/data"
cat > "$work/cover.swift" <<'S'
import AppKit
let size = NSSize(width: 300, height: 300), image = NSImage(size: size)
image.lockFocus()
NSGradient(colors: [NSColor(srgbRed: 0.2, green: 0.08, blue: 0.35, alpha: 1), NSColor(srgbRed: 0.95, green: 0.35, blue: 0.3, alpha: 1), NSColor(srgbRed: 1, green: 0.75, blue: 0.4, alpha: 1)])!.draw(in: NSRect(origin: .zero, size: size), angle: -70)
NSColor(srgbRed: 1, green: 0.9, blue: 0.7, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: 95, y: 70, width: 110, height: 110)).fill()
image.unlockFocus()
try! NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
S
swift "$work/cover.swift" "$work/cover.png"
echo "{\"logged_in\": false, \"cover\": \"file://$work/cover.png\", \"suffix\": \" — 一個很長很長的歌名用來檢查換行和截斷 (feat. Somebody Else) [Remastered 2026]\"}" > "$support/data/mock.json"
[[ "${2:-}" == "--dark" ]] && export MOCK_DARK=1
if [[ "${2:-}" == "--memory" ]]; then # 已經設定好的狀態，只量記憶體
  export MOCK_DAILY=1; built=$(date +%s); dir="$support/builds/2.1.0-$built"
  mkdir -p "$dir"; cp "$work/soloist" "$dir/"; echo k > "$support/data/key"; touch "$support/key-saved" "$support/paired"
  echo "{\"version\": \"2.1.0\", \"built\": $((built - 978307200))}" > "$support/build.json"
  echo "{\"cover\": \"file://$work/cover.png\", \"suffix\": \" — 一個很長很長的歌名用來檢查跑馬燈 (feat. Somebody Else)\"}" > "$support/data/mock.json"
  echo '{"clientID": "mock", "refreshToken": "r"}' > "$support/account.json"
fi
MOCK_COVER="$work/cover.png" MOCK_ARCHIVE="$work/a.tar.gz" MOCK_SCENES="$out" "dist/mock/$APP_NAME.app/Contents/MacOS/$APP_NAME" -AppleLanguages "(${APP_LANG:-zh-Hant})"
