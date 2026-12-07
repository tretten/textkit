#!/bin/bash
# Релиз TextKit: сборка с Developer ID → DMG → нотаризация → appcast для Sparkle.
# Публикует на GitHub только с --publish; без флага печатает команду публикации.
#
#   TEXTKIT_SIGN_ID="Developer ID Application: …" ./release.sh
#   TEXTKIT_SIGN_ID="…" TEXTKIT_NOTES=notes.md ./release.sh --publish
#
# Перед релизом подними CFBundleVersion и CFBundleShortVersionString в build-app.sh: Sparkle
# сравнивает CFBundleVersion, и без роста номера установленные копии обновления не увидят.
# Приватный EdDSA-ключ берётся из связки ключей (generate_keys --account textkit).
set -euo pipefail
cd "$(dirname "$0")"
: "${TEXTKIT_SIGN_ID:?укажи TEXTKIT_SIGN_ID=\"Developer ID Application: …\"}"
NOTARY_PROFILE="${TEXTKIT_NOTARY_PROFILE:-screenkit}"
REPO="tretten/textkit"

OUT="$(pwd -P)/build/release"
APP="$OUT/TextKit.app"
UPDATES="$OUT/updates"   # только DMG и appcast.xml: generate_appcast берёт всё из этой папки
rm -rf "$OUT"
mkdir -p "$UPDATES"

TEXTKIT_RELEASE=1 TEXTKIT_BUILD_APP="$APP" ./build-app.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
TAG="v$VERSION"
# Забытый бамп версии: тег уже есть → релиз упадёт на gh или клиенты не увидят обновления.
if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  echo "✗ $TAG уже опубликован: подними CFBundleVersion/CFBundleShortVersionString в build-app.sh"; exit 1
fi
DMG="$UPDATES/TextKit.dmg"

STAGE="$OUT/dmg-stage"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/TextKit.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname TextKit -srcfolder "$STAGE" -format UDZO -ov "$DMG"
rm -rf "$STAGE"
codesign --force --sign "$TEXTKIT_SIGN_ID" --timestamp "$DMG"

# notarytool может вернуть 0 и при отказе, поэтому смотрим на статус.
NOTARY="$(xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait)"
echo "$NOTARY"
grep -q "status: Accepted" <<<"$NOTARY" || { echo "✗ нотаризация не прошла, причина: xcrun notarytool log <id выше> --keychain-profile $NOTARY_PROFILE"; exit 1; }
xcrun stapler staple "$DMG"

# Appcast — после staple: подпись EdDSA считается по итоговому файлу.
vendor/sparkle/bin/generate_appcast --account textkit \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" "$UPDATES"

PUBLISH=(gh release create "$TAG" -R "$REPO" --title "TextKit $VERSION"
         --notes-file "${TEXTKIT_NOTES:-notes.md}" "$DMG" "$UPDATES/appcast.xml")
echo "✓ $TAG: $DMG + $UPDATES/appcast.xml"
if [ "${1:-}" = "--publish" ]; then
  [ -f "${TEXTKIT_NOTES:-}" ] || { echo "✗ для --publish нужен TEXTKIT_NOTES=файл с описанием релиза"; exit 1; }
  "${PUBLISH[@]}"
else
  echo "Публикация (не запускалась):"
  printf ' %q' "${PUBLISH[@]}"; echo
fi
