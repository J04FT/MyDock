#!/bin/bash
# Builds MyDock, puts it in your Applications folder and opens it. Run with:  bash build.sh
set -e
cd "$(dirname "$0")"
# Remember where this folder is, so MyDock's Update button can rebuild from it.
defaults write com.j04ft.mydock sourceFolder "$(pwd)"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift isn't installed yet. A box will pop up asking to install the Command Line Tools."
  echo "Click Install, wait for it to finish, then run  bash build.sh  again."
  xcode-select --install || true
  exit 1
fi

APP="build/MyDock.app"
INSTALLED="/Applications/MyDock.app"
OLD_COPY="$HOME/Applications/MyDock.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "Building..."
# Builds for this Mac's chip (Apple silicon or Intel).
ARCH="$(uname -m)"
swiftc -O -parse-as-library -target "$ARCH-apple-macos14.0" \
  Sources/*.swift -o "$APP/Contents/MacOS/MyDock"

# Sign the app with a "MyDock Signing" certificate that this script makes on your own Mac
# (it never leaves your Mac and has no personal details in it). Using the same certificate
# every time means macOS sees each new build as the same app, so permissions you've
# given it (Accessibility, Automation, Calendars...) stay switched on after updates.
CERT="MyDock Signing"
if ! security find-identity -v -p codesigning | grep -q "$CERT"; then
  echo ""
  echo "One-time setup: making a signing certificate for MyDock."
  echo "macOS may ask for your Mac login password to trust it. That's expected."
  TMP="$(mktemp -d)"
  cat > "$TMP/cert.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = MyDock Signing
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" >/dev/null 2>&1
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$CERT" -out "$TMP/cert.p12" -passout pass:mydock >/dev/null 2>&1
  security import "$TMP/cert.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
    -P mydock -T /usr/bin/codesign >/dev/null 2>&1 || true
  security add-trusted-cert -r trustRoot -p codeSign \
    -k "$HOME/Library/Keychains/login.keychain-db" "$TMP/cert.pem" || true
  rm -rf "$TMP"
fi

if security find-identity -v -p codesigning | grep -q "$CERT" \
   && codesign --force --sign "$CERT" "$APP" >/dev/null 2>&1; then
  echo "Signed with your MyDock certificate (permissions will stick between updates)."
else
  # Couldn't use the certificate, so sign the simple way. The app still works,
  # but macOS may ask for permissions again after each update.
  codesign --force --sign - "$APP" >/dev/null 2>&1
  echo "Note: couldn't use the MyDock certificate, so permissions may need turning on again."
fi

# Puts the new copy in /Applications (works for admin users without a password).
# If /Applications isn't writable, falls back to ~/Applications and says so.
install_app() {
  if [ -w /Applications ] && rm -rf "$INSTALLED" 2>/dev/null && ditto "$APP" "$INSTALLED" 2>/dev/null; then
    rm -rf "$OLD_COPY"   # no second copy left behind in ~/Applications
  else
    echo "Note: couldn't write to /Applications, so MyDock is going in ~/Applications instead."
    INSTALLED="$OLD_COPY"
    mkdir -p "$HOME/Applications"
    rm -rf "$INSTALLED"
    ditto "$APP" "$INSTALLED"
  fi
  touch "$INSTALLED"   # makes Finder pick up the new icon
  # Remember where it is, so Check for Updates reopens this copy.
  defaults write com.j04ft.mydock installedAppPath "$INSTALLED"
}

# Started from MyDock's own Update button: just put the new copy in place.
# MyDock then reopens itself (more reliable than closing it from here).
if [ -n "$MYDOCK_UPDATER" ]; then
  install_app
  echo "Installed. MyDock is reopening itself now."
  exit 0
fi

# Now the new version is ready, stop the old one. The note below tells it to leave the
# Apple Dock hidden as it quits: putting the Apple Dock back (and hiding it again a
# moment later) restarts it, and a restarted Dock pops open every minimised window.
defaults write com.j04ft.mydock keepDockHiddenOnQuit -bool true
pkill -x MyDock 2>/dev/null || true
for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -x MyDock >/dev/null || break; sleep 0.5; done
defaults delete com.j04ft.mydock keepDockHiddenOnQuit 2>/dev/null || true

# Put a copy in your Applications folder so you can open it from
# Spotlight, Launchpad or Finder like any other app.
install_app

echo "Done. MyDock is in your Applications folder and is opening now."
echo "Open it again any time (Spotlight: type MyDock) to see its settings."
open "$INSTALLED"
