#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Builds build/CalZoom.app.
version=$(cat VERSION)
sparkle=2.11.2 checksum=5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528
app=build/CalZoom.app
rm -rf build
extension="$app/Contents/PlugIns/Zoom.appex"
framework="$app/Contents/Frameworks/Sparkle.framework"

if [ ! -d "vendor/sparkle-$sparkle" ]; then
    download=$(mktemp -d); trap 'rm -rf "$download"' EXIT
    curl -fsSL -o "$download/sparkle.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$sparkle/Sparkle-$sparkle.tar.xz"
    echo "$checksum  $download/sparkle.tar.xz" | shasum -a 256 -c -
    rm -rf vendor
    mkdir vendor "$download/sparkle"
    tar -xf "$download/sparkle.tar.xz" -C "$download/sparkle"
    mv "$download/sparkle" "vendor/sparkle-$sparkle"
fi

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
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
$5
</dict></plist>
PL
}
bundle "$app" CalZoom local.calzoom APPL '<key>LSUIElement</key><true/>
<key>LSAppNapIsDisabled</key><true/>
<key>SUFeedURL</key><string>https://github.com/shamus-li/calzoom/releases/latest/download/appcast.xml</string>
<key>SUPublicEDKey</key><string>KehpIUqsxiMCIVq3NmDMH3HHCwwvj10owznKR/7Rsb8=</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUAutomaticallyUpdate</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>calzoom</string></array></dict></array>'
bundle "$extension" Zoom local.calzoom.extension 'XPC!' '<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.calendar.virtualconference</string>
<key>NSExtensionPrincipalClass</key><string>Provider</string>
</dict>'

mkdir "$app/Contents/Frameworks"
ditto "vendor/sparkle-$sparkle/Sparkle.framework" "$framework"
cp "vendor/sparkle-$sparkle/LICENSE" "$app/Contents/Resources/Sparkle License.txt"
# Only sandboxed apps need these.
rm -r "$framework/XPCServices" "$framework/Versions/B/XPCServices"

swiftc -swift-version 6 -F "vendor/sparkle-$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    Sources/*.swift -o "$app/Contents/MacOS/CalZoom" & a=$!
swiftc -swift-version 6 -parse-as-library -application-extension -module-name CalZoomExtension -Xlinker -e -Xlinker _NSExtensionMain \
    Extension/Provider.swift Sources/Request.swift -o "$extension/Contents/MacOS/Zoom" & b=$!
wait $a; wait $b

# A certificate keeps the saved sign-in readable across rebuilds.
identity=$(security find-identity -v -p codesigning | awk '$2 ~ /^[0-9A-F]{40}$/ { print $2; exit }')
codesign --force -s "${identity:--}" --entitlements Extension/Zoom.entitlements "$extension"
for code in "$framework/Versions/B/Autoupdate" "$framework/Versions/B/Updater.app" "$framework" "$app"; do
    codesign --force -s "${identity:--}" "$code"
done
codesign --verify --deep --strict "$app"
