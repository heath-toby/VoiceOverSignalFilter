#!/usr/bin/env bash
# Build a Developer-ID-signed, notarized, stapled release of
# VoiceOverSignalFilter.app and package it for distribution. Mirrors
# VOKeyMapper/release.sh, extended for the two-binary + LaunchAgent
# layout this project uses.
#
# Usage:
#   ./release.sh                  # build → sign → notarize → staple → zip
#   ./release.sh --skip-notarize  # build + sign only (local smoke test)
#   ./release.sh --help           # setup instructions
#
# One-time prerequisites:
#   1. "Developer ID Application: <Your Name> (TEAMID)" certificate in the
#      login keychain.
#   2. notarytool credentials stored under a keychain profile name (default
#      "VoiceOverSignalFilter-Notary"; override with NOTARY_PROFILE env var):
#
#        xcrun notarytool store-credentials VoiceOverSignalFilter-Notary \
#            --apple-id "you@example.com" \
#            --team-id  "ABCD123456" \
#            --password "xxxx-xxxx-xxxx-xxxx"
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-0.1.0}"
APP_NAME="VoiceOverSignalFilter.app"
HELPER_BIN="SignalFilterHelper"
WATCHER_BIN="SignalFilterWatcher"
BUNDLE_ID="local.heath-toby.voicesignalfilter"
DISPLAY_NAME="VoiceOver Signal Filter"
ENTITLEMENTS="Signing/VoiceOverSignalFilter.entitlements"
WATCHER_AGENT_LABEL="$BUNDLE_ID.watcher"
WATCHER_AGENT_PLIST="$WATCHER_AGENT_LABEL.plist"

DIST_DIR=".build/dist/VoiceOverSignalFilter-$VERSION"
APP_PATH="$DIST_DIR/$APP_NAME"
ZIP_PATH=".build/dist/VoiceOverSignalFilter-$VERSION.zip"
NOTARY_PROFILE="${NOTARY_PROFILE:-VOKeyMapper-Notary}"

SKIP_NOTARIZE=0
for arg in "$@"; do
    case "$arg" in
        --skip-notarize) SKIP_NOTARIZE=1 ;;
        --help|-h) sed -n '/^# Setup instructions/,$p' "$0"; exit 0 ;;
        *) echo "Unknown arg: $arg" >&2; exit 2 ;;
    esac
done

# --- Locate signing identity -------------------------------------------------

echo "==> Locating Developer ID Application certificate"
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Developer ID Application/ { print $2; exit }')

if [[ -z "$IDENTITY" ]]; then
    cat >&2 <<EOF

ERROR: No "Developer ID Application" certificate found in your keychain.

In Xcode → Settings → Accounts → your Apple ID → Manage Certificates, add a
"Developer ID Application" certificate, then re-run this script.
EOF
    exit 1
fi
echo "    Using identity: $IDENTITY"

# --- Build release binaries -------------------------------------------------

echo "==> swift build -c release"
swift build -c release > /dev/null
BIN_DIR="$(swift build -c release --show-bin-path)"
for bin in "$HELPER_BIN" "$WATCHER_BIN"; do
    [[ -x "$BIN_DIR/$bin" ]] || { echo "Missing $BIN_DIR/$bin" >&2; exit 1; }
done

# --- Assemble bundle --------------------------------------------------------

echo "==> Assembling $APP_PATH"
rm -rf "$DIST_DIR" "$ZIP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS" \
         "$APP_PATH/Contents/Resources" \
         "$APP_PATH/Contents/Library/LaunchAgents"

cp "$BIN_DIR/$HELPER_BIN"  "$APP_PATH/Contents/MacOS/$HELPER_BIN"
cp "$BIN_DIR/$WATCHER_BIN" "$APP_PATH/Contents/MacOS/$WATCHER_BIN"

cat > "$APP_PATH/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>     <string>en</string>
    <key>CFBundleDisplayName</key>           <string>$DISPLAY_NAME</string>
    <key>CFBundleExecutable</key>            <string>$HELPER_BIN</string>
    <key>CFBundleIdentifier</key>            <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key> <string>6.0</string>
    <key>CFBundleName</key>                  <string>$DISPLAY_NAME</string>
    <key>CFBundlePackageType</key>           <string>APPL</string>
    <key>CFBundleShortVersionString</key>    <string>$VERSION</string>
    <key>CFBundleVersion</key>               <string>1</string>
    <key>LSMinimumSystemVersion</key>        <string>14.0</string>
    <key>LSApplicationCategoryType</key>     <string>public.app-category.utilities</string>
    <key>LSUIElement</key>                   <true/>
    <key>NSHumanReadableCopyright</key>      <string>VoiceOver Signal Filter</string>
    <key>NSHighResolutionCapable</key>       <true/>
    <key>NSPrincipalClass</key>              <string>NSApplication</string>
    <key>NSAppleEventsUsageDescription</key> <string>VoiceOver Signal Filter sends spoken announcements to VoiceOver when Signal Desktop receives messages, sends messages, or shows typing indicators.</string>
</dict>
</plist>
PLIST

cat > "$APP_PATH/Contents/Library/LaunchAgents/$WATCHER_AGENT_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$WATCHER_AGENT_LABEL</string>
    <key>BundleProgram</key>
    <string>Contents/MacOS/$WATCHER_BIN</string>
    <key>AssociatedBundleIdentifiers</key>
    <array>
        <string>$BUNDLE_ID</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ProcessType</key>
    <string>Background</string>
</dict>
</plist>
PLIST

# --- Sign with Developer ID + hardened runtime ------------------------------

echo "==> Codesigning binaries"
for bin in "$HELPER_BIN" "$WATCHER_BIN"; do
    codesign --force \
        --sign "$IDENTITY" \
        --options runtime \
        --timestamp \
        --entitlements "$ENTITLEMENTS" \
        "$APP_PATH/Contents/MacOS/$bin"
done

echo "==> Codesigning bundle"
codesign --force \
    --sign "$IDENTITY" \
    --options runtime \
    --timestamp \
    --entitlements "$ENTITLEMENTS" \
    "$APP_PATH"

echo "==> Verifying signature"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

if [[ $SKIP_NOTARIZE -eq 1 ]]; then
    echo "==> --skip-notarize: stopping after sign"
    echo "Bundle: $APP_PATH"
    exit 0
fi

# --- Notarize --------------------------------------------------------------

UPLOAD_ZIP=".build/dist/upload.zip"
echo "==> Zipping for notary upload"
ditto -c -k --keepParent "$APP_PATH" "$UPLOAD_ZIP"

echo "==> Submitting to Apple notary service (profile: $NOTARY_PROFILE)"
if ! xcrun notarytool submit "$UPLOAD_ZIP" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait; then
    cat >&2 <<EOF

ERROR: Notarization failed (or no credentials stored under "$NOTARY_PROFILE").

Store credentials once:
  xcrun notarytool store-credentials $NOTARY_PROFILE \\
      --apple-id "you@example.com" \\
      --team-id  "ABCD123456" \\
      --password "xxxx-xxxx-xxxx-xxxx"

If submission succeeded but the build was rejected, run:
  xcrun notarytool log <submission-id> --keychain-profile $NOTARY_PROFILE
EOF
    exit 1
fi
rm -f "$UPLOAD_ZIP"

# --- Staple ----------------------------------------------------------------

echo "==> Stapling notary ticket"
xcrun stapler staple "$APP_PATH"
xcrun stapler validate "$APP_PATH"

echo "==> Gatekeeper check"
spctl --assess --type execute --verbose=2 "$APP_PATH" || true

# --- Final zip + README ----------------------------------------------------

cat > "$DIST_DIR/README.txt" <<README
VoiceOver Signal Filter $VERSION
================================

Announces Signal Desktop's typing, sent, and received events through
VoiceOver. Companion to the NVDA and Orca Signal Filter add-ons.

The watcher auto-launches at login (after you register it from the Setup
window) and spawns the helper whenever Signal Desktop is running.

First-run setup
---------------
1. Open VoiceOverSignalFilter.app.
2. In the Setup window, grant Accessibility permission when prompted, then
   click Refresh.
3. Click "Test announcement" to grant Automation permission (VoiceOver
   should speak "VoiceOver Signal Filter is ready.").
4. Click "Register" under "Launch at login." Approve in System Settings
   if requested.
5. Quit the Setup window. Launch Signal — the menu bar icon appears and
   announcements begin.

Requirements
------------
macOS 14 (Sonoma) or later.
README

echo "==> Creating $ZIP_PATH"
(cd "$(dirname "$DIST_DIR")" && ditto -c -k --sequesterRsrc --keepParent "$(basename "$DIST_DIR")" "$(basename "$ZIP_PATH")")

SHA256=$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')

ls -lh "$ZIP_PATH"
echo ""
echo "Distributable: $(pwd)/$ZIP_PATH"
echo "SHA-256:       $SHA256"
echo ""
echo "Homebrew cask snippet for heath-toby/homebrew-tap:"
cat <<CASK

cask "voiceover-signal-filter" do
  version "$VERSION"
  sha256 "$SHA256"

  url "https://github.com/heath-toby/VoiceOverSignalFilter/releases/download/v#{version}/VoiceOverSignalFilter-#{version}.zip"
  name "VoiceOver Signal Filter"
  desc "macOS daemon that announces Signal Desktop events through VoiceOver"
  homepage "https://github.com/heath-toby/VoiceOverSignalFilter"

  depends_on macos: ">= :sonoma"

  app "VoiceOverSignalFilter.app"

  zap trash: [
    "~/Library/Logs/VoiceOverSignalFilter",
    "~/Library/Preferences/$BUNDLE_ID.plist",
  ]
end
CASK

# Setup instructions (printed by --help)
#
# 1. Developer ID Application certificate
#    Xcode → Settings → Accounts → your Apple ID → Manage Certificates,
#    add "Developer ID Application".
#
# 2. notarytool keychain profile
#    Generate an app-specific password at https://account.apple.com (Sign-
#    In and Security → App-Specific Passwords). Find your Team ID at
#    https://developer.apple.com/account → Membership details. Then run:
#
#      xcrun notarytool store-credentials VoiceOverSignalFilter-Notary \
#          --apple-id "you@example.com" \
#          --team-id  "ABCD123456" \
#          --password "xxxx-xxxx-xxxx-xxxx"
