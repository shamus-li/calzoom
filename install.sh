#!/bin/bash
set -eu
cd "$(dirname "$0")"
# Builds CalZoom, puts it in Applications and opens it.
./build.sh
pkill -x CalZoom && sleep 1 || true
rm -rf /Applications/CalZoom.app
ditto build/CalZoom.app /Applications/CalZoom.app
open /Applications/CalZoom.app
