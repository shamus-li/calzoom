#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 6 ../Sources/Zoom.swift zoom/main.swift -o "$tmp/zoom"
"$tmp/zoom"
