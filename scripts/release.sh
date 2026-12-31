#!/bin/bash
# 做出可以給別人安裝的 DMG：Developer ID 簽章、Apple 公證、裝訂。不會上傳到 GitHub。
# 第一次要先登入：xcrun notarytool store-credentials notary
# --no-notarize 只簽章，用來先檢查打包。
set -euo pipefail
cd "$(dirname "$0")/.."
source app.env
profile="${NOTARY_PROFILE:-notary}"
# 同名的憑證可能有好幾張，所以用指紋指定。
export SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/{id=$2} END{print id}')}"
: "${SIGN_ID:?找不到 Developer ID Application 憑證}"
export OUT=dist/release
app="$OUT/$APP_NAME.app"; dmg="$OUT/$APP_NAME-$VERSION.dmg"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT

notarize() {
  [[ -n "${skip:-}" ]] && return
  xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --timeout 30m | tee "$work/log"
  grep -q 'status: Accepted' "$work/log"
  xcrun stapler staple "$2"
}
skip=; if [[ "${1:-}" == "--no-notarize" ]]; then skip=1; else xcrun notarytool history --keychain-profile "$profile" >/dev/null; fi

scripts/build-app.sh
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "$work/app.zip"
notarize "$work/app.zip" "$app"

mkdir "$work/disk"
ditto "$app" "$work/disk/$APP_NAME.app"
ln -s /Applications "$work/disk/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$work/disk" -fs HFS+ -format ULMO "$dmg"
codesign --timestamp --sign "$SIGN_ID" "$dmg"
notarize "$dmg" "$dmg"
[[ -n "$skip" ]] || { spctl -a -vv "$app"; spctl -a -vv -t open --context context:primary-signature "$dmg"; }
ls -lh "$dmg"; shasum -a 256 "$dmg"
