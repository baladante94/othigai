#!/bin/zsh
set -e
cd "$(dirname "$0")"
work=$(mktemp -d)
app="$work/dmg/Othigai.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -parse-as-library -O -target arm64-apple-macos14 App.swift Store.swift WindowHandles.swift RichText.swift Prompter.swift Editor.swift HotKeys.swift Transcriber.swift VoiceGate.swift -o "$app/Contents/MacOS/Othigai"
swift icon.swift "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Othigai</string>
<key>CFBundleDisplayName</key><string>Othigai</string>
<key>CFBundleIdentifier</key><string>com.bala.othigai</string>
<key>CFBundleExecutable</key><string>Othigai</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.6</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSMicrophoneUsageDescription</key><string>Othigai listens to your voice for live captions and voice-activated scrolling. Audio is processed on this Mac and never saved or sent anywhere.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Othigai turns speech into live captions using on-device recognition only.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
xattr -cr "$app"
codesign --force -s - "$app"
if [[ -n "$KEEP" ]]; then rm -rf "$KEEP"; mkdir -p "$KEEP"; cp -R "$app" "$work/AppIcon.iconset/icon_512x512.png" "$KEEP/"; fi
ln -s /Applications "$work/dmg/Applications"
hdiutil create -volname "Othigai" -srcfolder "$work/dmg" -ov -format UDZO ~/Desktop/Othigai.dmg >/dev/null 2>&1
rm -rf "$work"
echo "dmg: ~/Desktop/Othigai.dmg"
