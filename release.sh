#!/bin/bash
# Makes a zip of MyDock you can share, in build/release/. Run with:  bash release.sh
# The app works on both Apple silicon and Intel Macs. It's signed "ad-hoc" (no Apple
# developer account), so the first time someone opens it, macOS will block it once:
# see "Installing the prebuilt app" in README.md.
set -e
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift isn't installed. Run  xcode-select --install  first."
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)"
OUT="build/release"
APP="$OUT/MyDock.app"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "Building MyDock $VERSION for Apple silicon and Intel..."
for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -target "$ARCH-apple-macos14.0" \
    Sources/*.swift -o "$OUT/MyDock-$ARCH"
done
lipo -create "$OUT/MyDock-arm64" "$OUT/MyDock-x86_64" -output "$APP/Contents/MacOS/MyDock"
rm "$OUT/MyDock-arm64" "$OUT/MyDock-x86_64"

# Remove Finder notes and other extras so nothing from this Mac ends up in the zip.
xattr -cr "$APP"
codesign --force --sign - "$APP"

ZIP="$OUT/MyDock-$VERSION.zip"
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"

# A disk image with an Applications shortcut to drag onto (like MyNotch's)
DMGDIR="$OUT/dmg"
mkdir -p "$DMGDIR"
cp -R "$APP" "$DMGDIR/"
ln -s /Applications "$DMGDIR/Applications"
hdiutil create -volname "MyDock" -srcfolder "$DMGDIR" -ov -format UDZO "$OUT/MyDock-$VERSION.dmg" >/dev/null
rm -rf "$DMGDIR"

echo "Done:"
echo "  $ZIP"
echo "  $OUT/MyDock-$VERSION.dmg"
echo "Upload both to a new Release on GitHub (Releases > Draft a new release)."
