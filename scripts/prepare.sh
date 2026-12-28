#!/usr/bin/env bash
# Downloads nodejs-mobile and generates Lumiere.xcodeproj. Needs a Mac with XcodeGen, and scripts/web.sh to have run.
set -euo pipefail
cd "$(dirname "$0")/.."
version=v18.20.4
sha256="$(cat scripts/nodejs-mobile.sha256)"
if [ ! -d Vendor/NodeMobile.xcframework ]; then
    mkdir -p Vendor .cache
    curl -sSfL -o .cache/node.zip "https://github.com/nodejs-mobile/nodejs-mobile/releases/download/$version/nodejs-mobile-$version-ios.zip"
    echo "$sha256  .cache/node.zip" | shasum -a 256 -c
    unzip -q .cache/node.zip 'NodeMobile.xcframework/*' -d Vendor
    rm .cache/node.zip
fi
mkdir -p build
xcodegen generate --quiet
