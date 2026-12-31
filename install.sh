#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Builds CalZoom, puts it in Applications and opens it.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/CalZoom.app"
extension="$app/Contents/PlugIns/Zoom.appex"

# bundle <folder> <executable> <identifier> <type> <extra keys>
bundle() {
    mkdir -p "$1/Contents/"{MacOS,Resources}
    cp AppIcon.icns "$1/Contents/Resources/"
    cat > "$1/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$2</string>
<key>CFBundleIdentifier</key><string>$3</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>CalZoom</string>
<key>CFBundleDisplayName</key><string>CalZoom</string>
<key>CFBundlePackageType</key><string>$4</string>
<key>CFBundleShortVersionString</key><string>4.0</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
$5
</dict></plist>
PL
}
bundle "$app" CalZoom local.calzoom APPL '<key>LSUIElement</key><true/>
<key>LSAppNapIsDisabled</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>calzoom</string></array></dict></array>'
bundle "$extension" Zoom local.calzoom.extension 'XPC!' '<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.calendar.virtualconference</string>
<key>NSExtensionPrincipalClass</key><string>Provider</string>
</dict>'

swiftc -swift-version 6 Sources/*.swift -o "$app/Contents/MacOS/CalZoom" & a=$!
swiftc -swift-version 6 -parse-as-library -application-extension -module-name CalZoomExtension -Xlinker -e -Xlinker _NSExtensionMain \
    Extension/Provider.swift Sources/Request.swift -o "$extension/Contents/MacOS/Zoom" & b=$!
wait $a; wait $b

# A certificate keeps the saved sign-in readable across rebuilds.
identity=$(security find-identity -v -p codesigning | awk '$2 ~ /^[0-9A-F]{40}$/ { print $2; exit }')
codesign --force -s "${identity:--}" --entitlements Extension/Zoom.entitlements "$extension"
codesign --force -s "${identity:--}" "$app"
codesign --verify --deep --strict "$app"

pkill -x CalZoom && sleep 1 || true
rm -rf /Applications/CalZoom.app
ditto "$app" /Applications/CalZoom.app
open /Applications/CalZoom.app
