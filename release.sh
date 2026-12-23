#!/bin/zsh
# Builds dist/Othigai.dmg and the signed dist/appcast.xml for VERSION (default in build.sh).
# Attach both to the GitHub release vVERSION, or installed copies never see the update.
set -e
cd "$(dirname "$0")"
./build.sh
version=$(hdiutil attach -nobrowse -readonly dist/Othigai.dmg | tail -1 | awk -F'\t' '{print $NF}' | { read m; /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$m/Othigai.app/Contents/Info.plist"; hdiutil detach -quiet "$m"; })
rm -f dist/appcast.xml
notes=$(mktemp -d)
cp dist/Othigai.dmg "$notes/"
awk -v v="$version" '$1=="##"{p=($2==v)} p && !/^## /' CHANGELOG.md > "$notes/Othigai.md"
vendor/Sparkle-2.11.1/bin/generate_appcast --account othigai \
  --download-url-prefix "${DOWNLOAD_PREFIX:-https://github.com/baladante94/othigai/releases/download/v$version/}" \
  --embed-release-notes --maximum-deltas 0 -o dist/appcast.xml "$notes"
rm -rf "$notes"
echo "dist/Othigai.dmg dist/appcast.xml (v$version)"
