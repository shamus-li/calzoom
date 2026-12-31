#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Publishes the version in VERSION. Installed copies update to it within a day.
version=$(cat VERSION)
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first."; exit 1; }
tests/run.sh
./build.sh
ditto -c -k --keepParent build/CalZoom.app build/CalZoom.zip
git push
gh release create "$version" build/CalZoom.zip --target "$(git rev-parse HEAD)" --title "CalZoom $version" --generate-notes
