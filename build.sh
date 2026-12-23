#!/bin/zsh
# Builds dist/Othigai.dmg. Overrides for update testing: VERSION, BUILD, FEED, BUNDLE_ID.
set -e
cd "$(dirname "$0")"
VERSION=${VERSION:-1.7}
BUILD=${BUILD:-7}
FEED=${FEED:-https://github.com/baladante94/othigai/releases/latest/download/appcast.xml}
BUNDLE_ID=${BUNDLE_ID:-com.bala.othigai}
SPARKLE=vendor/Sparkle-2.11.1
if [[ ! -d $SPARKLE/Sparkle.framework ]]; then
  mkdir -p $SPARKLE
  curl -sL https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz | tar -xJ -C $SPARKLE
fi

work=$(mktemp -d)
app="$work/dmg/Othigai.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
swiftc -swift-version 5 -parse-as-library -O -target arm64-apple-macos14 \
  -F $SPARKLE -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  App.swift Store.swift WindowHandles.swift RichText.swift Prompter.swift Editor.swift HotKeys.swift Transcriber.swift VoiceGate.swift Updater.swift \
  -o "$app/Contents/MacOS/Othigai"
ditto $SPARKLE/Sparkle.framework "$app/Contents/Frameworks/Sparkle.framework"
swift icon.swift "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
local_net=""
[[ $FEED == http://127.0.0.1* ]] && local_net="<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>"
cat > "$app/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Othigai</string>
<key>CFBundleDisplayName</key><string>Othigai</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleExecutable</key><string>Othigai</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSMicrophoneUsageDescription</key><string>Othigai listens to your voice for live captions and voice-activated scrolling. Audio is processed on this Mac and never saved or sent anywhere.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Othigai turns speech into live captions using on-device recognition only.</string>
<key>NSHighResolutionCapable</key><true/>
<key>SUFeedURL</key><string>$FEED</string>
<key>SUPublicEDKey</key><string>rIwpqAIZbFCmqv0mIsHTfZ8yStV3YAS9V+bToQ7aRVo=</string>
<key>SUEnableAutomaticChecks</key><true/>
$local_net
</dict></plist>
PL
xattr -cr "$app"
codesign --force --deep -s - "$app"
codesign --verify --deep --strict "$app"
if [[ -n "$KEEP" ]]; then rm -rf "$KEEP"; mkdir -p "$KEEP"; cp -R "$app" "$work/AppIcon.iconset/icon_512x512.png" "$KEEP/"; fi
ln -s /Applications "$work/dmg/Applications"
mkdir -p dist
hdiutil create -volname "Othigai" -srcfolder "$work/dmg" -ov -format UDZO dist/Othigai.dmg >/dev/null 2>&1
rm -rf "$work"
echo "dist/Othigai.dmg ($VERSION, build $BUILD)"
