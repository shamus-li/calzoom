#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Publishes the version in VERSION. Installed copies update to it within a day.
# Signs the update with the Sparkle key in this Mac's keychain.
version=$(cat VERSION)
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first."; exit 1; }
tests/run.sh
./build.sh
mkdir build/release
ditto -c -k --keepParent build/CalZoom.app build/release/CalZoom.zip
vendor/sparkle-*/bin/generate_appcast --download-url-prefix "https://github.com/shamus-li/calzoom/releases/download/$version/" build/release
grep -q sparkle:edSignature build/release/appcast.xml
git push
gh release create "$version" build/release/CalZoom.zip build/release/appcast.xml --target "$(git rev-parse HEAD)" --title "CalZoom $version" --generate-notes --latest
