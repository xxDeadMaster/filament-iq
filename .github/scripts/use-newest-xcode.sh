#!/bin/bash
# Selects the newest finished Xcode on the machine. Betas are used only when there is nothing else.
set -euo pipefail
pick=$(ls -d /Applications/Xcode*.app | while read -r app; do
    version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
    case "$app" in *[Bb]eta*|*_RC*) rank=0 ;; *) rank=1 ;; esac
    echo "$rank $version $app"
done | sort -k1,1n -k2,2V | tail -1 | cut -d' ' -f3-)
sudo xcode-select -s "$pick/Contents/Developer"
xcodebuild -version
