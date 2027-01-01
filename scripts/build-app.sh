#!/bin/bash
# 編譯並組成 .app。加上 --mock 會做出測試版（用假的 Soloist）。
# OUT 是輸出資料夾；SIGN_ID 是 Developer ID 憑證，沒給就只做本機簽章。
set -euo pipefail
cd "$(dirname "$0")/.."
source app.env
out=${OUT:-dist}; flags=(); id="$BUNDLE_ID"; scratch=.build
if [[ "${1:-}" == "--mock" ]]; then out=dist/mock; flags=(-Xswiftc -DMOCK_ENGINE); id="$BUNDLE_ID.mock"; scratch=.build/mock; fi
swift build -c release --product BarApp --scratch-path "$scratch" -Xswiftc -Osize ${flags[@]+"${flags[@]}"}
bin=$(swift build -c release --scratch-path "$scratch" --show-bin-path)
app="$out/$APP_NAME.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R lang/*.lproj "$app/Contents/Resources/"
cp "$bin/BarApp" "$app/Contents/MacOS/$APP_NAME"
strip -x "$app/Contents/MacOS/$APP_NAME"
plist="$app/Contents/Info.plist"
/usr/bin/plutil -create xml1 "$plist"
set_key() { /usr/bin/plutil -insert "$1" "$2" "$3" "$plist"; }
set_key CFBundleName -string "$APP_NAME"
set_key CFBundleExecutable -string "$APP_NAME"
set_key CFBundleIdentifier -string "$id"
# 沒有翻譯的系統語言會用英文
set_key CFBundleDevelopmentRegion -string en
set_key CFBundleIconFile -string AppIcon
set_key CFBundlePackageType -string APPL
set_key CFBundleShortVersionString -string "$VERSION"
set_key CFBundleVersion -string "$VERSION"
set_key LSMinimumSystemVersion -string 14.0
set_key LSUIElement -bool true
set_key NSLocalNetworkUsageDescription -string "Lets Spotify on your phone find this Mac and pair with it."
/usr/bin/plutil -insert NSBonjourServices -json '["_spotify-connect._tcp"]' "$plist"
if [[ -n "${SIGN_ID:-}" ]]; then codesign --force --timestamp --options runtime --sign "$SIGN_ID" "$app"
else codesign --force --sign - --options runtime "$app"; fi
du -sh "$app"
