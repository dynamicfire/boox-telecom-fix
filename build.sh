#!/bin/sh
# Build booxtel.dex (needs a JDK and the Android SDK build-tools/platforms) and the module zip.
set -eu
cd "$(dirname "$0")"
SDK=${ANDROID_HOME:-$HOME/Library/Android/sdk}
BT=$SDK/build-tools/$(ls "$SDK/build-tools" | sort -V | tail -1)
PLATFORM=$SDK/platforms/$(ls "$SDK/platforms" | sort -V | tail -1)
tmp=$(mktemp -d)
javac --release 8 -nowarn -d "$tmp" -cp "$PLATFORM/android.jar" src/BooxTelephony.java
"$BT/d8" --min-api 30 --output "$tmp" "$tmp"/BooxTelephony.class
cp "$tmp/classes.dex" booxtel.dex
rm -rf "$tmp"
version=$(sed -n 's/^version=//p' module.prop)
rm -f "boox-telecom-fix-$version.zip"
zip -r -X "boox-telecom-fix-$version.zip" module.prop customize.sh post-fs-data.sh service.sh booxtel.dex system
echo "built boox-telecom-fix-$version.zip"
