#!/bin/bash
# Builds an unsigned IPA. Sideloading apps sign it with each user's own Apple ID.
set -euo pipefail

mkdir -p results build
xcodebuild build \
    -project FilamentIQ.xcodeproj \
    -scheme FilamentIQ \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -derivedDataPath build/derived \
    CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    > build/ipa.log 2>&1 || { grep -E "error:" build/ipa.log || tail -40 build/ipa.log; exit 1; }

app="build/derived/Build/Products/Release-iphoneos/FilamentIQ.app"
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }

# Refuse to publish something an iPhone could not run.
lipo -archs "$app/FilamentIQ" | grep -qx arm64
[ "$(plist CFBundleIdentifier)" = "com.xxdeadmaster.filamentiq" ]
[ "$(plist CFBundleSupportedPlatforms:0)" = "iPhoneOS" ]
[ -f "$app/Assets.car" ]

version=$(plist CFBundleShortVersionString)
rm -rf build/Payload
mkdir build/Payload
cp -R "$app" build/Payload/
(cd build && zip -qry "FilamentIQ-$version.ipa" Payload)
unzip -tq "build/FilamentIQ-$version.ipa"

mkdir -p results/ipa
cp "build/FilamentIQ-$version.ipa" results/ipa/
echo "$version" > results/ipa/VERSION.txt
plist CFBundleVersion > results/ipa/BUILD.txt
(cd results/ipa && shasum -a 256 "FilamentIQ-$version.ipa" > SHA256.txt)
echo "Built FilamentIQ-$version.ipa build $(plist CFBundleVersion), needs iOS $(plist MinimumOSVersion)"
ls -lh results/ipa/*.ipa
