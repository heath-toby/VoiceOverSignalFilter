#!/usr/bin/env bash
# Build VoiceOverSignalFilter.app — a single bundle containing both the
# Watcher (LaunchAgent, eventually) and Helper executables. Ad-hoc signed
# so macOS gives it a stable identity for the Accessibility and Automation
# TCC databases.
set -euo pipefail

cd "$(dirname "$0")"

CONFIG="${CONFIG:-debug}"
APP_NAME="VoiceOverSignalFilter.app"
BUNDLE_ID="local.heath-toby.voicesignalfilter"
DISPLAY_NAME="VoiceOver Signal Filter"
HELPER_BIN="SignalFilterHelper"
WATCHER_BIN="SignalFilterWatcher"
VERSION="${VERSION:-0.0.1}"

OUT_DIR=".build/app"
APP_DIR="$OUT_DIR/$APP_NAME"

echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
for bin in "$HELPER_BIN" "$WATCHER_BIN"; do
    [[ -x "$BIN_DIR/$bin" ]] || { echo "Missing $BIN_DIR/$bin" >&2; exit 1; }
done

WATCHER_AGENT_LABEL="$BUNDLE_ID.watcher"
WATCHER_AGENT_PLIST="$WATCHER_AGENT_LABEL.plist"

echo "==> Assembling $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" \
         "$APP_DIR/Contents/Resources" \
         "$APP_DIR/Contents/Library/LaunchAgents"

cp "$BIN_DIR/$HELPER_BIN"  "$APP_DIR/Contents/MacOS/$HELPER_BIN"
cp "$BIN_DIR/$WATCHER_BIN" "$APP_DIR/Contents/MacOS/$WATCHER_BIN"

# LaunchAgent plist registered via SMAppService.agent(plistName:). launchd
# starts the watcher at user login and respawns it if it dies.
cat > "$APP_DIR/Contents/Library/LaunchAgents/$WATCHER_AGENT_PLIST" <<PLIST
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

# CFBundleExecutable points at the Helper so launching the .app via Finder
# runs the menu-bar app once Phase 2 lands. The Watcher is launched by
# launchd as a LoginItem/LaunchAgent and reaches the Helper by spawning
# Contents/MacOS/SignalFilterHelper directly.
cat > "$APP_DIR/Contents/Info.plist" <<PLIST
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

# Prefer a Developer ID Application identity for a stable code signature
# (TCC keys Accessibility / Automation grants off the signature, so an
# ad-hoc rebuild looks like a brand-new app every time). Fall back to
# ad-hoc if no Developer ID identity is installed.
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Developer ID Application/ { print $2; exit }')

if [[ -n "$IDENTITY" ]]; then
    echo "==> Signing with Developer ID: $IDENTITY"
    for bin in "$HELPER_BIN" "$WATCHER_BIN"; do
        codesign --force \
            --sign "$IDENTITY" \
            --options runtime \
            --entitlements Signing/VoiceOverSignalFilter.entitlements \
            "$APP_DIR/Contents/MacOS/$bin"
    done
    codesign --force \
        --sign "$IDENTITY" \
        --options runtime \
        --entitlements Signing/VoiceOverSignalFilter.entitlements \
        "$APP_DIR"
else
    echo "==> No Developer ID found — ad-hoc signing (TCC will re-prompt on rebuild)"
    codesign --force --deep --sign - "$APP_DIR"
fi

echo "==> Done"
echo "$APP_DIR"
